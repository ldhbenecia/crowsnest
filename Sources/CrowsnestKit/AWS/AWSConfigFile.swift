import Foundation

/// 프로필마다 aws configure get region 을 띄우면 파이썬 프로세스가 프로필 수만큼 떠서 리전만 ~/.aws/config 에서 직접 읽음
/// 파일에 없는 프로필(credentials 파일에만 있는 것 등)은 nil 이 아니라 모른다고 돌려줘서 aws 로 물어보게 함
struct AWSConfigFile: Sendable {
    private var sections: [String: [String: String]] = [:]  // 프로필 이름 → 키 · 값

    static func load(environment: [String: String] = ProcessInfo.processInfo.environment) -> AWSConfigFile {
        let path = environment["AWS_CONFIG_FILE"].map { ($0 as NSString).expandingTildeInPath }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".aws/config").path(percentEncoded: false)
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return AWSConfigFile() }
        return AWSConfigFile(parsing: text)
    }

    init(parsing text: String = "") {
        var current: String?
        for line in text.components(separatedBy: .newlines) {
            // 들여쓴 줄은 s3 = 아래 같은 중첩 설정이라 프로필 값이 아님
            guard let first = line.first, !first.isWhitespace, first != "#", first != ";" else { continue }
            if first == "[" {
                current = Self.profileName(ofHeader: line)
                if let current, sections[current] == nil { sections[current] = [:] }
                continue
            }
            guard let current, let separator = line.firstIndex(of: "=") else { continue }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            sections[current]?[key] = value
        }
    }

    /// [default] · [profile x] 만 — [sso-session x] 같은 다른 블록은 nil
    private static func profileName(ofHeader line: String) -> String? {
        guard let close = line.firstIndex(of: "]") else { return nil }
        let name = line[line.index(after: line.startIndex)..<close].trimmingCharacters(in: .whitespaces)
        if name == "default" { return name }
        guard name.hasPrefix("profile ") else { return nil }
        return String(name.dropFirst("profile ".count)).trimmingCharacters(in: .whitespaces)
    }

    /// aws sso login 으로 풀 수 있는 프로필인지 — 파일에 없으면 nil
    func usesSingleSignOn(_ profile: String) -> Bool? {
        sections[profile].map { $0["sso_session"] != nil || $0["sso_start_url"] != nil }
    }

    /// 바깥 nil 은 파일에 그 프로필이 없음, 안쪽 nil 은 프로필은 있는데 그 키가 없음
    func value(_ key: String, of profile: String) -> String?? {
        guard let section = sections[profile] else { return nil }
        return .some(section[key].flatMap { $0.isEmpty ? nil : $0 })
    }

    func region(of profile: String) -> String?? {
        value("region", of: profile)
    }
}
