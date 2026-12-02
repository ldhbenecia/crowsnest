import Testing
@testable import CrowsnestKit

struct PollScheduleTests {
    private func seconds(
        _ conditions: [PipelineCondition],
        isPanelOpen: Bool = false,
        isLowPowerMode: Bool = false,
        configuration: AppConfiguration = AppConfiguration()
    ) -> Int {
        PollSchedule(conditions: conditions, isPanelOpen: isPanelOpen, isLowPowerMode: isLowPowerMode, configuration: configuration).seconds
    }

    @Test func 패널이_닫혀_있고_도는_실행이_없으면_길게_기다린다() {
        #expect(seconds([.finished(.succeeded), .neverRun]) == 180)
        #expect(seconds([.finished(.succeeded)], isPanelOpen: true) == 30)
    }

    @Test func 진행_중이거나_승인_대기면_패널과_상관없이_빠르다() {
        let approval = PipelineCondition.awaitingApproval(StageProgress(
            position: 2, count: 3,
            stage: StageSnapshot(name: "Approve", status: .inProgress, executionId: "exec-1", belongsToLatestExecution: true, actions: [])
        ))

        #expect(seconds([.finished(.succeeded), .running(nil)]) == 10)
        #expect(seconds([approval]) == 10)
    }

    @Test func 전부_조회_실패면_오분() {
        #expect(seconds([.unavailable(reason: "expired"), .unavailable(reason: "expired")], isPanelOpen: true) == 300)
    }

    @Test func 전부_조회_실패여도_패널이_닫혀_있으면_백그라운드_주기보다_자주_안_부른다() {
        var configuration = AppConfiguration()
        configuration.backgroundPollIntervalSeconds = 600

        #expect(seconds([.unavailable(reason: "offline")], configuration: configuration) == 600)
        #expect(seconds([.unavailable(reason: "offline")], isPanelOpen: true, configuration: configuration) == 300)
    }

    @Test func 저전력_모드는_두_배로_늘리고_끄면_그대로() {
        var configuration = AppConfiguration()
        #expect(seconds([.running(nil)], isLowPowerMode: true, configuration: configuration) == 20)

        configuration.slowDownInLowPowerMode = false
        #expect(seconds([.running(nil)], isLowPowerMode: true, configuration: configuration) == 10)
    }

    @Test func 정한_시간_넘게_입력이_없으면_자리_비움이고_0분이면_끈다() {
        #expect(PipelineStore.isUserIdle(secondsSinceInput: 600, pauseMinutes: 10))
        #expect(!PipelineStore.isUserIdle(secondsSinceInput: 599, pauseMinutes: 10))
        #expect(!PipelineStore.isUserIdle(secondsSinceInput: 86_400, pauseMinutes: 0))
        #expect(AppConfiguration().idlePauseMinutes == 10)
    }

    @Test func 닫혀_있을_때가_열어_둘_때보다_짧아지지_않고_최소값을_지킨다() {
        var configuration = AppConfiguration()
        configuration.pollIntervalSeconds = 300
        configuration.backgroundPollIntervalSeconds = 60
        configuration.activePollIntervalSeconds = 1

        #expect(seconds([.finished(.succeeded)], configuration: configuration) == 300)
        #expect(seconds([.running(nil)], configuration: configuration) == 5)
    }
}
