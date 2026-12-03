import Testing
@testable import CrowsnestKit

struct SignInReminderTests {
    @Test func 로그인이_필요해진_프로필은_한_번만_알린다() {
        var reminder = SignInReminder()
        let configuration = AppConfiguration()

        #expect(reminder.notification(needingSignIn: ["dev", "prod"], configuration: configuration)?.body.contains("dev, prod") == true)
        #expect(reminder.notification(needingSignIn: ["dev", "prod"], configuration: configuration) == nil)
        #expect(reminder.notification(needingSignIn: ["prod"], configuration: configuration) == nil)
    }

    @Test func 로그인해서_풀렸다가_다시_만료되면_또_알린다() {
        var reminder = SignInReminder()
        let configuration = AppConfiguration()

        _ = reminder.notification(needingSignIn: ["dev"], configuration: configuration)
        #expect(reminder.notification(needingSignIn: [], configuration: configuration) == nil)
        #expect(reminder.notification(needingSignIn: ["dev"], configuration: configuration) != nil)
    }

    @Test func 알림을_껐으면_안_띄우고_켠_뒤에도_지난_만료는_다시_안_알린다() {
        var reminder = SignInReminder()
        var configuration = AppConfiguration()
        configuration.notificationsEnabled = false

        #expect(reminder.notification(needingSignIn: ["dev"], configuration: configuration) == nil)
        configuration.notificationsEnabled = true
        #expect(reminder.notification(needingSignIn: ["dev"], configuration: configuration) == nil)
    }

    @Test func 자세한_내용을_숨기면_프로필_이름을_빼고_알린다() {
        var reminder = SignInReminder()
        var configuration = AppConfiguration()
        configuration.hidesNotificationDetails = true

        let notification = reminder.notification(needingSignIn: ["dev"], configuration: configuration)
        #expect(notification != nil)
        #expect(notification?.body.contains("dev") == false)
    }
}
