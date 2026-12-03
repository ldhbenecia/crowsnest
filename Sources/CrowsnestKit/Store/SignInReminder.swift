import Foundation

/// 로그인이 필요해진 프로필을 한 번만 알림 — 그대로 두면 배포 알림이 끊긴 걸 패널을 열기 전까진 모름
/// 로그인해서 풀리면 잊어서 다음에 또 만료되면 다시 알림
struct SignInReminder {
    struct Notification: Equatable {
        let title: String
        let body: String
    }

    private var remindedProfiles: Set<String> = []

    mutating func notification(needingSignIn profiles: [String], configuration: AppConfiguration) -> Notification? {
        remindedProfiles.formIntersection(profiles)
        let newProfiles = profiles.filter { !remindedProfiles.contains($0) }
        guard !newProfiles.isEmpty else { return nil }
        remindedProfiles.formUnion(newProfiles)
        guard configuration.notificationsEnabled else { return nil }
        let paused = L("다시 로그인할 때까지 배포 알림이 오지 않음", "Deploy notifications are paused until you sign in again")
        return Notification(
            title: L("AWS 로그인 필요", "AWS sign-in needed"),
            body: configuration.hidesNotificationDetails ? paused : "\(newProfiles.joined(separator: ", ")) · \(paused)"
        )
    }
}
