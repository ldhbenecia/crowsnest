# Crowsnest

AWS CodePipeline 배포 상태를 보여주는 macOS 메뉴바 앱. Swift 6 · SwiftUI + AppKit `NSStatusItem` · macOS 14+ · SwiftPM (Xcode 프로젝트 없음). 기능 · 설정 · 릴리스 절차는 README.ko.md 참고

## 명령

```bash
swift build                          # 빌드
./script/test.sh                     # 테스트 — swift test 대신 항상 이걸 씀 (--filter 그대로 넘어감)
./script/build_and_run.sh            # .app 조립 후 실행 (--logs · --verify · --install)
./script/screenshots.sh              # README 스크린샷을 예시 데이터로 다시 그림 — UI 를 바꾸면 같이 돌림
./script/release_notes.sh HEAD       # 직전 태그부터의 커밋으로 만든 릴리스 노트 미리보기
log show --last 10m --info --predicate 'subsystem == "com.ldhbenecia.crowsnest"'
open -a Crowsnest --args --open-settings        # 설정 창부터 열기
open -a Crowsnest --args --test-notification    # 배포를 기다리지 않고 알림 모양 확인
```

## Command Line Tools 만 있는 환경

- `swift test` 는 swift-testing 을 못 찾음 → `./script/test.sh` 가 경로를 넘겨 줌
- CLT 엔 SwiftUI 매크로 플러그인이 없어서 `@Entry` · `#Preview` 같은 SwiftUI 매크로를 쓰면 앱 빌드가 깨짐. 매크로 없이 직접 씀(`StatusStyle` 의 EnvironmentKey 참고). `@Observable` 은 Observation 플러그인이라 괜찮음
- 꼭 SwiftUI 매크로가 필요하면 Xcode 를 깔고 `xcode-select -s` 로 바꿔야 함. 그래도 README 가 CLT 만으로 빌드된다고 안내하니 기본은 매크로 없이

## 구조에서 지켜야 할 것

- aws CLI 는 `configure list-profiles` · `configure export-credentials` · `sso login` 에만 씀. 리전은 `~/.aws/config` 를 직접 읽고, 파이프라인 조회는 SigV4 서명한 API 직접 호출(`CodePipelineClient`)
- 갱신은 `PipelineStore` 의 폴링 루프 한 곳에서만, 나머지는 `requestRefresh` 로 대기만 깨움. 주기는 `PollSchedule` 한 곳에서만 정함
- 배터리: 폴링마다 프로세스를 띄우지 않음(자격 증명은 `CredentialCache` 가 만료 전까지 재사용), 패널이 닫혀 있으면 애니메이션을 멈춤, 자리 비움 · 저전력 모드에선 덜 부름

## 규칙

- 공개 레포라 코드 · 테스트 · 문서 · 커밋에 회사 정보(회사명, AWS 계정 ID, ARN, 사내 도메인, 실제 파이프라인 · 프로필 이름)를 넣지 않음. 예시는 지어낸 이름으로, 커밋 전에 `git grep` 으로 확인
- 커밋 전에 `/simplify` · `/code-review` · `/security-review` 를 돌리고 반영
- 커밋은 conventional commit (`feat:`, `fix:` …), 논리 단위로 쪼갬. 제목이 그대로 릴리스 노트가 되니 사용자 입장에서 씀. Co-Authored-By 트레일러 없음
- push 는 명시적으로 요청할 때만
- 주석 · 커밋 · 문서는 음슴체, 문장 끝 마침표 없음
- 주석은 코드로 알 수 없는 것(이유 · 제약)만 한두 줄. 코드를 말로 다시 읽어 주는 주석 금지
  - enum case · 프로퍼티 같은 한 줄 선언은 같은 줄 오른쪽에 `// 설명`
  - 메서드 · 타입 · 여러 줄 블록 설명만 선언 위에
- 변수 · 필드 이름은 축약하지 않음
- 화면 · 알림 · 에러 문구는 `L("한국어", "English")` 로 둘 다 씀. 영어 버튼 · 메뉴는 macOS 관례대로 Title Case. 로그는 한국어 그대로
