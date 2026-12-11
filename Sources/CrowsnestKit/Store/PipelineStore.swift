import AppKit
import Observation
import os

private let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "store")

@MainActor
@Observable
final class PipelineStore {
    static let shared = PipelineStore()

    private(set) var selection: [PipelineRef]
    var categoryFilter = Preferences.categoryFilter {
        didSet { Preferences.categoryFilter = categoryFilter }
    }
    private(set) var snapshots: [PipelineRef: PipelineSnapshot] = [:]
    private(set) var catalogs: [ProfileCatalog] = []

    /// 숨김은 설정에서 바로 읽음 — 목록을 불러오는 사이 숨겨도 고르기 화면에 다시 나오지 않게
    var visibleCatalogs: [ProfileCatalog] {
        catalogs.filter { !configuration.hiddenProfiles.contains($0.profile) }
    }
    private(set) var catalogError: String?
    private(set) var isLoadingCatalogs = false
    private(set) var isRefreshing = false
    private(set) var signingInProfile: String?  // aws sso login 이 브라우저 인증을 기다리는 중인 프로필
    private(set) var signInErrors: [String: String] = [:]  // 프로필별 마지막 로그인 실패 — aws 가 낸 마지막 줄
    private(set) var lastRefreshedAt: Date?
    private(set) var hasLoadedCatalogs = false
    private(set) var configuration: AppConfiguration
    private(set) var awsCLIPath: String?  // 설정 창에 보여줌, nil 이면 못 찾은 것
    private let configurationLoadError: String?
    private let isConfigurationBackedUp: Bool
    private(set) var discardedRegionKeys: [String]  // config.json 에서 형식이 틀려 버린 리전 — 설정을 저장하면 파일에서도 빠져서 비움
    private let updates: UpdateState

    /// 패널 · 설정 창이 같이 씀
    var discardedRegionNotice: String? {
        guard !discardedRegionKeys.isEmpty else { return nil }
        let keys = discardedRegionKeys.joined(separator: ", ")
        return L("config.json 의 리전 값이 형식에 안 맞아 버림 · \(keys)", "Ignored invalid regions in config.json · \(keys)")
    }

    var availableUpdate: AppUpdate? { updates.availableUpdate }

    /// 언어를 바꾸면 바로 다시 그려지게 그때그때 만듦
    var notices: [String] {
        var notices: [String] = []
        if let configurationLoadError {
            notices.append(isConfigurationBackedUp
                ? L(
                    "config.json 을 못 읽어서 기본값으로 실행 중, 원본은 config.json.broken 에 둠 · \(configurationLoadError)",
                    "Couldn't read config.json, running with defaults. The original is in config.json.broken · \(configurationLoadError)"
                )
                : L(
                    "config.json 을 못 읽어서 기본값으로 실행 중, 설정을 바꾸면 원본을 덮어씀 · \(configurationLoadError)",
                    "Couldn't read config.json, running with defaults. Changing a setting overwrites it · \(configurationLoadError)"
                ))
        }
        if let discardedRegionNotice {
            notices.append(discardedRegionNotice)
        }
        if awsCLIPath == nil {
            notices.append(L(
                "aws CLI 를 못 찾음 · brew install awscli 또는 설정 → AWS 에서 경로 지정",
                "aws CLI not found · run brew install awscli or set it in Settings → AWS"
            ))
        }
        return notices
    }

    @ObservationIgnored private var cli: AWSCommandLine?  // 프로필 추가처럼 파이프라인 조회와 상관없는 aws configure 작업용
    @ObservationIgnored private var service: CodePipelineService?
    @ObservationIgnored private let notifier: Notifier?  // 미리보기 스토어는 알림 권한을 묻지 않게 nil
    @ObservationIgnored private var deployNotifier = DeployNotifier()
    @ObservationIgnored private var signInReminder = SignInReminder()
    @ObservationIgnored private var pollLoop: PollLoop?  // 미리보기 스토어는 폴링하지 않게 nil
    @ObservationIgnored private var isPanelOpen = false
    @ObservationIgnored private var catalogStamp: AWSConfigStamp?  // 목록을 불러올 때의 ~/.aws 설정 파일 상태
    @ObservationIgnored private var isCatalogReloadPending = false
    @ObservationIgnored private var configFile = AWSConfigFile()  // 로그인 버튼을 SSO 프로필에만 띄우려고 — 파일이 바뀔 때만 다시 읽음
    @ObservationIgnored private var configFileStamp: AWSConfigStamp?
    @ObservationIgnored private var signInTask: Task<Void, Never>?

