import Testing
@testable import CrowsnestKit

struct ConfigurationChangeTests {
    private func change(_ edit: (inout AppConfiguration) -> Void, from previous: AppConfiguration = AppConfiguration()) -> ConfigurationChange {
        var updated = previous
        edit(&updated)
        return ConfigurationChange(from: previous, to: updated)
    }

    @Test func 숨기기만_하면_다시_불러오거나_조회하지_않고_주기만_다시_잡는다() {
        let hidden = change { $0.hiddenProfiles = ["sample"] }

        #expect(hidden.newlyHidden == ["sample"])
        #expect(!hidden.needsCatalogReload && !hidden.needsRefresh && hidden.needsReschedule)
    }

    @Test func 다시_보이게_하면_목록을_다시_불러오고_바로_조회한다() {
        var previous = AppConfiguration()
        previous.hiddenProfiles = ["sample"]

        let unhidden = change({ $0.hiddenProfiles = [] }, from: previous)

        #expect(unhidden.needsCatalogReload && unhidden.needsRefresh)
    }

    @Test func 리전을_바꾸면_목록만_다시_불러오고_여기서_조회하지_않는다() {
        let region = change { $0.regionOverrides["sample"] = "eu-west-1" }

        #expect(region.needsCatalogReload && !region.needsRefresh && !region.needsReschedule)
    }

    @Test func 주기만_바꾸면_주기만_다시_잡는다() {
        let schedule = change { $0.idlePauseMinutes = 0 }

        #expect(!schedule.needsCatalogReload && !schedule.needsRefresh && schedule.needsReschedule)
    }
}
