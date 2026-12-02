import Foundation
import Observation
import os

private let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "store")

/// 패널에 띄울 새 버전 안내 — 패널을 열 때만 하루 한 번 확인해서 따로 깨어나는 타이머가 없음
@MainActor
@Observable
final class UpdateState {
    private(set) var availableUpdate: AppUpdate?  // 패널에서 닫은 버전이면 nil
    @ObservationIgnored private var lastCheck: Date?

    init(lastCheck: Date? = nil) {
        self.lastCheck = lastCheck
    }

    func checkIfDue() {
        guard let current = BuildInfo.current.version else { return }
        if let lastCheck, Date.now.timeIntervalSince(lastCheck) < 24 * 60 * 60 { return }
        lastCheck = .now
        Task {
            do {
                let update = try await UpdateChecker.update(newerThan: current)
                availableUpdate = update?.version == Preferences.dismissedUpdateVersion ? nil : update
            } catch {
                // 깨어난 직후처럼 잠깐 오프라인일 수 있어서 하루가 아니라 한 시간 뒤에 다시. 안내할 일은 아니라 로그만
                lastCheck = Date.now.addingTimeInterval(-23 * 60 * 60)
                logger.info("새 버전 확인 실패 · \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func dismiss() {
        Preferences.dismissedUpdateVersion = availableUpdate?.version
        availableUpdate = nil
    }

    /// 확인을 끄면 떠 있던 안내도 치우고, 켜면 다음에 패널을 열 때 바로 확인
    func reset() {
        availableUpdate = nil
        lastCheck = nil
    }
}
