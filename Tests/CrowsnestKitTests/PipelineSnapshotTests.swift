import Testing
@testable import CrowsnestKit

struct StageChangeTests {
    private func snapshot(_ stages: [(String, String?, PipelineStatus?)], execution: PipelineStatus = .inProgress) -> PipelineSnapshot {
        PipelineSnapshot(
            ref: .sample(),
            execution: .stub(execution),
            stages: stages.map { StageSnapshot(name: $0.0, status: $0.2, executionId: $0.1, belongsToLatestExecution: true, actions: []) },
            failureReason: nil
        )
    }

    @Test func 스테이지_실행과_상태가_같으면_실행_요약을_다시_안_받는다() {
        let previous = snapshot([("Build", "exec-1", .inProgress), ("Deploy", "exec-0", .succeeded)])

        #expect(previous.hasSameStageProgress(as: snapshot([("Build", "exec-1", .inProgress), ("Deploy", "exec-0", .succeeded)])))
        #expect(!previous.hasSameStageProgress(as: snapshot([("Build", "exec-1", .succeeded), ("Deploy", "exec-0", .succeeded)])))
        #expect(!previous.hasSameStageProgress(as: snapshot([("Build", "exec-2", .inProgress), ("Deploy", "exec-0", .succeeded)])))
    }

    @Test func 최신_실행이_멈춘_사이_앞_실행이_뒤_스테이지를_돌면_따로_알려준다() {
        let stages = [
            StageSnapshot(name: "Approve", status: .inProgress, executionId: "exec-1", belongsToLatestExecution: true, actions: []),
            StageSnapshot(name: "Build", status: .succeeded, executionId: "exec-0", belongsToLatestExecution: false, actions: []),
            StageSnapshot(name: "Deploy", status: .inProgress, executionId: "exec-0", belongsToLatestExecution: false, actions: []),
        ]
        let snapshot = PipelineSnapshot(ref: .sample(), execution: .stub(.inProgress), stages: stages, failureReason: nil)

        #expect(snapshot.runningStage?.stage.name == "Approve")
        #expect(snapshot.earlierExecutionRunningStage?.name == "Deploy")
        #expect(stages.map(\.isFromEarlierExecution) == [false, true, true])
    }

    @Test func 도는_스테이지가_그대로면_실행_요약을_다시_안_받고_넘어가면_받는다() {
        let building = snapshot([("Build", "exec-1", .inProgress), ("Deploy", "exec-0", .succeeded)])

        #expect(snapshot([("Build", "exec-1", .inProgress), ("Deploy", "exec-0", .succeeded)]).canReuseExecution(of: building))
        #expect(!snapshot([("Build", "exec-1", .succeeded), ("Deploy", "exec-1", .inProgress)]).canReuseExecution(of: building))
    }

    @Test func 스테이지가_다_끝났어도_실행이_진행_중으로_남아_있으면_다시_받는다() {
        // 마지막 스테이지가 끝난 직후 받은 실행 요약은 아직 InProgress 일 수 있음
        let finishedStages = [("Build", "exec-1", PipelineStatus.succeeded), ("Deploy", "exec-1", .succeeded)]
        let caughtMidway = snapshot(finishedStages, execution: .inProgress)
        let settled = snapshot(finishedStages, execution: .succeeded)

        #expect(!snapshot(finishedStages).canReuseExecution(of: caughtMidway))
        #expect(snapshot(finishedStages).canReuseExecution(of: settled))
    }

    @Test func 승인_대기_중엔_실행_요약을_다시_안_받고_승인되면_받는다() {
        func waiting(_ approveStatus: PipelineStatus) -> PipelineSnapshot {
            PipelineSnapshot(
                ref: .sample(),
                execution: .stub(.inProgress),
                stages: [StageSnapshot(name: "Approve", status: approveStatus, executionId: "exec-1", belongsToLatestExecution: true, actions: [.pendingApproval])],
                failureReason: nil
            )
        }

        #expect(waiting(.inProgress).canReuseExecution(of: waiting(.inProgress)))
        #expect(!waiting(.succeeded).canReuseExecution(of: waiting(.inProgress)))
    }
}
