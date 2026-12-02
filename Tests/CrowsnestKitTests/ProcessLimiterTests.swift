import Testing
@testable import CrowsnestKit

struct ProcessLimiterTests {
    private actor Counter {
        private(set) var current = 0
        private(set) var peak = 0

        func enter() {
            current += 1
            peak = max(peak, current)
        }

        func leave() {
            current -= 1
        }
    }

    @Test func 상한보다_많이_동시에_돌지_않고_다_끝난다() async {
        let limiter = ProcessLimiter(limit: 3)
        let counter = Counter()

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    await limiter.acquire()
                    await counter.enter()
                    await Task.yield()
                    await counter.leave()
                    await limiter.release()
                }
            }
        }

        #expect(await counter.peak <= 3)
        #expect(await counter.current == 0)
    }
}
