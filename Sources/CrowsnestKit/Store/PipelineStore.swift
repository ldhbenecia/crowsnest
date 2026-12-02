import AppKit
import Observation
import os

private let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "store")

@MainActor
@Observable
final class PipelineStore {
    static let shared = PipelineStore()

    private(set) var selection: [PipelineRef]
    private(set) var snapshots: [PipelineRef: PipelineSnapshot] = [:]
    private(set) var catalogs: [ProfileCatalog] = []
    private(set) var catalogError: String?
    private(set) var isLoadingCatalogs = false
    private(set) var isRefreshing = false
    private(set) var signingInProfile: String?  // aws sso login 이 브라우저 인증을 기다리는 중인 프로필
    private(set) var signInErrors: [String: String] = [:]  // 프로필별 마지막 로그인 실패 — aws 가 낸 마지막 줄
    private(set) var availableUpdate: AppUpdate?  // 패널에서 닫은 버전이면 nil
    private(set) var lastRefreshedAt: Date?
    private(set) var hasLoadedCatalogs = false
    private(set) var configuration: AppConfiguration
    private(set) var awsCLIPath: String?  // 설정 창에 보여줌, nil 이면 못 찾은 것
    private let configurationLoadError: String?

    /// 언어를 바꾸면 바로 다시 그려지게 그때그때 만듦
    var notices: [String] {
        var notices: [String] = []
        if let configurationLoadError {
            notices.append(L(
                "config.json 을 못 읽어서 기본값으로 실행 중, 원본은 config.json.broken 에 둠 · \(configurationLoadError)",
                "Couldn't read config.json, running with defaults. The original is in config.json.broken · \(configurationLoadError)"
            ))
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
    @ObservationIgnored private var previousConditions: [PipelineRef: PipelineCondition] = [:]
    @ObservationIgnored private var previousExecutionIds: [PipelineRef: String] = [:]  // 멈춘 사이 통째로 지나간 실행도 알리려고
    @ObservationIgnored private var pendingSleep: Task<Bool, Never>?  // 취소하면 폴링 루프가 기다리지 않고 바로 다음 갱신으로 넘어감
    @ObservationIgnored private var isRefreshRequested = false  // 갱신 도중에 들어온 요청 — 끝나자마자 한 번 더 돌게
    @ObservationIgnored private var suspendReasons: Set<SuspendReason> = []  // 하나라도 남으면 폴링을 멈춤 — 이유마다 따로 둬야 잠긴 채 화면만 켰을 때 다시 안 돎
    @ObservationIgnored private var isPanelOpen = false
    @ObservationIgnored private var catalogStamp: AWSConfigStamp?  // 목록을 불러올 때의 ~/.aws 설정 파일 상태
    @ObservationIgnored private var isCatalogReloadPending = false
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var lastUpdateCheck: Date?

    private init() {
        let loaded = AppConfiguration.load()
        var configuration = loaded.configuration
        if Preferences.takeLegacyNotificationsMuted() {
            configuration.notificationsEnabled = false
            try? configuration.save()
        }
        self.configuration = configuration
        configurationLoadError = loaded.error
        Localization.apply(configuration.language)
        selection = Preferences.selection
        notifier = Notifier()
        connect()
        observeScreenAndSession()
        startPolling()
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
        lastUpdateCheck = .distantFuture
        configurationLoadError = nil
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
        } catch {
            logger.error("설정 저장 실패 · \(error.localizedDescription, privacy: .private)")
        }
        if updated.language != previous.language {
            Localization.apply(updated.language)
        }
        if updated.checkForUpdates != previous.checkForUpdates {
            // 끄면 떠 있던 안내도 치우고, 켜면 다음에 패널을 열 때 바로 확인
            availableUpdate = nil
            lastUpdateCheck = nil
        }
        let pathChanged = updated.awsCLIPath != previous.awsCLIPath
        let regionsChanged = updated.defaultRegion != previous.defaultRegion || updated.regionOverrides != previous.regionOverrides
        // 숨기기는 목록에서 빼기만 하면 되고, 다시 보이게 할 때만 그 프로필의 파이프라인을 받아와야 함
        let unhidden = !Set(previous.hiddenProfiles).subtracting(updated.hiddenProfiles).isEmpty
        let newlyHidden = Set(updated.hiddenProfiles).subtracting(previous.hiddenProfiles)
        if pathChanged {
            connect()
        }
        if pathChanged || regionsChanged || unhidden {
            if hasLoadedCatalogs { reloadCatalogs() }
        } else if !newlyHidden.isEmpty {
            catalogs = catalogs.map { catalog in
                var catalog = catalog
                catalog.isHidden = updated.hiddenProfiles.contains(catalog.profile)
                return catalog
            }
        }
        for ref in selection where newlyHidden.contains(ref.profile) {
            forget(ref)
        }
        // 바로 조회하는 건 결과가 달라지는 설정만 — 숨기기 · 주기 변경은 결과가 같아서 AWS 를 다시 부르지 않고 주기만 다시 잡음
        // 리전 변경은 목록을 다시 불러온 뒤 followRegionChanges 가 조회함 — 여기서 부르면 옛 리전을 한 번 더 조회함
        if pathChanged || unhidden {
            requestRefresh()
        } else if !newlyHidden.isEmpty
            || updated.pollIntervalSeconds != previous.pollIntervalSeconds
            || updated.activePollIntervalSeconds != previous.activePollIntervalSeconds
            || updated.backgroundPollIntervalSeconds != previous.backgroundPollIntervalSeconds
            || updated.idlePauseMinutes != previous.idlePauseMinutes
            || updated.slowDownInLowPowerMode != previous.slowDownInLowPowerMode {
            reschedule()
        }
    }

    /// 숨긴 프로필의 파이프라인은 선택은 남겨두고(다시 보이면 돌아오게) 화면 · 조회에서만 뺌
    var visibleSelection: [PipelineRef] {
        selection.filter { !configuration.hiddenProfiles.contains($0.profile) }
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
        isRefreshRequested = true
        pendingSleep?.cancel()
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
            reschedule()
        } else {
            requestRefresh()
        }
        checkForUpdateIfDue()
    }

