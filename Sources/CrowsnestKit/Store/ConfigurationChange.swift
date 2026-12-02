import Foundation

/// 설정을 바꿨을 때 무엇을 다시 해야 하는지 — store 를 띄우지 않고 규칙을 테스트할 수 있게 값으로 둠
struct ConfigurationChange: Equatable {
    let pathChanged: Bool
    let regionsChanged: Bool
    let unhidden: Bool  // 다시 보이게 한 프로필이 있음 — 숨기는 동안 그 프로필의 파이프라인을 안 받아 둠
    let newlyHidden: Set<String>
    let scheduleChanged: Bool
    let languageChanged: Bool
    let updateCheckChanged: Bool

    init(from previous: AppConfiguration, to updated: AppConfiguration) {
        pathChanged = updated.awsCLIPath != previous.awsCLIPath
        regionsChanged = updated.defaultRegion != previous.defaultRegion || updated.regionOverrides != previous.regionOverrides
        unhidden = !Set(previous.hiddenProfiles).subtracting(updated.hiddenProfiles).isEmpty
        newlyHidden = Set(updated.hiddenProfiles).subtracting(previous.hiddenProfiles)
        scheduleChanged = updated.pollIntervalSeconds != previous.pollIntervalSeconds
            || updated.activePollIntervalSeconds != previous.activePollIntervalSeconds
            || updated.backgroundPollIntervalSeconds != previous.backgroundPollIntervalSeconds
            || updated.idlePauseMinutes != previous.idlePauseMinutes
            || updated.slowDownInLowPowerMode != previous.slowDownInLowPowerMode
        languageChanged = updated.language != previous.language
        updateCheckChanged = updated.checkForUpdates != previous.checkForUpdates
    }

    var needsCatalogReload: Bool { pathChanged || regionsChanged || unhidden }

    /// 결과가 달라지는 설정만 바로 조회 — 리전은 목록을 다시 불러온 뒤 followRegionChanges 가 조회해서 여기선 안 부름
    var needsRefresh: Bool { pathChanged || unhidden }

    /// 숨기기 · 주기 변경은 결과가 같아서 AWS 를 다시 부르지 않고 주기만 다시 잡음
    var needsReschedule: Bool { !newlyHidden.isEmpty || scheduleChanged }
}
