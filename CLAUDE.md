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
- 최근 CLT(27.x) 의 macOS 27 SDK 는 `@State` · `@FocusState` 를 SwiftUIMacros 플러그인으로 푸는데 CLT 엔 그 플러그인이 없어서 그냥 `swift build` 는 깨짐
- CLT 에 같이 들어 있는 macOS 26.5 SDK 로 빌드하면 됨. 테스트는 swift-testing 매크로 플러그인 경로도 넘겨야 함
  - 빌드 · 번들: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./script/bundle.sh`
  - 테스트 · 스크린샷: 같은 `SDKROOT` 에 `./script/test.sh -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing` (스크린샷은 `CROWSNEST_SCREENSHOT_DIRECTORY` 도)
- `@Entry` · `#Preview` 같은 SwiftUI 매크로는 새로 들이지 않음. `@Observable` 은 Observation 플러그인이라 괜찮음

## 구조에서 지켜야 할 것

- aws CLI 는 `configure list-profiles` · `configure export-credentials` · `sso login` 에만 씀. 리전은 `AWSConfigFile` 이 `~/.aws/config` 를 직접 읽고, 파이프라인 조회는 SigV4 서명한 API 직접 호출(`CodePipelineClient`)
- `~/.aws` 설정 파일이 바뀌었는지는 `AWSConfigStamp` 로 봄 — 바뀌면 받아 둔 자격 증명을 버리고 프로필 목록을 다시 불러옴
- 갱신은 `PollLoop` 한 곳에서만, 나머지는 `requestRefresh`(바로 갱신) · `reschedule`(주기만 다시 계산)로 대기만 깨움. 주기는 `PollSchedule` 한 곳에서만 정함. 화면 꺼짐 · 잠금 · 잠자기 · 자리 비움 멈춤도 `PollLoop` 가 맡음
- 알릴지 말지는 `DeployNotifier`(직전 상태 기억) · `DeployNotification.make`(판정), 로그인 필요 알림은 `SignInReminder` 에서 정하고 띄우는 건 `PipelineStore`
- 설정을 바꿨을 때 무엇을 다시 할지는 `ConfigurationChange` 값 하나로 정함 — 규칙을 바꾸면 테스트도 같이
- 파이프라인이 어느 카테고리인지는 `AppConfiguration.category(of:)` 한 곳에서만 정함(직접 지정 → 이름 규칙). 패널 탭 · 묶기 · 알림이 다 이걸 씀
- 새 버전 안내는 `UpdateState`, 고른 파이프라인 목록 다루기는 `PipelineSelection` 의 순수 함수. store 를 안 띄우고 테스트할 수 있는 건 이렇게 밖으로 뺌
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
