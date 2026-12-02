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

    @Test func 시간이_지나_끝내라고_해도_안_끝나면_강제로_끝낸다() async throws {
        let cli = AWSCommandLine(executableURL: URL(fileURLWithPath: "/bin/sh"))
        let started = Date.now

        // 무시한 신호는 exec 뒤에도 무시돼서 sleep 이 SIGTERM 을 안 받음
        await #expect(throws: AWSError.self) {
            try await cli.run(["-c", "trap '' TERM; exec /bin/sleep 30"], timeout: .milliseconds(300))
        }
        #expect(Date.now.timeIntervalSince(started) < 10)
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

    @Test func 직접_고른_경로를_못_쓰면_까닭을_알려준다() throws {
        Localization.apply(.korean)
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let aws = directory.appending(path: "aws")
        try Data("#!/bin/sh\n".utf8).write(to: aws)
        try FileManager.default.setAttributes([.posixPermissions: 0o775], ofItemAtPath: aws.path(percentEncoded: false))

        #expect(AWSCommandLine.rejectionReason(forChosen: aws.path(percentEncoded: false)) == "다른 사용자도 고칠 수 있는 파일이라 안 씀")
        #expect(AWSCommandLine.rejectionReason(forChosen: directory.appending(path: "missing/aws").path(percentEncoded: false)) == "파일이 없거나 실행할 수 없음")
        // 직접 고른 경로를 못 쓰면 정해진 경로에서 찾음 — 그룹 쓰기 권한이 있는 Homebrew aws 도 여기선 받음
        #expect(AWSCommandLine.locate(preferredPath: aws.path(percentEncoded: false))?.executableURL != aws)
    }
}
