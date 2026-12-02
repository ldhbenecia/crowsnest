import Foundation

/// CodePipeline JSON API 를 서명해서 직접 부름 — 응답 모양은 aws CLI 의 --output json 과 같음
struct CodePipelineClient: Sendable {
    let credentials: CredentialCache

    /// 쿠키 · 캐시를 디스크에 안 남기게 ephemeral
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private static let encoder = JSONEncoder()  // 설정을 안 바꿔서 요청마다 새로 만들 필요 없음
    private static let decoder = JSONDecoder()

    func call<Request: Encodable, Response: Decodable>(
        _ operation: String,
        _ request: Request,
        profile: String,
        region: String,
        as response: Response.Type
    ) async throws -> Response {
        let used = try await credentials.credentials(for: profile)
        do {
            return try await send(operation, request, profile: profile, region: region, credentials: used)
        } catch let error as AWSError where error.kind.isCredentialRejection {
            // 임시 키가 예정보다 일찍 끊긴 경우 — 한 번만 새로 받아서 다시 해봄
            await credentials.invalidate(profile, rejected: used)
            let renewed = try await credentials.credentials(for: profile)
            do {
                return try await send(operation, request, profile: profile, region: region, credentials: renewed)
            } catch let error as AWSError where error.kind.isCredentialRejection {
                // 새로 받은 키도 거절이면 고칠 때까지 같음 — 조회마다 aws 를 다시 띄우지 않게 실패로 기억
                await credentials.recordRejection(profile, error: error)
                throw error
            }
        }
    }

    private func send<Request: Encodable, Response: Decodable>(
        _ operation: String,
        _ request: Request,
        profile: String,
        region: String,
        credentials: AWSCredentials
    ) async throws -> Response {
        let urlRequest = try Self.signedRequest(
            operation, body: Self.encoder.encode(request),
            profile: profile, region: region, credentials: credentials, date: .now
        )
        let (data, urlResponse) = try await Self.session.data(for: urlRequest, delegate: RedirectRefusal.shared)
        let statusCode = (urlResponse as? HTTPURLResponse)?.statusCode
        guard statusCode == 200 else {
            let failure = try? Self.decoder.decode(ServiceFailure.self, from: data)
            let code = failure?.code ?? "HTTP \(statusCode ?? 0)"
            throw AWSError.service(profile: profile, code: code, message: failure?.message)
        }
        return try Self.decoder.decode(Response.self, from: data)
    }

    /// User-Agent 는 서명에서 뺌 — AWS SDK 들도 안 넣고, 중간 프록시가 고쳐 써도 서명이 안 깨지게
    static func signedRequest(
        _ operation: String,
        body: Data,
        profile: String,
        region: String,
        credentials: AWSCredentials,
        date: Date,
        userAgent: String = BuildInfo.current.userAgent
    ) throws -> URLRequest {
        // 리전이 URL 호스트에 들어가서 이상한 값이면 서명된 요청이 엉뚱한 곳으로 나감
        guard AWSRegion.isValid(region),
              let url = URL(string: "https://codepipeline.\(region).amazonaws.com/") else {
            throw AWSError(profile: profile, kind: .other, detail: L("리전 이름이 이상함 · \(region)", "Invalid region name · \(region)"))
        }
        let signer = SignatureV4(credentials: credentials, region: region, service: "codepipeline")
        let headers = signer.signedHeaders(
            method: "POST",
            url: url,
            headers: [
                "content-type": "application/x-amz-json-1.1",
                "x-amz-target": "CodePipeline_20150709.\(operation)",
            ],
            body: body,
            date: date
        )

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = body
        for (name, value) in headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        urlRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return urlRequest
    }
}

/// CodePipeline 은 리다이렉트를 안 함 — 따라가면 서명 · 세션 토큰이 붙은 요청이 다른 곳으로 나갈 수 있어서 3xx 를 그대로 실패로 받음
final class RedirectRefusal: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = RedirectRefusal()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}

/// {"__type": "com.amazonaws.codepipeline#PipelineNotFoundException", "message": "..."}
private struct ServiceFailure: Decodable {
    let type: String?
    let lowercaseMessage: String?
    let capitalizedMessage: String?

    enum CodingKeys: String, CodingKey {
        case type = "__type"
        case lowercaseMessage = "message"
        case capitalizedMessage = "Message"
    }

    var code: String? { type.map { String($0.split(separator: "#").last ?? Substring($0)) } }
    var message: String? { lowercaseMessage ?? capitalizedMessage }
}