    private init() {
        let loaded = AppConfiguration.load()
        var configuration = loaded.configuration
        if Preferences.takeLegacyNotificationsMuted() {
            configuration.notificationsEnabled = false
            try? configuration.save()
        }
        self.configuration = configuration
        configurationLoadError = loaded.error
        isConfigurationBackedUp = loaded.isBackedUp
        discardedRegionKeys = loaded.discardedRegionKeys
        Localization.apply(configuration.language)
        selection = Preferences.selection
        notifier = Notifier()
        updates = UpdateState()
        connect()
        pollLoop = PollLoop(
            seconds: { [unowned self] in self.pollSeconds },
            idlePauseMinutes: { [unowned self] in self.configuration.idlePauseMinutes },
            refresh: { [unowned self] in await self.refresh() }
        )
        pollLoop?.start()
    }

    #if DEBUG
    /// 미리보기 · 스크린샷용 고정 데이터 — aws 를 안 부르고 폴링 · 알림도 안 함
    init(
        previewSnapshots: [PipelineSnapshot],
        catalogs: [ProfileCatalog] = [],
        refreshedAt: Date,
        configuration: AppConfiguration = AppConfiguration()
    ) {
        self.configuration = configuration
        // 스크린샷 중에 GitHub 를 부르지 않게
        updates = UpdateState(lastCheck: .distantFuture)
        configurationLoadError = nil
        isConfigurationBackedUp = false
        discardedRegionKeys = []
        service = nil
        awsCLIPath = "/opt/homebrew/bin/aws"
        notifier = nil
        self.catalogs = catalogs
        hasLoadedCatalogs = true
        selection = previewSnapshots.map(\.ref)
        snapshots = Dictionary(uniqueKeysWithValues: previewSnapshots.map { ($0.ref, $0) })
        lastRefreshedAt = refreshedAt
    }
    #endif

    /// aws 경로가 바뀔 때만 부름 — 자격 증명 캐시가 같이 새로 시작해서 리전 · 숨김 변경엔 안 부름
    private func connect() {
        cli = AWSCommandLine.locate(preferredPath: configuration.awsCLIPath)
        service = cli.map(CodePipelineService.init(cli:))
        awsCLIPath = cli?.executableURL.path(percentEncoded: false)
    }

    /// 직접 고른 경로가 사라졌으면 다른 데서 찾았어도 못 찾은 걸로 봄 — 설정 창이 경로 고르기를 다시 보여주게
    var isAWSCLIMissing: Bool {
        awsCLIPath == nil || configuration.awsCLIPath.map { !AWSCommandLine.isUsable($0) } ?? false
    }

    func updateConfiguration(_ change: (inout AppConfiguration) -> Void) {
        var updated = configuration
        change(&updated)
        guard updated != configuration else { return }
        let previous = configuration
        configuration = updated
        do {
            try updated.save()
            discardedRegionKeys = []
        } catch {
            logger.error("설정 저장 실패 · \(error.localizedDescription, privacy: .private)")
        }
        let change = ConfigurationChange(from: previous, to: updated)
        if change.languageChanged {
            Localization.apply(updated.language)
        }
        if change.updateCheckChanged {
            updates.reset()
        }
        if change.pathChanged {
            connect()
        }
        if change.needsCatalogReload, hasLoadedCatalogs {
            reloadCatalogs()
        }
        for ref in selection where change.newlyHidden.contains(ref.profile) {
            forget(ref)
        }
        if change.needsRefresh {
            requestRefresh()
        } else if change.needsReschedule {
            pollLoop?.reschedule()
        }
    }

    /// 숨긴 프로필의 파이프라인은 선택은 남겨두고(다시 보이면 돌아오게) 화면 · 조회에서만 뺌
    var visibleSelection: [PipelineRef] {
        selection.filter { !configuration.hiddenProfiles.contains($0.profile) }
    }

