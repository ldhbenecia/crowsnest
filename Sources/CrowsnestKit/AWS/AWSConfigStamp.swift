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
        AWSConfigStamp(files: paths(environment: environment).map(fileStamp))
    }

    /// aws sso login 이 토큰을 써 두는 곳 — 터미널에서 로그인해도 바뀌어서 만료로 멈춘 조회를 다시 시작하는 신호로 씀
    static func signInCache(
        directory: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".aws/sso/cache")
    ) -> AWSConfigStamp {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return AWSConfigStamp(files: names.sorted().map { fileStamp(atPath: directory.appending(path: $0).path(percentEncoded: false)) })
    }

    private static func fileStamp(atPath path: String) -> FileStamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        return FileStamp(modified: attributes[.modificationDate] as? Date, size: (attributes[.size] as? NSNumber)?.intValue)
    }

    /// aws CLI 와 같은 순서 — 환경 변수가 있으면 그 경로, 없으면 홈 아래 기본 경로
    static func paths(environment: [String: String]) -> [String] {
        [configFilePath(environment: environment), path(environment["AWS_SHARED_CREDENTIALS_FILE"], default: ".aws/credentials")]
    }

    static func configFilePath(environment: [String: String]) -> String {
        path(environment["AWS_CONFIG_FILE"], default: ".aws/config")
    }

    private static func path(_ override: String?, default relativePath: String) -> String {
        override.map { ($0 as NSString).expandingTildeInPath }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: relativePath).path(percentEncoded: false)
    }
}
