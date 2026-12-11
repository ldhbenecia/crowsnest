import Foundation
import Testing
@testable import CrowsnestKit

struct PipelineCategoryTests {
    private static let production = PipelineCategory(name: "prod", keywords: ["prod", "live"])
    private static let test = PipelineCategory(name: "test", keywords: ["dev", "stage"])

    private static func configuration() -> AppConfiguration {
        var configuration = AppConfiguration()
        configuration.categories = [production, test]
        return configuration
    }

    private static func ref(_ name: String, profile: String = "team") -> PipelineRef {
        PipelineRef(profile: profile, region: "us-east-1", name: name)
    }

    @Test func 이름을_나눈_조각이_키워드와_같을_때만_걸린다() {
        #expect(Self.production.matches(pipelineName: "web-api-prod"))
        #expect(Self.production.matches(pipelineName: "Live_Web"))
        #expect(Self.production.matches(pipelineName: "web.prod.api"))
        #expect(!Self.production.matches(pipelineName: "product-api"))
        #expect(!Self.production.matches(pipelineName: "webprod"))
    }

    @Test func 직접_지정이_이름_규칙보다_먼저다() {
        var configuration = Self.configuration()
        let ref = Self.ref("web-prod")
        #expect(configuration.category(of: ref) == "prod")

        configuration.assign(.category("test"), to: ref)
        #expect(configuration.category(of: ref) == "test")
        configuration.assign(.uncategorized, to: ref)
        #expect(configuration.category(of: ref) == nil)
        configuration.assign(.automatic, to: ref)
        #expect(configuration.category(of: ref) == "prod")
        #expect(configuration.pipelineCategories.isEmpty)
    }

    @Test func 리전을_따라가도_직접_지정이_유지된다() {
        var configuration = Self.configuration()
        configuration.assign(.category("test"), to: Self.ref("web"))

        #expect(configuration.category(of: PipelineRef(profile: "team", region: "eu-west-1", name: "web")) == "test")
        #expect(configuration.category(of: Self.ref("web", profile: "other")) == nil)
    }

    @Test func 이름을_바꾸면_직접_지정도_따라가고_지우면_규칙으로_돌아간다() throws {
        var configuration = Self.configuration()
        let ref = Self.ref("web-prod")
        configuration.assign(.category("test"), to: ref)

        try configuration.saveCategory(named: "test", as: " 테섭 ", keywords: "dev")
        #expect(throws: CategoryEditError.duplicateName) { try configuration.saveCategory(named: "테섭", as: "prod", keywords: "") }
        #expect(throws: CategoryEditError.emptyName) { try configuration.saveCategory(named: "테섭", as: "  ", keywords: "") }
        #expect(configuration.category(of: ref) == "테섭")

        configuration.removeCategory("테섭")
        #expect(configuration.category(of: ref) == "prod")
        #expect(configuration.pipelineCategories.isEmpty)
    }

    @Test func 이름은_그대로_두고_키워드만_고치거나_새로_추가할_수_있다() throws {
        var configuration = Self.configuration()

        try configuration.saveCategory(named: "prod", as: "prod", keywords: " live, , Live ,prd ")
        try configuration.saveCategory(named: nil, as: "qa", keywords: "qa")

        #expect(configuration.categories.first { $0.name == "prod" }?.keywords == ["live", "prd"])
        #expect(configuration.categories.last == PipelineCategory(name: "qa", keywords: ["qa"]))
        #expect(throws: CategoryEditError.duplicateName) { try configuration.saveCategory(named: nil, as: "qa", keywords: "") }
    }

    @Test func 기본값으로_되돌리면_지운_카테고리가_돌아오고_없어진_이름의_직접_지정만_풀린다() {
        var configuration = Self.configuration()
        configuration.assign(.category("prod"), to: Self.ref("web"))
        configuration.assign(.uncategorized, to: Self.ref("api-prod"))
        configuration.removeCategory("test")

        configuration.restoreDefaultCategories()

        #expect(configuration.categories == PipelineCategory.defaults)
        #expect(configuration.pipelineCategories == [Self.ref("api-prod").categoryKey: ""])
    }

    @Test func 알림을_끈_카테고리만_알리지_않는다() {
        var configuration = Self.configuration()
        configuration.categories[1].notifies = false

        #expect(configuration.notifiesAbout(Self.ref("web-prod")))
        #expect(!configuration.notifiesAbout(Self.ref("web-dev")))
        #expect(configuration.notifiesAbout(Self.ref("web")))
    }

    @Test func 카테고리별로_설정_순서대로_묶고_미분류는_맨_아래() {
        let selection = [Self.ref("batch"), Self.ref("web-dev"), Self.ref("web-prod"), Self.ref("api-dev")]

        let groups = selection.grouped(byCategoryIn: Self.configuration())

        #expect(groups.map { $0.refs.map(\.name) } == [["web-prod"], ["web-dev", "api-dev"], ["batch"]])
    }

    @Test func 탭으로_거른다() {
        let selection = [Self.ref("batch"), Self.ref("web-dev"), Self.ref("web-prod")]
        let configuration = Self.configuration()

        #expect(selection.filtered(by: .all, in: configuration).count == 3)
        #expect(selection.filtered(by: .category("test"), in: configuration).map(\.name) == ["web-dev"])
        #expect(selection.filtered(by: .uncategorized, in: configuration).map(\.name) == ["batch"])
    }

    @Test func 예전_groupByProfile_을_읽고_없는_키는_기본값() throws {
        let configuration = try JSONDecoder().decode(AppConfiguration.self, from: Data(#"{"groupByProfile": true}"#.utf8))

        #expect(configuration.panelGrouping == .profile)
        #expect(configuration.categories == PipelineCategory.defaults(isKorean: Localization.prefersKorean(.system)))
        #expect(configuration.pipelineCategories.isEmpty)
    }

    @Test func 키워드만_빠진_카테고리도_읽는다() throws {
        let configuration = try JSONDecoder().decode(AppConfiguration.self, from: Data(#"{"categories": [{"name": "ops"}]}"#.utf8))

        #expect(configuration.categories == [PipelineCategory(name: "ops")])
    }
}

extension PipelineCategoryTests {
    @Test func 설정_파일의_언어로_기본_카테고리_이름을_붙이고_같은_이름은_처음_것만_남긴다() throws {
        let english = try JSONDecoder().decode(AppConfiguration.self, from: Data(#"{"language": "en"}"#.utf8))
        let korean = try JSONDecoder().decode(AppConfiguration.self, from: Data(#"{"language": "ko"}"#.utf8))
        let duplicated = try JSONDecoder().decode(AppConfiguration.self, from: Data(#"{"categories": [{"name": "ops", "keywords": ["a"]}, {"name": "ops"}]}"#.utf8))

        #expect(english.categories.map(\.name) == ["Production", "Test"])
        #expect(korean.categories.map(\.name) == ["상용", "테섭"])
        #expect(duplicated.categories == [PipelineCategory(name: "ops", keywords: ["a"])])
    }

    @Test func 미분류와_이름이_같은_카테고리도_따로_묶는다() {
        var configuration = AppConfiguration()
        configuration.categories = [PipelineCategory(name: L("미분류", "Uncategorized"), keywords: ["ops"])]
        let selection = [PipelineRef(profile: "team", region: "us-east-1", name: "web"), PipelineRef(profile: "team", region: "us-east-1", name: "ops-tool")]

        let groups = selection.grouped(byCategoryIn: configuration)

        #expect(groups.map { $0.refs.map(\.name) } == [["ops-tool"], ["web"]])
    }
}
