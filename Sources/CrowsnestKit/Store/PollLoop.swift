import AppKit
import os

private let logger = Logger(subsystem: BuildInfo.bundleIdentifier, category: "store")

/// 갱신은 이 루프에서만 함 — 다른 곳은 requestRefresh 로 대기만 깨움
/// 화면 꺼짐 · 잠금 · 잠자기 · 자리 비움 동안은 멈추고, 돌아오면 한 번 갱신해서 그사이 끝난 배포도 알림
@MainActor
final class PollLoop {
    private let seconds: @MainActor () -> Int  // 다음 갱신까지 — PollSchedule 이 정함
    private let idlePauseMinutes: @MainActor () -> Int
    private let refresh: @MainActor () async -> Void

    private var pendingSleep: Task<Bool, Never>?  // 취소하면 기다리지 않고 바로 다음 갱신으로 넘어감
    private var isRefreshRequested = false  // 갱신 도중에 들어온 요청 — 끝나자마자 한 번 더 돌게
    private var suspendReasons: Set<SuspendReason> = []  // 하나라도 남으면 멈춤 — 이유마다 따로 둬야 잠긴 채 화면만 켰을 때 다시 안 돎

    private enum SuspendReason {
        case screenAsleep, screenLocked, systemAsleep, sessionInactive, userIdle
    }

    init(seconds: @escaping @MainActor () -> Int, idlePauseMinutes: @escaping @MainActor () -> Int, refresh: @escaping @MainActor () async -> Void) {
        self.seconds = seconds
        self.idlePauseMinutes = idlePauseMinutes
        self.refresh = refresh
    }

    func start() {
        observeScreenAndSession()
        run()
    }

    func requestRefresh() {
        isRefreshRequested = true
        pendingSleep?.cancel()
    }

    /// 다음 갱신 시각을 다시 계산하게 대기만 깨움 — 갱신은 주기가 됐을 때만
    func reschedule() {
        pendingSleep?.cancel()
    }

    /// 대기가 깨면 갱신 여부를 다시 따짐 — 패널을 연 것처럼 주기만 바뀐 경우엔 남은 시간만큼 더 기다림
    private func run() {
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
                    await wait(for: .seconds(PollSchedule.idleCheckSeconds))
                    continue
                }
                let remaining = lastPolledAt.addingTimeInterval(TimeInterval(seconds())).timeIntervalSinceNow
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

    /// 충전 중이라 화면이 안 꺼지는 맥에서 자리를 비운 동안에도 AWS 를 계속 부르지 않게 — 배포가 돌고 있어도 멈춤
    /// 손쉬운 사용 권한이 필요 없는 마지막 입력 시각만 봄
    private func updateUserIdle() {
        let isIdle = PollSchedule.isUserIdle(
            secondsSinceInput: CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: Self.anyInputEvent),
            pauseMinutes: idlePauseMinutes()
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

    /// requestRefresh 가 취소하면 바로 깸 — 여유 시간을 줘서 시스템이 다른 깨어남과 묶어 처리하게 함
    /// 끝까지 기다렸으면 true
    @discardableResult
    private func wait(for interval: Duration) async -> Bool {
        let sleep = Task { (try? await Task.sleep(for: interval, tolerance: interval / 5)) != nil }
        pendingSleep = sleep
        return await sleep.value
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
}
