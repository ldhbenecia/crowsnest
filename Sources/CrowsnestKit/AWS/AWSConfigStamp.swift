import Foundation

/// ~/.aws/config · credentials 의 수정 시각 · 크기 — 바뀌면 그 파일로 받아 둔 자격 증명 · 프로필 목록을 버림
/// 조회마다 stat 두 번이라 aws 를 띄우는 것보다 훨씬 쌈
struct AWSConfigStamp: Equatable, Sendable {
    private struct FileStamp: Equatable, Sendable {
        let modified: Date?
        let size: Int?
    }

    private let files: [FileStamp?]  // 파일이 없으면 nil — 새로 생기거나 지워져도 바뀐 것으로 봄

    static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> AWSConfigStamp {
        AWSConfigStamp(files: paths(environment: environment).map { path in
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
            return FileStamp(modified: attributes[.modificationDate] as? Date, size: (attributes[.size] as? NSNumber)?.intValue)
        })
    }

    /// aws CLI 와 같은 순서 — 환경 변수가 있으면 그 경로, 없으면 홈 아래 기본 경로
    static func paths(environment: [String: String]) -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            environment["AWS_CONFIG_FILE"].map { ($0 as NSString).expandingTildeInPath }
                ?? home.appending(path: ".aws/config").path(percentEncoded: false),
            environment["AWS_SHARED_CREDENTIALS_FILE"].map { ($0 as NSString).expandingTildeInPath }
                ?? home.appending(path: ".aws/credentials").path(percentEncoded: false),
        ]
    }
}
