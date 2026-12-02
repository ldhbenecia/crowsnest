import Foundation

/// 다음 조회까지 기다릴 시간 — 주기는 여기 한 곳에서만 정함
struct PollSchedule {
    static let allFailingSeconds = 300  // 인증 만료 · 오프라인이면 전부 같은 이유로 실패하니 천천히 — 새로고침 버튼으로 바로 다시 볼 수 있음
    static let minimumSeconds = 5  // 설정 파일에 너무 작은 값을 적어도 AWS 를 몰아서 부르지 않게
    static let maximumSeconds = 24 * 60 * 60  // 아주 큰 값을 적어도 곱하다 넘쳐서 앱이 죽지 않게

    static let idleCheckSeconds = 30  // 자리 비움 중 돌아왔는지 마지막 입력 시각을 보는 주기

    /// 0 분이면 끔
    static func isUserIdle(secondsSinceInput: TimeInterval, pauseMinutes: Int) -> Bool {
        pauseMinutes > 0 && secondsSinceInput >= TimeInterval(pauseMinutes) * 60
    }

    let conditions: [PipelineCondition]
    let isPanelOpen: Bool
    let isLowPowerMode: Bool
    let configuration: AppConfiguration

    var seconds: Int {
        let base: Int
        if !conditions.isEmpty && conditions.allSatisfy(\.isUnavailable) {
            // 패널이 닫혀 있으면 실패 중에 잘 될 때보다 자주 부르지 않게
            base = isPanelOpen ? Self.allFailingSeconds : max(Self.allFailingSeconds, configuration.backgroundPollIntervalSeconds)
        } else if conditions.contains(where: \.isActive) {
            base = configuration.activePollIntervalSeconds
        } else if isPanelOpen {
            base = configuration.pollIntervalSeconds
        } else {
            // 패널을 볼 때보다 짧아지면 안 됨
            base = max(configuration.backgroundPollIntervalSeconds, configuration.pollIntervalSeconds)
        }
        // 저전력 모드면 배터리를 아끼라는 뜻이라 두 배로 늘림
        let multiplier = configuration.slowDownInLowPowerMode && isLowPowerMode ? 2 : 1
        return min(max(Self.minimumSeconds, base), Self.maximumSeconds) * multiplier
    }
}