    /// 지금 기다리는 짧은 주기는 그대로 두고 다음 대기부터 길게 — 닫자마자 다시 조회할 이유는 없음
    func panelDidClose() {
        isPanelOpen = false
    }

    /// 안내는 패널에만 뜨니 패널을 열 때만, 하루 한 번 — 따로 깨어나는 타이머를 두지 않음
    private func checkForUpdateIfDue() {
        guard configuration.checkForUpdates, let current = BuildInfo.current.version else { return }
        if let lastUpdateCheck, Date.now.timeIntervalSince(lastUpdateCheck) < 24 * 60 * 60 { return }
        lastUpdateCheck = .now
        Task {
            do {
                let update = try await UpdateChecker.update(newerThan: current)
                availableUpdate = update?.version == Preferences.dismissedUpdateVersion ? nil : update
            } catch {
                // 깨어난 직후처럼 잠깐 오프라인일 수 있어서 하루가 아니라 한 시간 뒤에 다시. 안내할 일은 아니라 로그만
                lastUpdateCheck = Date.now.addingTimeInterval(-23 * 60 * 60)
                logger.info("새 버전 확인 실패 · \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func dismissUpdate() {
        Preferences.dismissedUpdateVersion = availableUpdate?.version
        availableUpdate = nil
    }

    nonisolated static func grouped(_ selection: [PipelineRef]) -> [(profile: String, refs: [PipelineRef])] {
        var groups: [(profile: String, refs: [PipelineRef])] = []
        for ref in selection {
            if let index = groups.firstIndex(where: { $0.profile == ref.profile }) {
                groups[index].refs.append(ref)
            } else {
                groups.append((ref.profile, [ref]))
            }
        }
        return groups
    }

    /// 프로필이 많으면 aws 프로세스를 여러 개 띄워야 해서 선택 UI 를 처음 펼칠 때까지 미룸
    func loadCatalogsIfNeeded() {
        guard !hasLoadedCatalogs else { return }
        reloadCatalogs()
    }

    var profilesNeedingSignIn: [String] {
        var seen = Set<String>()
        return orderedSnapshots.filter(\.needsSignIn).map(\.ref.profile).filter { seen.insert($0).inserted }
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
                // 숨기기만 하면 다시 안 불러와서, 불러오는 사이 숨긴 프로필은 지금 설정으로 다시 칠함
                catalogs = loaded.map { catalog in
                    var catalog = catalog
                    catalog.isHidden = configuration.hiddenProfiles.contains(catalog.profile)
                    return catalog
                }
                catalogError = nil
                followRegionChanges()
            case .failure(let error):
                catalogError = error.localizedDescription
                logger.error("프로필 목록 조회 실패 · \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    /// 프로필 리전을 바꾸면 이미 고른 파이프라인도 새 리전을 가리키게 — 새 리전에도 같은 이름이 있을 때만
    private func followRegionChanges() {
        let followed = Self.selection(selection, followingRegionsOf: catalogs)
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
        previousConditions[ref] = nil
        previousExecutionIds[ref] = nil
    }

    /// 새 리전의 같은 이름을 이미 골라 뒀으면 옮겨 간 쪽은 버림 — 같은 ref 가 둘이면 행이 하나만 그려지고 해제해도 하나가 남음
    nonisolated static func selection(_ selection: [PipelineRef], followingRegionsOf catalogs: [ProfileCatalog]) -> [PipelineRef] {
        var seen = Set<PipelineRef>()
        return selection.compactMap { ref in
            let followed: PipelineRef
            if let catalog = catalogs.first(where: { $0.profile == ref.profile }),
               catalog.region != ref.region, catalog.pipelines.contains(ref.name) {
                followed = PipelineRef(profile: ref.profile, region: catalog.region, name: ref.name)
            } else {
                followed = ref
            }
            return seen.insert(followed).inserted ? followed : nil
        }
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
        let moved = Self.selection(selection, moving: ref, to: target)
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

    /// ref 를 target 자리로 — 아래로 옮기면 target 뒤, 위로 옮기면 target 앞에 놓임
    nonisolated static func selection(_ selection: [PipelineRef], moving ref: PipelineRef, to target: PipelineRef) -> [PipelineRef] {
        guard ref != target, let from = selection.firstIndex(of: ref), let to = selection.firstIndex(of: target) else { return selection }
        var moved = selection
        moved.remove(at: from)
        moved.insert(ref, at: to)
        return moved
    }

    /// 갱신은 이 루프에서만 함 — 다른 곳은 requestRefresh 로 대기만 깨움
    /// 대기가 깨면 갱신 여부를 다시 따짐 — 패널을 연 것처럼 주기만 바뀐 경우엔 남은 시간만큼 더 기다림
    private func startPolling() {
        Task {
            var lastPolledAt = Date.distantPast
            while true {
                // 화면 꺼짐 · 잠금은 풀릴 때 알림이 와서 깨워 주니 30초 자리 비움 확인보다 먼저 봄 — 밤새 30초마다 깨지 않게
                if !suspendReasons.subtracting([.userIdle]).isEmpty {
                    // 잠금 해제 같은 알림을 놓쳐 영영 멈춰 있지 않게, 한 시간을 다 기다렸으면 다시 돌기 시작함
                    if await wait(for: .seconds(3600)) {
                        logger.info("한 시간째 멈춤 상태라 폴링을 다시 시작함")
                        suspendReasons.removeAll()
                    }
                    continue
                }
                updateUserIdle()
                if suspendReasons.contains(.userIdle) {
                    // 돌아왔는지는 마지막 입력 시각만 로컬로 봄 — 네트워크는 안 씀
                    await wait(for: .seconds(Self.idleCheckSeconds))
                    continue
                }
                let remaining = lastPolledAt.addingTimeInterval(TimeInterval(pollSeconds)).timeIntervalSinceNow
                if isRefreshRequested || remaining <= 0 {
                    isRefreshRequested = false
                    lastPolledAt = .now
                    await refresh()
                } else {
                    await wait(for: .seconds(remaining))
                }
            }
        }
    }

    private static let idleCheckSeconds = 30

    /// 충전 중이라 화면이 안 꺼지는 맥에서 자리를 비운 동안에도 AWS 를 계속 부르지 않게 — 배포가 돌고 있어도 멈춤
    /// 손쉬운 사용 권한이 필요 없는 마지막 입력 시각만 봄. 돌아오면 한 번 갱신해서 그사이 끝난 배포도 알림
    private func updateUserIdle() {
        let isIdle = Self.isUserIdle(
            secondsSinceInput: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInputEvent),
            pauseMinutes: configuration.idlePauseMinutes
        )
        if isIdle {
            if suspendReasons.insert(.userIdle).inserted {
                logger.info("자리 비움이라 폴링을 멈춤")
            }
        } else if suspendReasons.remove(.userIdle) != nil, suspendReasons.isEmpty {
            isRefreshRequested = true
        }
    }

    private static let anyInputEvent = CGEventType(rawValue: ~0)!  // kCGAnyInputEventType

    /// 0 분이면 끔
    nonisolated static func isUserIdle(secondsSinceInput: TimeInterval, pauseMinutes: Int) -> Bool {
        pauseMinutes > 0 && secondsSinceInput >= TimeInterval(pauseMinutes) * 60
    }

    /// 다음 갱신 시각을 다시 계산하게 대기만 깨움 — 갱신은 주기가 됐을 때만
    private func reschedule() {
        pendingSleep?.cancel()
    }

    /// requestRefresh 가 취소하면 바로 깸 — 여유 시간을 줘서 시스템이 다른 깨어남과 묶어 처리하게 함
    /// 끝까지 기다렸으면 true
    @discardableResult
    private func wait(for interval: Duration) async -> Bool {
        let sleep = Task { (try? await Task.sleep(for: interval, tolerance: interval / 5)) != nil }
        pendingSleep = sleep
        return await sleep.value
    }

    private enum SuspendReason {
        case screenAsleep, screenLocked, systemAsleep, sessionInactive, userIdle
    }

    /// 화면이 꺼진 동안 끝난 배포는 깨어나자마자 한 번 조회해서 그때 알림
    private func observeScreenAndSession() {
        let workspace = NSWorkspace.shared.notificationCenter
        let changes: [(NotificationCenter, Notification.Name, SuspendReason, isSuspended: Bool)] = [
            (workspace, NSWorkspace.screensDidSleepNotification, .screenAsleep, true),
            (workspace, NSWorkspace.screensDidWakeNotification, .screenAsleep, false),
            (workspace, NSWorkspace.willSleepNotification, .systemAsleep, true),
            (workspace, NSWorkspace.didWakeNotification, .systemAsleep, false),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, .sessionInactive, true),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification, .sessionInactive, false),
            // 화면 잠금은 공개 알림이 이것뿐 — 잠근 채 화면만 켜 둔 동안에도 멈추려고
            (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"), .screenLocked, true),
            (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked"), .screenLocked, false),
        ]
        for (center, name, reason, isSuspended) in changes {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    if isSuspended {
                        self.suspendReasons.insert(reason)
                    } else if self.suspendReasons.remove(reason) != nil {
                        if self.suspendReasons.isEmpty {
                            self.requestRefresh()
                        } else if self.suspendReasons == [.userIdle] {
                            // 잠금을 풀었으면 방금 입력이 있었음 — 30초 확인을 기다리지 않고 바로 자리 비움을 다시 봄
                            self.reschedule()
                        }
                    }
                }
            }
        }
        // 저전력 모드를 켜고 끄면 지금 잡힌 대기부터 새 주기로 — 아무 스레드에서나 와서 main 큐로 받음
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.reschedule() }
        }
    }

    private func refresh() async {
        guard let service else { return }
        // 프로필을 더하거나 계정을 바꿨으면 재시작 없이 설정 · 고르기 화면에 반영 — 조회마다 stat 두 번이라 쌈
        if hasLoadedCatalogs, AWSConfigStamp.current() != catalogStamp { reloadCatalogs() }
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
            notifyIfChanged(snapshot)
            if snapshots[snapshot.ref] != snapshot {
                snapshots[snapshot.ref] = snapshot
            }
        }
    }

    private func notifyIfChanged(_ snapshot: PipelineSnapshot) {
        let condition = snapshot.condition
        // 조회 실패는 상태를 모르는 것 — 직전 상태를 남겨둬야 인증이 풀린 뒤 끝난 실행도 알림
        if condition.isUnavailable { return }
        let previous = previousConditions.updateValue(condition, forKey: snapshot.ref)
        let previousExecutionId = previousExecutionIds[snapshot.ref]
        previousExecutionIds[snapshot.ref] = snapshot.execution?.id
        guard let made = DeployNotification.make(previous: previous, previousExecutionId: previousExecutionId, snapshot: snapshot),
              configuration.allows(made.kind) else { return }
        let notification = configuration.hidesNotificationDetails ? made.withoutDetails : made
        logger.info("\(snapshot.ref.id, privacy: .private(mask: .hash)) \(condition.label, privacy: .public)")
        notifier?.post(
            title: notification.title,
            body: notification.body,
            link: snapshot.ref.consoleURL,
            playsSound: configuration.notificationSound
        )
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
