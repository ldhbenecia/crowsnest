import Foundation

/// 파이프라인 하나를 가리키는 좌표 — 선택 목록에 그대로 저장됨
struct PipelineRef: Hashable, Codable, Identifiable, Sendable {
    let profile: String
    let region: String
    let name: String

    var id: String { "\(profile)|\(region)|\(name)" }

    var consoleURL: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "\(region).console.aws.amazon.com"
        components.path = "/codesuite/codepipeline/pipelines/\(name)/view"
        components.queryItems = [URLQueryItem(name: "region", value: region)]
        return components.url ?? URL(string: "https://console.aws.amazon.com/codesuite/codepipeline/pipelines")!
    }
}

struct SourceRevision: Sendable, Equatable {
    let shortId: String?
    let message: String?
}

struct ExecutionSummary: Sendable, Equatable {
    let id: String
    let status: PipelineStatus
    let startedAt: Date?
    let updatedAt: Date?
    let revision: SourceRevision?
}

struct ActionSnapshot: Identifiable, Sendable, Equatable {
    let name: String
    let status: PipelineStatus?
    let summary: String?
    let errorMessage: String?
    let externalURL: URL?
    let decidedBy: String?  // 수동 승인을 누른 사람 — 승인 액션에만 붙음
    let isAwaitingApproval: Bool  // 승인 대기 중인 수동 승인 액션에만 토큰이 붙음

    var id: String { name }

    var isRejected: Bool { status == .failed && decidedBy != nil && errorMessage == nil }  // 반려는 일부러 멈춘 것 — 에러가 붙은 빌드 실패는 반려가 아님
}

struct StageSnapshot: Identifiable, Sendable, Equatable {
    let name: String
    let status: PipelineStatus?
    let executionId: String?  // 이 스테이지가 마지막으로 돈 실행
    let belongsToLatestExecution: Bool
    let actions: [ActionSnapshot]

    var id: String { name }

    var isCurrent: Bool { belongsToLatestExecution || status == .inProgress }  // PARALLEL · SUPERSEDED 대기 중엔 예전 실행이 아직 돌 수 있음

    var isFromEarlierExecution: Bool { !belongsToLatestExecution && status != nil }  // 진행 중이어도 색은 살리되 "이전 실행" 이라고 붙임

    /// 승인 말고 돌고 있는 액션이 없을 때만 — 승인이랑 빌드가 같이 돌면 진행 중으로 봄
    var isAwaitingApproval: Bool {
        let running = runningActions
        return !running.isEmpty && running.allSatisfy(\.isAwaitingApproval)
    }

    var runningActions: [ActionSnapshot] { actions.filter { $0.status == .inProgress } }
}

struct StageProgress: Sendable, Equatable {
    let position: Int  // 1부터
    let count: Int
    let stage: StageSnapshot
}

/// 화면 · 알림이 보는 파이프라인 상태 — 실행 상태만으론 승인 대기와 반려를 구분 못 함
enum PipelineCondition: Sendable, Equatable {
    case unavailable(reason: String)
    case neverRun
    case running(StageProgress?)  // 스테이지 사이를 넘어가는 순간엔 돌고 있는 스테이지가 없음
    case awaitingApproval(StageProgress)
    case rejected(by: String?, comment: String?)
    case finished(PipelineStatus)

    var isActive: Bool {
        switch self {
        case .running, .awaitingApproval: true
        case .unavailable, .neverRun, .rejected, .finished: false
        }
    }

    var progress: StageProgress? {
        switch self {
        case .running(let progress): progress
        case .awaitingApproval(let progress): progress
        case .unavailable, .neverRun, .rejected, .finished: nil
        }
    }

    /// 실패 · 조회 실패 — 반려는 일부러 멈춘 거라 뺌
    var needsAttention: Bool {
        switch self {
        case .unavailable, .finished(.failed): true
        default: false
        }
    }

    var isAwaitingApproval: Bool {
        if case .awaitingApproval = self { true } else { false }
    }

    /// 누가 반려했는지 — 패널 · 알림이 같은 문구를 쓰게
    static func rejectionText(by decidedBy: String?) -> String {
        decidedBy.map { L("\($0) 님이 반려함", "Rejected by \($0)") } ?? L("반려됨", "Rejected")
    }

    var isUnavailable: Bool {
        if case .unavailable = self { true } else { false }
    }

    var label: String {
        switch self {
        case .unavailable: L("조회 실패", "Unavailable")
        case .neverRun: L("실행 기록 없음", "Never run")
        case .running: L("진행 중", "In progress")
        case .awaitingApproval: L("승인 대기", "Awaiting approval")
        case .rejected: L("반려됨", "Rejected")
        case .finished(let status): status.label
        }
    }
}

