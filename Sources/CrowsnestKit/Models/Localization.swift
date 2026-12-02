import Foundation
import os

enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system  // macOS 언어가 한국어면 한국어, 아니면 영어
    case korean = "ko"
    case english = "en"
}

/// 한국어 · 영어 두 가지라 .lproj 대신 코드에 나란히 둠 — 재시작 없이 바로 바뀌고 SwiftPM 리소스 번들을 Text 마다 넘기지 않아도 됨
enum Localization {
    private static let isKoreanLock = OSAllocatedUnfairLock(initialState: prefersKorean(.system))  // 알림 · 에러 문구는 메인 스레드 밖에서도 읽음

    static var isKorean: Bool {
        isKoreanLock.withLock { $0 }
    }

    static func apply(_ language: AppLanguage) {
        isKoreanLock.withLock { $0 = prefersKorean(language) }
    }

    static func prefersKorean(_ language: AppLanguage, preferredLanguages: [String] = Locale.preferredLanguages) -> Bool {
        switch language {
        case .korean: true
        case .english: false
        case .system: preferredLanguages.first?.hasPrefix("ko") ?? false
        }
    }
}

/// 화면에 나가는 문구 — 한국어, 영어 순
func L(_ korean: String, _ english: String) -> String {
    Localization.isKorean ? korean : english
}
