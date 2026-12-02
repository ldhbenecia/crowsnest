import Foundation

/// aws CLI 를 자식 프로세스로 돌림 — 각자 맥에 이미 잡혀 있는 프로필 · SSO 세션을 그대로 씀
struct AWSCommandLine: Sendable {
    let executableURL: URL

    private static let extraSearchPaths = ["/opt/homebrew/bin", "/usr/local/bin"]  // 메뉴바 앱은 로그인 셸의 PATH 를 못 물려받아서 brew 경로를 직접 봄

    private static let environment: [String: String] = {
        var environment = ProcessInfo.processInfo.environment
        let inheritedPath = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        // credential_process 헬퍼도 brew 경로에 있을 수 있음
        environment["PATH"] = (extraSearchPaths + [inheritedPath]).joined(separator: ":")
        environment["AWS_PAGER"] = ""
        return environment
    }()

    /// 정해진 brew · 기본 경로는 실행 가능한지만 봄 — Homebrew 를 admin 그룹 쓰기로 깔면 엄격 검사에 걸려 못 찾음이 뜸
    static func locate(preferredPath: String?) -> AWSCommandLine? {
        let chosen = preferredPath.flatMap { isUsable($0) ? $0 : nil }
        let found = (extraSearchPaths + ["/usr/bin"]).map { "\($0)/aws" }.first { FileManager.default.isExecutableFile(atPath: $0) }
        return (chosen ?? found).map { AWSCommandLine(executableURL: URL(fileURLWithPath: $0)) }
    }

    static func isUsable(_ path: String) -> Bool {
        rejectionReason(forChosen: path) == nil
    }

    /// 직접 고른 경로만 — config.json 만 바꿔서 다른 프로그램이 자격 증명을 받아 가지 못하게 나 · root 만 고칠 수 있는 aws 만 씀
    static func rejectionReason(forChosen path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        let resolved = url.resolvingSymlinksInPath().path(percentEncoded: false)
        guard url.lastPathComponent == "aws" else { return L("이름이 aws 인 파일이 아님", "Not a file named aws") }
        guard FileManager.default.isExecutableFile(atPath: resolved),
              let attributes = try? FileManager.default.attributesOfItem(atPath: resolved),
              let owner = attributes[.ownerAccountID] as? NSNumber,
              let permissions = attributes[.posixPermissions] as? NSNumber else {
            return L("파일이 없거나 실행할 수 없음", "Missing or not executable")
        }
        guard (owner.uint32Value == 0 || owner.uint32Value == getuid()) && permissions.intValue & 0o022 == 0 else {
            return L("다른 사용자도 고칠 수 있는 파일이라 안 씀", "Other users can modify this file")
        }
        return nil
    }

    /// profile 은 실패했을 때 안내 문구에만 씀
    /// terminatesOnCancel 은 사람을 기다리는 명령만 — 자격 증명 조회 같은 건 호출한 쪽이 취소돼도 끝까지 받아서 캐시를 채움
    /// timeout 은 사람을 안 기다리는 명령에만 — credential_process 헬퍼가 Touch ID 를 기다리며 멈추면 다른 프로필 조회까지 다 막혀서
    func run(
        _ arguments: [String],
        profile: String? = nil,
        terminatesOnCancel: Bool = false,
        timeout: Duration = .seconds(60)
    ) async throws -> Data {
        // 사람을 기다리는 명령이 자리를 오래 쥐고 있으면 다른 조회가 다 막혀서 상한에서 뺌
        guard !terminatesOnCancel else {
            return try await launch(arguments, profile: profile, terminatesOnCancel: true, timeout: nil)
        }
        await ProcessLimiter.shared.acquire()
        do {
            let output = try await launch(arguments, profile: profile, terminatesOnCancel: false, timeout: timeout)
            await ProcessLimiter.shared.release()
            return output
        } catch {
            await ProcessLimiter.shared.release()
            throw error
        }
    }

    private func launch(_ arguments: [String], profile: String?, terminatesOnCancel: Bool, timeout: Duration?) async throws -> Data {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.environment = Self.environment
        process.standardInput = FileHandle.nullDevice
        // 급할 것 없는 백그라운드 조회라 효율 코어로 보냄
        process.qualityOfService = .utility
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        // waitUntilExit 는 런루프로 종료를 기다려서, await 뒤 다른 협력 스레드에서 부르면 aws 가 끝나도 영영 안 깨어날 때가 있음
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()

        // 끝내면 파이프가 닫히고 종료 신호가 와서 아래 기다림도 같이 풀림
        let watchdog: Task<Bool, Never>? = timeout.map { timeout in
            Task {
                guard (try? await Task.sleep(for: timeout)) != nil else { return false }
                process.terminate()
                // SIGTERM 을 무시하고 멈춰 있으면 아래 기다림이 안 풀려서 몇 초 뒤 강제로 끝냄 — 제때 끝나면 이 대기는 취소됨
                if (try? await Task.sleep(for: .seconds(3))) != nil, process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
                return true
            }
        }

        // aws sso login 처럼 브라우저를 기다리다 버려진 명령이 계속 남지 않게
        let (outputData, errorData) = await withTaskCancellationHandler {
            // 한쪽만 먼저 읽으면 다른 쪽 파이프 버퍼가 차서 프로세스가 멈출 수 있음
            async let output = Self.readToEnd(outputPipe.fileHandleForReading)
            async let errorOutput = Self.readToEnd(errorPipe.fileHandleForReading)
            async let exit: Void = Self.wait(for: exited)
            let (outputData, errorData, _) = await (output, errorOutput, exit)
            return (outputData, errorData)
        } onCancel: {
            if terminatesOnCancel { process.terminate() }
        }

        watchdog?.cancel()
        if let timeout, await watchdog?.value == true {
            let seconds = Int(timeout.components.seconds)
            throw AWSError(profile: profile, kind: .other, detail: L("aws 가 \(seconds)초 넘게 응답 없음", "aws didn't respond for \(seconds) seconds"))
        }
        guard process.terminationStatus == 0 else {
            throw AWSError.commandLine(
                profile: profile,
                status: process.terminationStatus,
                errorOutput: String(decoding: errorData, as: UTF8.self)
            )
        }
        return outputData
    }

    /// 값이 없으면 aws configure get 이 종료 코드 1 로 끝나서 nil
    func configValue(_ key: String, profile: String) async -> String? {
        let output = try? await run(["configure", "get", key, "--profile", profile])
        return output.flatMap { String(decoding: $0, as: UTF8.self).nonEmptyLines.first }
    }

    func profileNames() async throws -> [String] {
        String(decoding: try await run(["configure", "list-profiles"]), as: UTF8.self).nonEmptyLines
    }

    /// 블로킹 read 를 협력 스레드 풀 밖으로 뺌
    private static func readToEnd(_ handle: FileHandle) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: handle.readDataToEndOfFile())
            }
        }
    }

    private static func wait(for semaphore: DispatchSemaphore) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                semaphore.wait()
                continuation.resume()
            }
        }
    }
}

/// aws 는 파이썬이라 하나에 수십 MB 를 쓰고, 하나마다 파이프 읽기 · 종료 대기로 GCD 스레드를 셋씩 막음
/// 프로필이 많을 때 목록을 불러오며 한꺼번에 수십 개를 띄우지 않게 동시에 도는 수를 묶음
actor ProcessLimiter {
    static let shared = ProcessLimiter(limit: 4)

    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = limit
    }

    func acquire() async {
        guard running >= limit else {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// 기다리는 쪽이 있으면 자리를 그대로 넘김 — running 은 그대로
    func release() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}
