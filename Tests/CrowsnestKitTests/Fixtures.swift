@testable import CrowsnestKit

// 모델 init 에 필드가 늘어도 테스트 여러 곳을 고치지 않게 자주 쓰는 모양만 모아 둠

extension PipelineRef {
    static func sample(_ name: String = "web-prod") -> PipelineRef {
        PipelineRef(profile: "sample", region: "ap-northeast-1", name: name)
    }
}

extension ExecutionSummary {
    static func stub(_ status: PipelineStatus, id: String = "exec-1") -> ExecutionSummary {
        ExecutionSummary(id: id, status: status, startedAt: nil, updatedAt: nil, revision: nil)
    }
}

extension ActionSnapshot {
    static let pendingApproval = ActionSnapshot(
        name: "Approve", status: .inProgress, summary: nil, errorMessage: nil, externalURL: nil,
        decidedBy: nil, isAwaitingApproval: true
    )
}
