import Foundation

struct DeployNotification: Equatable {
    enum Kind: Equatable {
        case succeeded
        case failed
        case stopped  // 중지 · 취소처럼 성공도 실패도 아닌 끝 — 실패 알림 설정을 따름
        case awaitingApproval
        case rejected
    }

    let kind: Kind
    let title: String
    let body: String

    var withoutDetails: DeployNotification {  // 제목의 파이프라인 이름 · 상태만 남김
        DeployNotification(kind: kind, title: title, body: "")
    }

    /// 돌던 실행이 끝났거나 승인을 기다리기 시작했을 때만 — 앱을 켠 직후 첫 조회에선 안 울림
    /// 자리 비움 · 잠금으로 멈춘 사이 시작해서 끝난 실행은 돌고 있는 걸 못 봤어도 실행 ID 가 바뀐 걸로 알아봄
    static func make(previous: PipelineCondition?, previousExecutionId: String? = nil, snapshot: PipelineSnapshot) -> DeployNotification? {
        guard let previous else { return nil }
        // 실행 기록이 없던 파이프라인은 비교할 ID 가 없어서 실행이 생긴 것만으로 새 실행으로 봄
        let isNewRun = if previous == .neverRun {
            snapshot.execution != nil
        } else {
            previousExecutionId != nil && snapshot.execution?.id != previousExecutionId
        }
        // 실패 · 중지 · 반려된 실행을 재시도하면 실행 ID 는 그대로라 결과가 바뀐 걸로 알아봄
        let isRetriedRun = previousExecutionId != nil && snapshot.execution?.id == previousExecutionId
            && !previous.isActive && previous != .finished(.succeeded) && previous != snapshot.condition
        guard previous.isActive || isNewRun || isRetriedRun else { return nil }
        let name = snapshot.ref.name
        let profile = snapshot.ref.profile

        switch snapshot.condition {
        case .awaitingApproval(let progress):
            // 스테이지 안 필드가 바뀌어도 같은 대기라 이전 상태 종류만 봄
            if previous.isAwaitingApproval && !isNewRun { return nil }
            return DeployNotification(
                kind: .awaitingApproval,
                title: L("\(name) 승인 필요", "\(name) needs approval"),
                body: L("\(progress.stage.name) 단계에서 기다리는 중 · \(profile)", "Waiting at \(progress.stage.name) · \(profile)")
            )
        case .rejected(let decidedBy, _):
            let who = PipelineCondition.rejectionText(by: decidedBy)
            return DeployNotification(kind: .rejected, title: L("\(name) 배포 반려", "\(name) rejected"), body: "\(who) · \(profile)")
        case .finished(.succeeded):
            let message = snapshot.execution?.revision?.message.map { "\($0) · " } ?? ""
            return DeployNotification(kind: .succeeded, title: L("\(name) 배포 완료", "\(name) deployed"), body: "\(message)\(profile)")
        case .finished(.failed):
            let failedStage = snapshot.stages.first { $0.isCurrent && $0.status == .failed }
            let place = failedStage.map { L("\($0.name) 단계에서 실패 · ", "Failed at \($0.name) · ") } ?? ""
            return DeployNotification(kind: .failed, title: L("\(name) 배포 실패", "\(name) failed"), body: "\(place)\(profile)")
        case .finished(let status):
            return DeployNotification(kind: .stopped, title: L("\(name) 배포 \(status.label)", "\(name): \(status.label)"), body: profile)
        case .running, .unavailable, .neverRun:
            return nil
        }
    }
}
