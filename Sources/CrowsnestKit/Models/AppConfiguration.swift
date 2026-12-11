import Foundation

/// ~/.config/crowsnest/config.json — 설정 창이 바로 쓰고 바로 반영함. 파일로 관리하고 싶으면 직접 고쳐도 됨(그땐 재시작)
struct AppConfiguration: Codable, Sendable, Equatable {
    var defaultRegion = "ap-northeast-1"  // aws configure 에 region 이 없는 프로필(SSO 전용 등)에 쓸 리전
    var regionOverrides: [String: String] = [:]
    var hiddenProfiles: [String] = []
    var awsCLIPath: String?  // 비워두면 brew · 기본 설치 경로에서 찾음
    var pollIntervalSeconds = 30  // 패널을 열어 보고 있을 때의 갱신 주기
    var activePollIntervalSeconds = 10  // 진행 중 · 승인 대기인 실행이 하나라도 있을 때의 갱신 주기
    var backgroundPollIntervalSeconds = 180  // 패널이 닫혀 있고 도는 실행도 없을 때 — 아무도 안 보는 동안 AWS 호출을 줄이려고 길게
    var idlePauseMinutes = 10  // 키보드 · 마우스 입력이 이만큼 없으면 배포 중이어도 멈춤 — 0 이면 끔
    var slowDownInLowPowerMode = true

    var notificationsEnabled = true
    var notifyOnSuccess = true
    var notifyOnFailure = true
    var notifyOnApprovalRequest = true
    var notifyOnRejection = true
    var notificationSound = true
    var hidesNotificationDetails = false  // 알림 본문의 커밋 메시지 · 승인자 · 프로필 이름을 빼고 패널에서만 보임 — 화면 공유 · 잠금 화면에 안 드러나게

    var language = AppLanguage.system
    var panelGrouping = PanelGrouping.none  // 패널에서 프로필 · 카테고리 소제목 아래로 묶음 — 롤 · 환경이 여럿일 때 섞여 보이지 않게
    var categories = PipelineCategory.defaults
    var pipelineCategories: [String: String] = [:]  // 패널에서 직접 지정한 카테고리 — "프로필|파이프라인" 키, 빈 문자열이면 미분류
    var checkForUpdates = true  // 하루 한 번 GitHub 최신 릴리스를 봄

