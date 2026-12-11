import Foundation

/// 파이프라인마다 직전 상태를 기억해 이번 조회에서 알릴 게 있는지 정함 — 띄우는 건 store 가 함
struct DeployNotifier {
    private var previousConditions: [PipelineRef: PipelineCondition] = [:]
    private var previousExecutionIds: [PipelineRef: String] = [:]  // 멈춘 사이 통째로 지나간 실행도 알리려고

    mutating func notification(for snapshot: PipelineSnapshot, configuration: AppConfiguration) -> DeployNotification? {
        let condition = snapshot.condition
        // 조회 실패는 상태를 모르는 것 — 직전 상태를 남겨둬야 인증이 풀린 뒤 끝난 실행도 알림
        if condition.isUnavailable { return nil }
        let previous = previousConditions.updateValue(condition, forKey: snapshot.ref)
        let previousExecutionId = previousExecutionIds[snapshot.ref]
        previousExecutionIds[snapshot.ref] = snapshot.execution?.id
        guard let made = DeployNotification.make(previous: previous, previousExecutionId: previousExecutionId, snapshot: snapshot),
              configuration.allows(made.kind), configuration.notifiesAbout(snapshot.ref) else { return nil }
        return configuration.hidesNotificationDetails ? made.withoutDetails : made
    }

    /// 다시 보게 됐을 때 오래전 상태와 비교해 엉뚱한 알림이 나가지 않게 처음 보는 것처럼 둠
    mutating func forget(_ ref: PipelineRef) {
        previousConditions[ref] = nil
        previousExecutionIds[ref] = nil
    }
}