struct PipelineSnapshot: Sendable, Equatable {
    let ref: PipelineRef
    let execution: ExecutionSummary?
    let stages: [StageSnapshot]
    let failureReason: String?  // 조회 자체가 실패했을 때 (인증 만료 등)
    let failureKind: AWSError.Kind?  // AWS 가 알려준 실패 종류 — 네트워크 오류처럼 AWS 밖에서 난 실패면 nil
    let condition: PipelineCondition  // 메뉴바 · 패널 · 알림 · 주기가 여러 번 읽어서 만들 때 한 번만 계산

    init(ref: PipelineRef, execution: ExecutionSummary?, stages: [StageSnapshot], failureReason: String?, failureKind: AWSError.Kind? = nil) {
        self.ref = ref
        self.execution = execution
        self.stages = stages
        self.failureReason = failureReason
        self.failureKind = failureKind
        condition = Self.condition(execution: execution, stages: stages, failureReason: failureReason)
    }

    var needsSignIn: Bool { failureKind == .expiredSession }  // 다시 로그인하면 풀리는 실패 — 패널에 로그인 버튼을 띄움

    static func failed(_ ref: PipelineRef, error: any Error) -> PipelineSnapshot {
        PipelineSnapshot(ref: ref, execution: nil, stages: [], failureReason: error.localizedDescription, failureKind: (error as? AWSError)?.kind)
    }

    /// 스테이지마다 어느 실행이 어떤 상태인지가 같으면 실행 요약도 그대로임 — 실행 목록 조회를 건너뛰는 데 씀
    func hasSameStageProgress(as other: PipelineSnapshot) -> Bool {
        stages.elementsEqual(other.stages) {
            $0.name == $1.name && $0.executionId == $1.executionId && $0.status == $1.status
        }
    }

    /// 마지막 스테이지가 끝난 직후엔 실행 상태가 잠깐 InProgress 로 남아서, 도는 스테이지가 없는 안 끝난 실행은 매번 다시 받음
    /// 스테이지가 돌거나 승인을 기다리는 동안은 화면이 실행 상태를 안 보고, 새 실행 · 끝남은 스테이지가 바뀌어서 그때 다시 받으면 됨
    func canReuseExecution(of previous: PipelineSnapshot) -> Bool {
        guard let status = previous.execution?.status else { return false }
        let isSettled = status != .inProgress && status != .stopping
        guard isSettled || previous.runningStage != nil else { return false }
        return hasSameStageProgress(as: previous)
    }

    /// 최신 실행이 승인 등에서 멈춘 사이 앞 실행이 뒤 스테이지를 돌고 있을 때 — 상태 줄엔 앞쪽 하나만 나와서 따로 알려줌
    var earlierExecutionRunningStage: StageSnapshot? {
        guard let running = runningStage?.stage else { return nil }
        return stages.first { $0.status == .inProgress && $0.isFromEarlierExecution && $0.name != running.name }
    }

    /// 최신 실행에서 실패한 액션 — 반려인지 실패인지 가르는 데와 패널이 같은 목록을 보게
    var currentFailedActions: [ActionSnapshot] { Self.currentFailedActions(in: stages) }

    /// 최신 실행에서 실패한 스테이지 — 알림이 어디서 실패했는지 적음
    var currentFailedStage: StageSnapshot? {
        stages.first { $0.isCurrent && $0.status == .failed }
    }

    var runningStage: StageProgress? { Self.runningStage(in: stages) }

    private static func currentFailedActions(in stages: [StageSnapshot]) -> [ActionSnapshot] {
        stages.filter(\.isCurrent).flatMap(\.actions).filter { $0.status == .failed }
    }

    private static func runningStage(in stages: [StageSnapshot]) -> StageProgress? {
        guard let index = stages.firstIndex(where: { $0.status == .inProgress }) else { return nil }
        return StageProgress(position: index + 1, count: stages.count, stage: stages[index])
    }

    private static func condition(execution: ExecutionSummary?, stages: [StageSnapshot], failureReason: String?) -> PipelineCondition {
        if let failureReason { return .unavailable(reason: failureReason) }
        if let progress = runningStage(in: stages) {
            return progress.stage.isAwaitingApproval ? .awaitingApproval(progress) : .running(progress)
        }
        guard let execution else { return .neverRun }
        switch execution.status {
        // 중지 중도 돌고 있는 걸로 봄 — 끝난 걸로 보면 "중지 중" 알림이 나가고 정작 "중지됨" 은 안 나감
        case .inProgress, .stopping:
            return .running(nil)
        case .failed:
            let failedActions = currentFailedActions(in: stages)
            if let first = failedActions.first, failedActions.allSatisfy(\.isRejected) {
                return .rejected(by: first.decidedBy, comment: first.summary)
            }
            return .finished(.failed)
        default:
            return .finished(execution.status)
        }
    }
}