    private enum LegacyKeys: String, CodingKey {
        case groupByProfile  // panelGrouping 이전 버전
    }

    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: ".config/crowsnest/config.json")

    init() {}

    /// 없는 키는 기본값 — 예전 버전이 만든 파일도 그대로 읽힘
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) throws -> Value {
            try container.decodeIfPresent(Value.self, forKey: key) ?? fallback
        }
        let defaults = AppConfiguration()
        // 리전은 URL 호스트와 프로필 추가 때 ~/.aws/config 로 들어가서 줄바꿈 같은 게 섞인 값은 버림
        defaultRegion = try value(.defaultRegion, defaults.defaultRegion)
        if !AWSRegion.isValid(defaultRegion) { defaultRegion = defaults.defaultRegion }
        regionOverrides = try value(.regionOverrides, defaults.regionOverrides).filter { AWSRegion.isValid($0.value) }
        hiddenProfiles = try value(.hiddenProfiles, defaults.hiddenProfiles)
        awsCLIPath = try container.decodeIfPresent(String.self, forKey: .awsCLIPath)
        pollIntervalSeconds = try value(.pollIntervalSeconds, defaults.pollIntervalSeconds)
        activePollIntervalSeconds = try value(.activePollIntervalSeconds, defaults.activePollIntervalSeconds)
        backgroundPollIntervalSeconds = try value(.backgroundPollIntervalSeconds, defaults.backgroundPollIntervalSeconds)
        idlePauseMinutes = try value(.idlePauseMinutes, defaults.idlePauseMinutes)
        slowDownInLowPowerMode = try value(.slowDownInLowPowerMode, defaults.slowDownInLowPowerMode)
        notificationsEnabled = try value(.notificationsEnabled, defaults.notificationsEnabled)
        notifyOnSuccess = try value(.notifyOnSuccess, defaults.notifyOnSuccess)
        notifyOnFailure = try value(.notifyOnFailure, defaults.notifyOnFailure)
        notifyOnApprovalRequest = try value(.notifyOnApprovalRequest, defaults.notifyOnApprovalRequest)
        notifyOnRejection = try value(.notifyOnRejection, defaults.notifyOnRejection)
        notificationSound = try value(.notificationSound, defaults.notificationSound)
        hidesNotificationDetails = try value(.hidesNotificationDetails, defaults.hidesNotificationDetails)
        // 모르는 값이면 파일 전체를 못 읽는 대신 시스템 언어로
        language = (try? container.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? defaults.language
        // 예전 버전의 groupByProfile 도 읽음
        let legacyGroupByProfile = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Bool.self, forKey: .groupByProfile) ?? false
        panelGrouping = (try? container.decodeIfPresent(PanelGrouping.self, forKey: .panelGrouping)) ?? (legacyGroupByProfile ? .profile : defaults.panelGrouping)
        // 손으로 고치다 같은 이름을 두 번 적으면 묶음 · 토글이 섞여서 처음 것만 남김
        var seenCategoryNames = Set<String>()
        categories = try container.decodeIfPresent([PipelineCategory].self, forKey: .categories)?.filter { seenCategoryNames.insert($0.name).inserted }
            ?? PipelineCategory.defaults(isKorean: Localization.prefersKorean(language))
        pipelineCategories = try value(.pipelineCategories, defaults.pipelineCategories)
        checkForUpdates = try value(.checkForUpdates, defaults.checkForUpdates)
    }

    /// 덮어쓰지 않았을 때 따를 리전
    func followedRegion(configured: String?) -> String {
        configured ?? defaultRegion
    }

    /// 조회에 쓸 리전 — 설정 창에서 덮어쓴 값이 먼저. 설정 창 메뉴와 실제 조회가 같은 순서를 쓰게 여기 한 곳에만 둠
    func region(of profile: String, configured: String?) -> String {
        regionOverrides[profile] ?? followedRegion(configured: configured)
    }

    func allows(_ kind: DeployNotification.Kind) -> Bool {
        guard notificationsEnabled else { return false }
        return switch kind {
        case .succeeded: notifyOnSuccess
        case .failed, .stopped: notifyOnFailure
        case .awaitingApproval: notifyOnApprovalRequest
        case .rejected: notifyOnRejection
        }
    }

    /// 파일이 없으면 기본값으로 만들어 둠 — 어떤 키가 있는지 열어보면 바로 보이게
    /// error 는 읽기 실패 원인 그대로 — 안내 문구는 화면 언어에 맞춰 store 가 붙임
    static func load(from url: URL = fileURL) -> LoadResult {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            let configuration = AppConfiguration()
            try? configuration.save(to: url)
            return LoadResult(configuration: configuration)
        }
        do {
            let data = try Data(contentsOf: url)
            let configuration = try JSONDecoder().decode(AppConfiguration.self, from: data)
            return LoadResult(configuration: configuration, discardedRegionKeys: discardedRegionKeys(in: data))
        } catch {
            // 설정 창에서 뭐든 바꾸면 기본값으로 저장돼서, 손으로 고치던 원본이 사라지지 않게 먼저 옆에 복사해 둠
            let backup = brokenBackupURL(for: url)
            try? FileManager.default.removeItem(at: backup)
            let isBackedUp = (try? FileManager.default.copyItem(at: url, to: backup)) != nil
            return LoadResult(configuration: AppConfiguration(), error: error.localizedDescription, isBackedUp: isBackedUp)
        }
    }

    struct LoadResult {
        let configuration: AppConfiguration
        var error: String?
        var isBackedUp = false  // 못 읽은 원본을 config.json.broken 에 복사했는지 — 실패했으면 그렇다고 안내하지 않음
        var discardedRegionKeys: [String] = []  // 형식이 틀려 버린 리전 — defaultRegion 이나 덮어쓴 프로필 이름
    }

    /// init(from:) 은 틀린 리전을 조용히 버려서, 손으로 고친 값이 왜 안 먹는지 알 수 있게 무엇을 버렸는지 따로 셈
    private static func discardedRegionKeys(in data: Data) -> [String] {
        struct RawRegions: Decodable {
            var defaultRegion: String?
            var regionOverrides: [String: String]?
        }
        guard let raw = try? JSONDecoder().decode(RawRegions.self, from: data) else { return [] }
        let defaultRegion = raw.defaultRegion.map { AWSRegion.isValid($0) ? [] : ["defaultRegion"] } ?? []
        let overrides = (raw.regionOverrides ?? [:]).filter { !AWSRegion.isValid($0.value) }.keys.sorted()
        return defaultRegion + overrides
    }

    static func brokenBackupURL(for url: URL = fileURL) -> URL {
        url.deletingLastPathComponent().appending(path: url.lastPathComponent + ".broken")
    }

    func save(to url: URL = fileURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

/// 앱이 알아서 기억하는 값 — 사람이 고칠 일이 없어서 config.json 대신 UserDefaults
enum Preferences {
    private static let selectionKey = "selectedPipelines"

    static var selection: [PipelineRef] {
        get {
            guard let data = UserDefaults.standard.data(forKey: selectionKey) else { return [] }
            return (try? JSONDecoder().decode([PipelineRef].self, from: data)) ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: selectionKey) }
    }

    private static let categoryFilterKey = "categoryFilter"

    /// 패널을 다시 열어도 보던 탭 그대로
    static var categoryFilter: CategoryFilter {
        get {
            guard let data = UserDefaults.standard.data(forKey: categoryFilterKey) else { return .all }
            return (try? JSONDecoder().decode(CategoryFilter.self, from: data)) ?? .all
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: categoryFilterKey) }
    }

    private static let dismissedUpdateKey = "dismissedUpdateVersion"

    /// 패널에서 닫은 새 버전 안내 — 그보다 새 버전이 나와야 다시 띄움
    static var dismissedUpdateVersion: String? {
        get { UserDefaults.standard.string(forKey: dismissedUpdateKey) }
        set { UserDefaults.standard.set(newValue, forKey: dismissedUpdateKey) }
    }

    /// 예전 버전은 알림 끄기를 여기 뒀음 — 한 번 읽어서 config.json 으로 옮기고 지움
    static func takeLegacyNotificationsMuted() -> Bool {
        let key = "notificationsMuted"
        guard UserDefaults.standard.object(forKey: key) != nil else { return false }
        defer { UserDefaults.standard.removeObject(forKey: key) }
        return UserDefaults.standard.bool(forKey: key)
    }
}