    /// 카테고리를 다 지웠거나 고른 파이프라인이 전부 미분류면 탭을 안 띄움
    var categoryTabs: [CategoryFilter] {
        let present = Set(visibleSelection.compactMap(configuration.category(of:)))
        guard !present.isEmpty else { return [] }
        let categories = configuration.categories.map(\.name).filter(present.contains).map(CategoryFilter.category)
        let hasUncategorized = visibleSelection.contains { configuration.category(of: $0) == nil }
        return [.all] + categories + (hasUncategorized ? [.uncategorized] : [])
    }

    /// 패널 목록 — 고른 탭이 사라졌으면(카테고리를 지움 등) 전체
    var panelSelection: [PipelineRef] {
        categoryTabs.contains(categoryFilter) ? visibleSelection.filtered(by: categoryFilter, in: configuration) : visibleSelection
    }

    /// 패널에서 끌어 옮길 때 — 묶어 보지 않으면 다 같은 묶음
    func isInSameGroup(_ ref: PipelineRef, _ other: PipelineRef) -> Bool {
        switch configuration.panelGrouping {
        case .none: true
        case .profile: ref.profile == other.profile
        case .category: configuration.category(of: ref) == configuration.category(of: other)
        }
    }

    /// 보던 탭도 새 이름을 따라가게
    /// 보던 탭이 이름을 바꾼 카테고리면 새 이름을 따라감
    func saveCategory(named originalName: String?, as name: String, keywords: String) throws(CategoryEditError) {
        var configuration = configuration
        try configuration.saveCategory(named: originalName, as: name, keywords: keywords)
        updateConfiguration { $0 = configuration }
        if let originalName, categoryFilter == .category(originalName) {
            categoryFilter = .category(name.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func assign(_ assignment: CategoryAssignment, to ref: PipelineRef) {
        updateConfiguration { $0.assign(assignment, to: ref) }
    }

    var orderedSnapshots: [PipelineSnapshot] {
        visibleSelection.compactMap { snapshots[$0] }
    }

    var menuBarStatus: MenuBarStatus {
        MenuBarStatus.make(for: orderedSnapshots)
    }

    /// 개발 확인용 — 알림 모양 · 아이콘을 배포를 기다리지 않고 봄
    func postTestNotification() {
        notifier?.post(
            title: L("Crowsnest 테스트 알림", "Crowsnest test notification"),
            body: L("배포가 끝나면 이렇게 알려줌", "This is how deployments will be announced"),
            link: BuildInfo.repositoryURL,
            playsSound: configuration.notificationSound
        )
    }

    func requestRefresh() {
        pollLoop?.requestRefresh()
    }

    func refreshNow() {
        Task {
            await service?.forgetCredentialFailures()
            requestRefresh()
        }
    }

    func panelDidOpen() {
        isPanelOpen = true
        let isFresh = lastRefreshedAt.map { Date.now.timeIntervalSince($0) < 5 } ?? false
        if isFresh {
            // 방금 닫힌 채로 긴 대기에 들어갔을 수 있어서 열어 둔 동안의 주기로 다시 잡음
            pollLoop?.reschedule()
        } else {
            requestRefresh()
        }
        // 안내는 패널에만 뜨니 패널을 열 때만 확인
        if configuration.checkForUpdates {
            updates.checkIfDue()
        }
    }

    /// 지금 기다리는 짧은 주기는 그대로 두고 다음 대기부터 길게 — 닫자마자 다시 조회할 이유는 없음
    func panelDidClose() {
        isPanelOpen = false
    }

    func dismissUpdate() {
        updates.dismiss()
    }

    /// 프로필이 많으면 aws 프로세스를 여러 개 띄워야 해서 선택 UI 를 처음 펼칠 때까지 미룸
    func loadCatalogsIfNeeded() {
        guard !hasLoadedCatalogs else { return }
        reloadCatalogs()
    }

    var profilesNeedingSignIn: [String] {
        var seen = Set<String>()
        // 고정 키 · 롤 프로필은 sso login 이 실패만 해서 버튼을 안 띄움 — 파일에서 못 찾은 프로필은 띄움
        return orderedSnapshots.filter(\.needsSignIn).map(\.ref.profile)
            .filter { (configFile.usesSingleSignOn($0) ?? true) && seen.insert($0).inserted }
    }

    /// 터미널을 열지 않고 aws sso login 을 띄움 — 브라우저 인증이 끝나면 바로 다시 조회
    func signIn(_ profile: String) {
        guard signingInProfile == nil, let cli else { return }
        signingInProfile = profile
        signInErrors[profile] = nil
        signInTask = Task {
            do {
                _ = try await cli.run(["sso", "login", "--profile", profile], profile: profile, terminatesOnCancel: true)
                logger.info("SSO 로그인 완료 · \(profile, privacy: .private(mask: .hash))")
                // 같은 SSO 세션을 쓰는 다른 프로필도 같이 풀렸을 수 있어서 남은 실패 문구는 다 지움
                signInErrors.removeAll()
                await service?.forgetCredentialFailures()
                requestRefresh()
            } catch {
                // 취소는 실패가 아님. 만료 안내 문구로 바꾸면 원인이 가려져서 aws 가 낸 마지막 줄을 그대로
                if !Task.isCancelled {
                    signInErrors[profile] = (error as? AWSError)?.detail ?? error.localizedDescription
                    logger.error("SSO 로그인 실패 · \(profile, privacy: .private(mask: .hash))")
                }
            }
            signingInProfile = nil
            signInTask = nil
        }
    }

    /// 브라우저 탭을 닫았거나 다른 계정으로 하려고 할 때 — 기다리던 aws 를 끝냄
    func cancelSignIn() {
        signInTask?.cancel()
    }

    /// 프로필 추가 창에서 기준 프로필이 SSO 인지 보려고 — aws 를 못 찾았으면 빈 값
    /// 리전은 설정 창에서 덮어쓴 값을 먼저 — 새 프로필도 기준 프로필이 실제로 보는 리전을 따라가게
    func baseSettings(of profile: String) async -> RoleProfile.BaseSettings {
        var settings = await cli?.baseSettings(of: profile) ?? RoleProfile.BaseSettings()
        if let override = configuration.regionOverrides[profile] {
            settings.region = override
        }
        return settings
    }

    /// ~/.aws/config 에 프로필을 쓰고 목록을 다시 불러옴 — 새 프로필의 파이프라인이 바로 고르기 화면에 나오게
    /// base 는 추가 창이 기준 프로필을 고를 때 이미 읽어둔 값 — aws 를 또 띄우지 않게 넘겨받음
    func add(_ profile: RoleProfile, base: RoleProfile.BaseSettings) async throws {
        guard let cli else {
            throw AWSError(profile: nil, kind: .other, detail: L("aws CLI 를 못 찾음", "aws CLI not found"))
        }
        // 중간에 실패해도 반쯤 쓰인 프로필이 목록에 보여야 고치거나 지울 수 있음
        defer { reloadCatalogs() }
        try await cli.add(profile, base: base)
        logger.info("프로필 추가 · \(profile.name, privacy: .private(mask: .hash))")
    }

    /// 불러오는 도중에 설정이 바뀌면 그 결과는 옛 설정 기준이라 버리고 끝나자마자 다시 불러옴
    func reloadCatalogs() {
        guard let service else { return }
        guard !isLoadingCatalogs else {
            isCatalogReloadPending = true
            return
        }
        hasLoadedCatalogs = true
        isLoadingCatalogs = true
        catalogStamp = AWSConfigStamp.current()
        let requested = configuration
        Task {
            let result: Result<[ProfileCatalog], any Error>
            do {
                result = .success(try await service.loadCatalogs(using: requested))
            } catch {
                result = .failure(error)
            }
            isLoadingCatalogs = false
            if isCatalogReloadPending {
                isCatalogReloadPending = false
                reloadCatalogs()
                return
            }
            switch result {
            case .success(let loaded):
                catalogs = loaded
                catalogError = nil
                followRegionChanges()
            case .failure(let error):
                catalogError = error.localizedDescription
                logger.error("프로필 목록 조회 실패 · \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    private func followRegionChanges() {
        let followed = selection.following(regionsOf: catalogs)
        guard followed != selection else { return }
        for ref in selection where !followed.contains(ref) {
            forget(ref)
        }
        selection = followed
        Preferences.selection = selection
        requestRefresh()
    }

    /// 다시 보게 됐을 때 오래전 상태와 비교해 엉뚱한 알림이 나가지 않게 처음 보는 것처럼 둠
    private func forget(_ ref: PipelineRef) {
        snapshots[ref] = nil
        deployNotifier.forget(ref)
    }

    func toggle(_ ref: PipelineRef) {
        if let index = selection.firstIndex(of: ref) {
            selection.remove(at: index)
            forget(ref)
        } else {
            selection.append(ref)
            requestRefresh()
        }
        Preferences.selection = selection
    }

    /// 패널에서 끌어 옮기기 · 맨 위로 — 순서는 메뉴바에 어느 파이프라인을 보여줄지도 정함
    func move(_ ref: PipelineRef, to target: PipelineRef) {
        let moved = selection.moving(ref, to: target)
        guard moved != selection else { return }
        selection = moved
        Preferences.selection = selection
    }

    func moveToTop(_ ref: PipelineRef) {
        guard let first = selection.first else { return }
        move(ref, to: first)
    }

    func moveToBottom(_ ref: PipelineRef) {
        guard let last = selection.last else { return }
        move(ref, to: last)
    }

    private func refresh() async {
        guard let service else { return }
        // 프로필을 더하거나 계정을 바꿨으면 재시작 없이 설정 · 고르기 화면에 반영 — 조회마다 stat 두 번이라 쌈
        let stamp = AWSConfigStamp.current()
        if stamp != configFileStamp {
            configFile = AWSConfigFile.load()
            configFileStamp = stamp
        }
        if hasLoadedCatalogs, stamp != catalogStamp { reloadCatalogs() }
        let targets = visibleSelection
        let previous = snapshots
        isRefreshing = true
        let fresh = await withTaskGroup(of: PipelineSnapshot.self) { group in
            for ref in targets {
                group.addTask { [previous = previous[ref]] in await service.snapshot(of: ref, previous: previous) }
            }
            // MainActor 안이라 group.reduce 는 Swift 6 동시성 검사에 걸림
            var collected: [PipelineSnapshot] = []
            for await snapshot in group {
                collected.append(snapshot)
            }
            return collected
        }
        isRefreshing = false
        apply(fresh)
        lastRefreshedAt = .now
    }

    /// 조회하는 사이에 선택 해제 · 숨긴 건 버림 — 숨기며 지운 지난 상태가 다시 들어가면 다시 보일 때 엉뚱한 알림이 나감
    private func apply(_ fresh: [PipelineSnapshot]) {
        let visible = Set(visibleSelection)
        for snapshot in fresh where visible.contains(snapshot.ref) {
            if let reason = snapshot.failureReason {
                logger.error("\(snapshot.ref.id, privacy: .private(mask: .hash)) 조회 실패 · \(reason, privacy: .private)")
            }
            if let notification = deployNotifier.notification(for: snapshot, configuration: configuration) {
                logger.info("\(snapshot.ref.id, privacy: .private(mask: .hash)) \(snapshot.condition.label, privacy: .public)")
                notifier?.post(
                    title: notification.title,
                    body: notification.body,
                    link: snapshot.ref.consoleURL,
                    playsSound: configuration.notificationSound
                )
            }
            if snapshots[snapshot.ref] != snapshot {
                snapshots[snapshot.ref] = snapshot
            }
        }
        if let reminder = signInReminder.notification(needingSignIn: profilesNeedingSignIn, configuration: configuration) {
            logger.info("로그인 필요 알림")
            notifier?.post(title: reminder.title, body: reminder.body, link: nil, playsSound: configuration.notificationSound)
        }
    }

    /// 링크 없는 알림(로그인 필요)을 누르면 — 로그인 버튼이 있는 패널을 띄움
    func onNotificationOpensPanel(_ openPanel: @escaping @MainActor () -> Void) {
        notifier?.openPanel = openPanel
    }

    private var pollSeconds: Int {
        PollSchedule(
            conditions: orderedSnapshots.map(\.condition),
            isPanelOpen: isPanelOpen,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            configuration: configuration
        ).seconds
    }
}
