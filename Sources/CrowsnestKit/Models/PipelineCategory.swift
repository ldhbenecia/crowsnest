import Foundation

/// 상용 · 테섭처럼 환경으로 파이프라인을 나눔 — 이름은 config.json 과 직접 지정에서 그대로 키로 씀
struct PipelineCategory: Codable, Sendable, Equatable {
    var name: String
    var keywords: [String] = []  // 파이프라인 이름을 - _ . 공백으로 나눈 조각 중 하나와 같으면 이 카테고리 (대소문자 무시)
    var notifies = true

    init(name: String, keywords: [String] = [], notifies: Bool = true) {
        self.name = name
        self.keywords = keywords
        self.notifies = notifies
    }

    /// 없는 키는 기본값 — 손으로 이름만 적어도 읽히게
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        keywords = try container.decodeIfPresent([String].self, forKey: .keywords) ?? []
        notifies = try container.decodeIfPresent(Bool.self, forKey: .notifies) ?? true
    }

    static var defaults: [PipelineCategory] { defaults(isKorean: Localization.isKorean) }

    /// 설정 파일을 읽을 땐 아직 그 파일의 언어가 적용되기 전이라 언어를 넘겨받음
    static func defaults(isKorean: Bool) -> [PipelineCategory] {
        [
            PipelineCategory(name: isKorean ? "상용" : "Production", keywords: ["prod", "prd", "production", "live"]),
            PipelineCategory(name: isKorean ? "테섭" : "Test", keywords: ["dev", "develop", "test", "stg", "stage", "staging", "qa", "beta", "sandbox"]),
        ]
    }

    /// 쉼표로 적은 키워드 — 앞뒤 공백 · 빈 칸 · 겹치는 건 뺌
    static func keywords(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// "product-api" 가 prod 에 걸리지 않게 이름 일부가 아니라 나눈 조각과 비교
    func matches(pipelineName: String) -> Bool {
        let words = Set(pipelineName.lowercased().split(whereSeparator: { "-_. /".contains($0) }).map(String.init))
        return keywords.contains { words.contains($0.lowercased()) }
    }
}

enum CategoryEditError: Error, Equatable {
    case emptyName
    case duplicateName

    var message: String {
        switch self {
        case .emptyName: L("이름을 적어 주세요", "Enter a name")
        case .duplicateName: L("같은 이름의 카테고리가 이미 있음", "A category with this name already exists")
        }
    }
}

/// 패널 우클릭에서 고르는 값
enum CategoryAssignment: Hashable, Sendable {
    case automatic  // 이름 규칙을 따름
    case uncategorized  // 규칙에 걸려도 미분류로 둠
    case category(String)
}

/// 패널 위 탭
enum CategoryFilter: Hashable, Codable, Sendable {
    case all
    case uncategorized
    case category(String)
}

enum PanelGrouping: String, Codable, CaseIterable, Sendable {
    case none
    case profile
    case category
}

extension PipelineRef {
    /// 리전을 바꾸면 고른 파이프라인이 새 리전을 따라가서, 직접 지정이 끊기지 않게 리전은 뺌
    var categoryKey: String { "\(profile)|\(name)" }
}

extension AppConfiguration {
    /// 직접 지정한 게 먼저, 없으면 순서대로 첫 번째로 이름 규칙에 걸리는 카테고리. nil 이면 미분류
    func category(of ref: PipelineRef) -> String? {
        if let assigned = pipelineCategories[ref.categoryKey] {
            if assigned.isEmpty { return nil }
            if categories.contains(where: { $0.name == assigned }) { return assigned }
        }
        return categories.first { $0.matches(pipelineName: ref.name) }?.name
    }

    func assignment(of ref: PipelineRef) -> CategoryAssignment {
        switch pipelineCategories[ref.categoryKey] {
        case nil: .automatic
        case "": .uncategorized
        case let name?: categories.contains(where: { $0.name == name }) ? .category(name) : .automatic
        }
    }

    mutating func assign(_ assignment: CategoryAssignment, to ref: PipelineRef) {
        pipelineCategories[ref.categoryKey] = switch assignment {
        case .automatic: nil
        case .uncategorized: ""
        case .category(let name): name
        }
    }

    /// 미분류 파이프라인은 카테고리별 설정 없이 늘 알림
    func notifiesAbout(_ ref: PipelineRef) -> Bool {
        guard let name = category(of: ref) else { return true }
        return categories.first { $0.name == name }?.notifies ?? true
    }

    /// 새로 만들 땐 originalName 이 nil. 이름을 바꾸면 직접 지정해 둔 파이프라인도 새 이름을 따라감
    mutating func saveCategory(named originalName: String?, as name: String, keywords: String) throws(CategoryEditError) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .emptyName }
        guard !categories.contains(where: { $0.name == trimmed && $0.name != originalName }) else { throw .duplicateName }
        let parsed = PipelineCategory.keywords(from: keywords)
        guard let originalName else {
            categories.append(PipelineCategory(name: trimmed, keywords: parsed))
            return
        }
        guard let index = categories.firstIndex(where: { $0.name == originalName }) else { return }
        categories[index].name = trimmed
        categories[index].keywords = parsed
        if trimmed != originalName {
            pipelineCategories = pipelineCategories.mapValues { $0 == originalName ? trimmed : $0 }
        }
    }

    /// 지운 카테고리로 직접 지정한 파이프라인은 이름 규칙으로 돌아감
    mutating func removeCategory(_ name: String) {
        categories.removeAll { $0.name == name }
        pipelineCategories = pipelineCategories.filter { $0.value != name }
    }

    /// 지우거나 고친 기본 카테고리를 되살림 — 기본에 없는 이름으로 직접 지정한 건 이름 규칙으로 돌아감
    mutating func restoreDefaultCategories() {
        categories = PipelineCategory.defaults
        let names = Set(categories.map(\.name))
        pipelineCategories = pipelineCategories.filter { $0.value.isEmpty || names.contains($0.value) }
    }
}
