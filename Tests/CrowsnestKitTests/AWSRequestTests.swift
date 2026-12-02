import Foundation
import Testing
@testable import CrowsnestKit

struct AWSRequestTests {
    init() {
        // 문구 비교라 CI 러너(영어) 에서도 한국어로 고정
        Localization.apply(.korean)
    }

    /// AWS Signature Version 4 공식 테스트 묶음의 get-vanilla — 키 · 시각 · 서명 모두 문서에 실린 예제 값
    @Test func 공식_테스트_벡터와_같은_서명을_만든다() throws {
        let signer = SignatureV4(
            credentials: AWSCredentials(
                accessKeyId: "AKIDEXAMPLE",
                secretAccessKey: "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY",
                sessionToken: nil,
                expiration: nil
            ),
            region: "us-east-1",
            service: "service"
        )
        let date = try #require(AWSTimestamp.parse("2015-08-30T12:36:00Z"))

        let headers = signer.signedHeaders(
            method: "GET",
            url: try #require(URL(string: "https://example.amazonaws.com/")),
            headers: [:],
            body: Data(),
            date: date
        )

        #expect(headers["authorization"] == "AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/service/aws4_request, "
            + "SignedHeaders=host;x-amz-date, Signature=5fa00fa31553b73ebf1942676e86291e8372ff2a2260956d9b8aae1d763fbf31")
        #expect(headers["x-amz-date"] == "20150830T123600Z")
    }

    @Test func 임시_자격_증명은_세션_토큰을_서명에_넣는다() throws {
        let signer = SignatureV4(
            credentials: AWSCredentials(accessKeyId: "AKID", secretAccessKey: "secret", sessionToken: "token", expiration: nil),
            region: "ap-northeast-1",
            service: "codepipeline"
        )

        let headers = signer.signedHeaders(
            method: "POST",
            url: try #require(URL(string: "https://codepipeline.ap-northeast-1.amazonaws.com/")),
            headers: ["x-amz-target": "CodePipeline_20150709.GetPipelineState"],
            body: Data("{}".utf8),
            date: .now
        )

        #expect(headers["x-amz-security-token"] == "token")
        #expect(headers["authorization"]?.contains("SignedHeaders=host;x-amz-date;x-amz-security-token;x-amz-target") == true)
    }

    @Test func 요청에_User_Agent_를_붙이되_서명에는_안_넣는다() throws {
        let request = try CodePipelineClient.signedRequest(
            "GetPipelineState", body: Data("{}".utf8),
            profile: "sample", region: "ap-northeast-1",
            credentials: AWSCredentials(accessKeyId: "AKID", secretAccessKey: "secret", sessionToken: "token", expiration: nil),
            date: .now,
            userAgent: BuildInfo(version: "1.2.3", commit: nil, buildDate: nil).userAgent
        )

        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Crowsnest/1.2.3 (+https://github.com/ldhbenecia/crowsnest)")
        let authorization = try #require(request.value(forHTTPHeaderField: "Authorization"))
        #expect(authorization.contains("SignedHeaders=content-type;host;x-amz-date;x-amz-security-token;x-amz-target"))
    }

    @Test func 서명한_요청은_리다이렉트를_따라가지_않는다() async throws {
        let original = try #require(URL(string: "https://codepipeline.ap-northeast-1.amazonaws.com/"))
        let elsewhere = try #require(URL(string: "https://example.com/"))
        let task = URLSession.shared.dataTask(with: original)
        defer { task.cancel() }
        let response = try #require(HTTPURLResponse(url: original, statusCode: 307, httpVersion: nil, headerFields: ["Location": elsewhere.absoluteString]))

        let next = await RedirectRefusal.shared.urlSession(
            URLSession.shared, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: elsewhere)
        )

        #expect(next == nil)
    }

    @Test func 번들_없이_돌면_User_Agent_버전은_development() {
        #expect(BuildInfo(version: nil, commit: nil, buildDate: nil).userAgent.hasPrefix("Crowsnest/development "))
    }

    @Test func export_credentials_출력을_읽고_키는_설명에_안_찍힌다() throws {
        let output = #"{"Version": 1, "AccessKeyId": "AKID", "SecretAccessKey": "secret", "SessionToken": "token", "Expiration": "2026-10-21T09:00:00+00:00"}"#

        let credentials = try JSONDecoder().decode(AWSCredentials.self, from: Data(output.utf8))

        #expect(credentials.sessionToken == "token")
        #expect(credentials.expiration == AWSTimestamp.parse("2026-10-21T09:00:00Z"))
        #expect(!"\(credentials)".contains("secret"))
    }

    @Test func API_에러_코드로_안내_문구를_고른다() {
        #expect(AWSError.service(profile: "sample", code: "ExpiredTokenException", message: "expired").kind == .expiredSession)
        // 비활성화된 고정 키는 sso login 으로 안 풀려서 로그인 버튼을 안 띄움
        #expect(AWSError.service(profile: "sample", code: "UnrecognizedClientException", message: nil).kind == .rejectedCredentials)
        #expect(AWSError.service(profile: "sample", code: "PipelineNotFoundException", message: nil).kind == .pipelineNotFound)
        #expect(AWSError.service(profile: "sample", code: "ThrottlingException", message: "Rate exceeded").errorDescription
            == "ThrottlingException · Rate exceeded")
    }

    @Test func 서명_오류가_되풀이하는_요청_헤더는_버린다() {
        let message = "The request signature we calculated does not match.\n\nThe Canonical String for this request should have been\n'POST\n/\n\nx-amz-security-token:secret-token\n'"

        let error = AWSError.service(profile: "sample", code: "InvalidSignatureException", message: message)

        #expect(error.errorDescription?.contains("secret-token") == false)
    }
}
