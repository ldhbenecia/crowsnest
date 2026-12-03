import Foundation
import Testing
@testable import CrowsnestKit

struct CredentialCacheTests {
    /// export-credentials 대신 부를 때마다 KEY1, KEY2 … 를 내는 가짜 aws
    private static func fakeCLI(in directory: URL) throws -> AWSCommandLine {
        let counter = directory.appending(path: "count").path(percentEncoded: false)
        let script = directory.appending(path: "aws")
        try Data("""
        #!/bin/sh
        n=$(cat '\(counter)' 2>/dev/null || echo 0); n=$((n+1)); echo $n > '\(counter)'
        echo "{\\"AccessKeyId\\": \\"KEY$n\\", \\"SecretAccessKey\\": \\"secret\\"}"
        """.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path(percentEncoded: false))
        return AWSCommandLine(executableURL: script)
    }

    /// expired 파일이 있는 동안은 SSO 만료로 실패하는 가짜 aws
    private static func expiringCLI(in directory: URL) throws -> AWSCommandLine {
        let counter = directory.appending(path: "count").path(percentEncoded: false)
        let expired = directory.appending(path: "expired").path(percentEncoded: false)
        let script = directory.appending(path: "aws")
        try Data("""
        #!/bin/sh
        n=$(cat '\(counter)' 2>/dev/null || echo 0); n=$((n+1)); echo $n > '\(counter)'
        if [ -e '\(expired)' ]; then echo "Error loading SSO Token: Token for dev does not exist" >&2; exit 255; fi
        echo "{\\"AccessKeyId\\": \\"KEY$n\\", \\"SecretAccessKey\\": \\"secret\\"}"
        """.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path(percentEncoded: false))
        return AWSCommandLine(executableURL: script)
    }

    private static func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test func 설정_파일이_안_바뀌면_받아_둔_키를_그대로_쓴다() async throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let environment = ["AWS_CONFIG_FILE": directory.appending(path: "config").path(percentEncoded: false)]
        let cache = CredentialCache(cli: try Self.fakeCLI(in: directory)) { AWSConfigStamp.current(environment: environment) }

        #expect(try await cache.credentials(for: "dev").accessKeyId == "KEY1")
        #expect(try await cache.credentials(for: "dev").accessKeyId == "KEY1")
    }

    @Test func 설정_파일이_바뀌면_받아_둔_키를_버리고_새로_받는다() async throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = directory.appending(path: "config")
        try Data("[profile dev]\nsso_account_id = 111111111111\n".utf8).write(to: config)
        let environment = ["AWS_CONFIG_FILE": config.path(percentEncoded: false)]
        let cache = CredentialCache(cli: try Self.fakeCLI(in: directory)) { AWSConfigStamp.current(environment: environment) }

        #expect(try await cache.credentials(for: "dev").accessKeyId == "KEY1")
        try Data("[profile dev]\nsso_account_id = 222222222222\nregion = ap-northeast-2\n".utf8).write(to: config)
        #expect(try await cache.credentials(for: "dev").accessKeyId == "KEY2")
        #expect(try await cache.credentials(for: "dev").accessKeyId == "KEY2")
    }

    @Test func 설정_파일이_생기거나_지워져도_바뀐_것으로_본다() throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let credentials = directory.appending(path: "credentials")
        let environment = [
            "AWS_CONFIG_FILE": directory.appending(path: "config").path(percentEncoded: false),
            "AWS_SHARED_CREDENTIALS_FILE": credentials.path(percentEncoded: false),
        ]

        let missing = AWSConfigStamp.current(environment: environment)
        #expect(AWSConfigStamp.current(environment: environment) == missing)
        try Data("[dev]\naws_access_key_id = AKID\n".utf8).write(to: credentials)
        let created = AWSConfigStamp.current(environment: environment)
        #expect(created != missing)
        try FileManager.default.removeItem(at: credentials)
        #expect(AWSConfigStamp.current(environment: environment) == missing)
    }

    @Test func 세션이_만료되면_로그인할_때까지_aws_를_다시_부르지_않는다() async throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let signInCache = directory.appending(path: "sso-cache")
        try FileManager.default.createDirectory(at: signInCache, withIntermediateDirectories: true)
        let expired = directory.appending(path: "expired")
        try Data().write(to: expired)
        let environment = ["AWS_CONFIG_FILE": directory.appending(path: "config").path(percentEncoded: false)]
        let cache = CredentialCache(
            cli: try Self.expiringCLI(in: directory),
            readStamp: { AWSConfigStamp.current(environment: environment) },
            readSignInStamp: { AWSConfigStamp.signInCache(directory: signInCache) }
        )
        let callCount = { try String(contentsOf: directory.appending(path: "count"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) }

        await #expect(throws: AWSError.self) { try await cache.credentials(for: "dev") }
        try FileManager.default.removeItem(at: expired)
        await #expect(throws: AWSError.self) { try await cache.credentials(for: "dev") }
        #expect(try callCount() == "1")

        try Data("{}".utf8).write(to: signInCache.appending(path: "token.json"))
        #expect(try await cache.credentials(for: "dev").accessKeyId == "KEY2")
    }
}
