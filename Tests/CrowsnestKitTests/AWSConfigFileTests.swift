import Testing
@testable import CrowsnestKit

struct AWSConfigFileTests {
    private let file = AWSConfigFile(parsing: """
        [default]
        region = us-east-1

        # 주석은 건너뜀
        [profile sample-dev]
        sso_session = sample
        region=ap-northeast-2
        s3 =
          region = eu-west-1

        [profile no-region]
        output = json

        [sso-session sample]
        sso_region = us-west-2
        region = ca-central-1
        """)

    @Test func default_와_profile_블록에서_리전을_읽는다() {
        #expect(file.region(of: "default") == .some("us-east-1"))
        #expect(file.region(of: "sample-dev") == .some("ap-northeast-2"))
    }

    @Test func 리전이_없는_프로필은_파일에_있지만_값이_없다() {
        #expect(file.region(of: "no-region") == .some(nil))
    }

    @Test func 파일에_없는_프로필이나_sso_session_블록은_모른다고_돌려준다() {
        #expect(file.region(of: "credentials-only") == nil)
        #expect(file.region(of: "sample") == nil)
    }
}
