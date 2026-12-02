import Foundation

/// 고른 파이프라인 목록을 다루는 순수 함수 — store 를 띄우지 않고 테스트하려고 밖에 둠
extension Array where Element == PipelineRef {
    func grouped() -> [(profile: String, refs: [PipelineRef])] {
        var groups: [(profile: String, refs: [PipelineRef])] = []
        for ref in self {
            if let index = groups.firstIndex(where: { $0.profile == ref.profile }) {
                groups[index].refs.append(ref)
            } else {
                groups.append((ref.profile, [ref]))
            }
        }
        return groups
    }

    /// 프로필 리전을 바꾸면 고른 파이프라인도 새 리전을 가리키게 — 새 리전에도 같은 이름이 있을 때만
    /// 새 리전의 같은 이름을 이미 골라 뒀으면 옮겨 간 쪽은 버림 — 같은 ref 가 둘이면 행이 하나만 그려지고 해제해도 하나가 남음
    func following(regionsOf catalogs: [ProfileCatalog]) -> [PipelineRef] {
        var seen = Set<PipelineRef>()
        return compactMap { ref in
            let followed: PipelineRef
            if let catalog = catalogs.first(where: { $0.profile == ref.profile }),
               catalog.region != ref.region, catalog.pipelines.contains(ref.name) {
                followed = PipelineRef(profile: ref.profile, region: catalog.region, name: ref.name)
            } else {
                followed = ref
            }
            return seen.insert(followed).inserted ? followed : nil
        }
    }

    /// ref 를 target 자리로 — 아래로 옮기면 target 뒤, 위로 옮기면 target 앞에 놓임
    func moving(_ ref: PipelineRef, to target: PipelineRef) -> [PipelineRef] {
        guard ref != target, let from = firstIndex(of: ref), let to = firstIndex(of: target) else { return self }
        var moved = self
        moved.remove(at: from)
        moved.insert(ref, at: to)
        return moved
    }
}
