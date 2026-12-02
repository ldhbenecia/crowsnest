import Foundation

struct ProfileCatalog: Identifiable, Sendable {
    let profile: String
    let region: String
    let pipelines: [String]
    let loadError: String?
    var isHidden = false  // 설정 창 목록엔 남기고 파이프라인은 조회하지 않음
    var configuredRegion: String?  // aws configure 에 적힌 리전 — 설정 창에서 덮어썼을 때 원래 값을 같이 보여주려고

    var id: String { profile }
}

/// 프로필 · 리전 · 자격 증명은 aws CLI 로 읽고, 파이프라인 조회는 API 를 직접 부름
/// 설정은 들고 있지 않음 — 리전 · 숨김을 바꿔도 서비스(자격 증명 캐시)를 새로 만들 필요가 없게
struct CodePipelineService: Sendable {
    private let cli: AWSCommandLine
    private let credentials: CredentialCache
    private let client: CodePipelineClient

    init(cli: AWSCommandLine) {
        self.cli = cli
        credentials = CredentialCache(cli: cli)
        client = CodePipelineClient(credentials: credentials)
    }

    /// 새로고침 버튼 — 방금 aws sso login 했을 수 있어서 자격 증명 실패 기억을 지움
    func forgetCredentialFailures() async {
        await credentials.forgetFailures()
    }

    /// 스테이지 상태만 먼저 받고, 직전과 달라졌을 때만 실행 요약까지 받음 — 쉬는 동안엔 요청이 하나로 줄어듦
    func snapshot(of ref: PipelineRef, previous: PipelineSnapshot?) async -> PipelineSnapshot {
        do {
            let state = try await client.call(
                "GetPipelineState", GetPipelineStateRequest(name: ref.name),
                profile: ref.profile, region: ref.region, as: GetPipelineStateResponse.self
            )
            if let previous, let execution = previous.execution {
                let reused = PipelineSnapshot(ref: ref, execution: execution, state: state)
                if reused.canReuseExecution(of: previous) {
                    return reused
                }
            }
            let executions = try await client.call(
                "ListPipelineExecutions", ListPipelineExecutionsRequest(pipelineName: ref.name, maxResults: 1),
                profile: ref.profile, region: ref.region, as: ListPipelineExecutionsResponse.self
            )
            return PipelineSnapshot(ref: ref, executions: executions, state: state)
        } catch {
            return .failed(ref, error: error)
        }
    }

    func loadCatalogs(using configuration: AppConfiguration) async throws -> [ProfileCatalog] {
        let profiles = try await cli.profileNames()
        let configFile = AWSConfigFile.load()

        let catalogs = await withTaskGroup(of: ProfileCatalog.self) { group in
            for profile in profiles {
                group.addTask { await catalog(of: profile, configuration: configuration, configFile: configFile) }
            }
            return await group.reduce(into: [String: ProfileCatalog]()) { $0[$1.profile] = $1 }
        }
        return profiles.compactMap { catalogs[$0] }
    }

    private func catalog(of profile: String, configuration: AppConfiguration, configFile: AWSConfigFile) async -> ProfileCatalog {
        // 덮어썼어도 원래 값을 보여줘야 해서 늘 읽음 — 파일에 없는 프로필만 aws 에 물어봄
        // 덮어썼으면 조회에 필요 없는 값이라 기다리지 않고 파이프라인 목록과 같이 받음
        async let configuredRegion = configuredRegion(of: profile, in: configFile)
        let isHidden = configuration.hiddenProfiles.contains(profile)
        let region: String
        if configuration.regionOverrides[profile] != nil {
            region = configuration.region(of: profile, configured: nil)
        } else {
            region = configuration.region(of: profile, configured: await configuredRegion)
        }
        var pipelines: [String] = []
        var loadError: String?
        if !isHidden {
            do {
                pipelines = try await pipelineNames(profile: profile, region: region)
            } catch {
                loadError = error.localizedDescription
            }
        }
        return ProfileCatalog(
            profile: profile, region: region, pipelines: pipelines, loadError: loadError,
            isHidden: isHidden, configuredRegion: await configuredRegion
        )
    }

    private func configuredRegion(of profile: String, in configFile: AWSConfigFile) async -> String? {
        if let region = configFile.region(of: profile) { return region }
        return await cli.configValue("region", profile: profile)
    }

    private func pipelineNames(profile: String, region: String) async throws -> [String] {
        var names: [String] = []
        var nextToken: String?
        repeat {
            let page = try await client.call(
                "ListPipelines", ListPipelinesRequest(nextToken: nextToken),
                profile: profile, region: region, as: ListPipelinesResponse.self
            )
            names += page.pipelines.map(\.name)
            nextToken = page.nextToken
        } while nextToken != nil
        return names.sorted()
    }
}
