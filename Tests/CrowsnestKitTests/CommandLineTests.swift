import Foundation
import Testing
@testable import CrowsnestKit

struct CommandLineTests {
    @Test func 취소하면_기다리던_프로세스를_끝낸다() async throws {
        let cli = AWSCommandLine(executableURL: URL(fileURLWithPath: "/bin/sleep"))
        let started = Date.now

        let task = Task { try await cli.run(["30"], terminatesOnCancel: true) }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()

        await #expect(throws: AWSError.self) { try await task.value }
        #expect(Date.now.timeIntervalSince(started) < 5)
    }

    @Test func 사람을_안_기다리는_명령은_시간이_지나면_끝낸다() async throws {
        let cli = AWSCommandLine(executableURL: URL(fileURLWithPath: "/bin/sleep"))
        let started = Date.now

        await #expect(throws: AWSError.self) { try await cli.run(["30"], timeout: .milliseconds(300)) }
        #expect(Date.now.timeIntervalSince(started) < 5)
    }

    @Test func 이름이_aws_이고_남이_못_고치는_실행_파일만_쓴다() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let aws = directory.appending(path: "aws")
        let other = directory.appending(path: "steal")
        for url in [aws, other] {
            try Data("#!/bin/sh\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
        }

        #expect(AWSCommandLine.isUsable(aws.path(percentEncoded: false)))
        #expect(!AWSCommandLine.isUsable(other.path(percentEncoded: false)))
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: aws.path(percentEncoded: false))
        #expect(!AWSCommandLine.isUsable(aws.path(percentEncoded: false)))
    }
}
