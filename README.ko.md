<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Crowsnest 아이콘">
</p>

<h1 align="center">Crowsnest</h1>

<p align="center">AWS CodePipeline 배포를 macOS 메뉴바에서 지켜보는 앱</p>

<p align="center"><a href="README.md">English</a> · <b>한국어</b></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/panel-light.png">
    <img src="docs/images/panel-dark.png" width="456" alt="진행 중 · 승인 대기 · 실패 · 반려 · 성공한 배포가 보이는 Crowsnest 패널">
  </picture>
</p>

> 스크린샷은 영어 화면임. 앱은 macOS 언어를 따라 한국어로도 나옴

## 기능

- **메뉴바에서 한눈에** — 배포가 돌고 있으면 파이프라인 이름과 스테이지마다 막대를 보여줌. 쉴 땐 아이콘만
- **꼭 필요한 알림만** — 배포가 끝나면(성공 · 실패) 그리고 수동 승인을 기다리기 시작하면 알림. 사람이 일부러 반려한 건 실패가 아니라 **반려됨** 으로 따로 보여줌
- **실패 이유를 바로** — 실패한 액션의 에러 메시지와 빌드 로그 링크를 콘솔을 안 열고 봄
- **설정할 게 없음** — 맥에 이미 있는 AWS 프로필 · SSO 세션을 그대로 씀. 프로필과 파이프라인을 자동으로 찾아서 따로 적을 게 없음
- **배터리를 거의 안 씀** — 폴링할 때 `aws` 프로세스를 띄우지 않고 CodePipeline API 를 직접 부름. 화면이 꺼지거나 잠기거나 맥이 잠자기 중이면 멈추고, 패널이 닫혀 있고 도는 배포가 없으면 뜸하게, 저전력 모드면 천천히, 패널이 닫혀 있으면 애니메이션도 멈춤

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/menubar-light.png">
    <img src="docs/images/menubar-dark.png" width="452" alt="메뉴바 상태: 진행 중, 승인 대기, 확인 필요, 쉬는 중">
  </picture>
</p>

| 메뉴바 | 뜻 |
| --- | --- |
| 이름 + 막대 | 배포 중. 진한 칸은 끝난 스테이지, 중간 칸은 도는 중, 옅은 칸은 남은 스테이지 |
| 손 + 이름 + 속 빈 칸 | 수동 승인을 기다리는 중 |
| 아이콘 + 점 | 실패했거나 조회가 안 됨(SSO 세션 만료 등). 패널을 열어서 확인 |
| 아이콘만 | 문제 없음 |

## 준비물

- macOS 14 이상 (Apple 실리콘)
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) 2.9 이상 — `brew install awscli`
- `aws configure` 또는 `aws configure sso` 로 등록한 프로필 하나 이상
- 읽기 권한: `codepipeline:ListPipelines` · `codepipeline:GetPipelineState` · `codepipeline:ListPipelineExecutions`

## 설치

### 터미널로 설치 (가장 간단)

[GitHub CLI](https://cli.github.com) 에 로그인돼 있어야 함(`brew install gh && gh auth login`). 터미널에 붙여 넣으면 최신 릴리스를 새 임시 폴더에 받아 [이 저장소의 릴리스 워크플로가 만든 파일인지 확인](#받은-파일-확인하기)한 뒤에만 응용 프로그램에 넣고 실행함. 업데이트도 같은 블록을 다시 실행하면 됨

```bash
if ! command -v gh >/dev/null; then
  echo "Crowsnest: install and sign in to GitHub CLI first: brew install gh && gh auth login"
else
  crowsnest_dir="$(mktemp -d)" &&
  curl -fL https://github.com/ldhbenecia/crowsnest/releases/latest/download/Crowsnest.zip -o "$crowsnest_dir/Crowsnest.zip" &&
  gh attestation verify "$crowsnest_dir/Crowsnest.zip" --repo ldhbenecia/crowsnest --signer-workflow ldhbenecia/crowsnest/.github/workflows/release.yml &&
  { pkill -x Crowsnest; ditto -x -k "$crowsnest_dir/Crowsnest.zip" /Applications && open /Applications/Crowsnest.app; }
  rm -rf "$crowsnest_dir"
fi
```

확인에 실패하면 아무것도 설치하지 않음. `curl` 로 받은 파일에는 "확인되지 않은 개발자" 경고를 띄우는 격리 표시가 붙지 않아서 위의 확인 단계가 중요함. `/Applications` 에 권한이 없다고 나오면 두 군데의 `/Applications` 를 `~/Applications` 로 바꾸면 됨(없으면 `mkdir -p ~/Applications`)

### dmg 로 설치

1. [Releases](https://github.com/ldhbenecia/crowsnest/releases) 에서 `Crowsnest-<버전>.dmg` 를 받아 [확인](#받은-파일-확인하기)한 뒤 열고 **Crowsnest** 를 **Applications** 로 끌어다 놓기
2. 터미널에서 한 번 실행:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Crowsnest.app
   ```

3. 응용 프로그램에서 **Crowsnest** 를 열면 메뉴바에 닻 아이콘이 생김

#### 2번 명령어가 왜 필요하냐면

Crowsnest 는 ad-hoc 서명만 하고 Apple 공증은 받지 않았음(유료 Apple 개발자 계정이 없어서). 2번을 건너뛰면 처음 열 때 이런 창이 뜨고 안 열림:

<p align="center">
  <img src="docs/images/gatekeeper-warning.png" width="372" alt="macOS 경고: Apple은 Crowsnest.app에 악성 코드가 없음을 확인할 수 없습니다. 휴지통으로 이동 · 완료 버튼">
</p>

Apple 이 앱을 검사하지 않았다는 뜻이지 뭔가가 발견됐다는 뜻은 아님. **완료** 를 누르고(**휴지통으로 이동** 말고) 2번 명령어를 실행한 뒤 다시 열면 됨. 명령어 대신 **시스템 설정 → 개인정보 보호 및 보안** 맨 아래의 **그래도 열기** 를 눌러도 됨. macOS 15 부터는 우클릭 → 열기로는 이 창을 넘길 수 없음

새 버전을 받으면 다시 막히니 업데이트할 때마다 2번을 한 번 더 실행. 번거로우면 위의 터미널 설치를 쓰면 됨

### 받은 파일 확인하기

릴리스 워크플로가 `Crowsnest.zip` 과 dmg 에 [빌드 출처 증명](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations)을 붙임. 어느 저장소 · 워크플로 · 커밋이 만든 파일인지 기록돼 있어서 나중에 릴리스 페이지에서 파일만 바꿔치기하면 통과하지 못함. 직접 확인하려면:

```bash
gh attestation verify ~/Downloads/Crowsnest-<버전>.dmg --repo ldhbenecia/crowsnest --signer-workflow ldhbenecia/crowsnest/.github/workflows/release.yml
```

`✓ Verification succeeded!` 로 끝나면 됨. 파일 옆의 `.sha256` 은 다운로드가 깨졌는지만 잡음 — 같은 릴리스에 있어서 파일이 바뀌면 같이 바뀔 수 있음. 0.2.4 까지의 릴리스는 출처 증명을 붙이기 전이라 이 방법으로 확인할 수 없음

### 소스에서 빌드

Xcode 가 필요함. Command Line Tools 만으로는 SwiftUI 매크로 플러그인이 없어서 `swift build` 가 `@State` 에서 실패함. Command Line Tools 만 있으면 UI 가 아닌 로직 테스트(`./script/test.sh`) 정도만 돌릴 수 있음

```bash
git clone https://github.com/ldhbenecia/crowsnest.git
cd crowsnest
./script/build_and_run.sh --install
```

## 사용법

1. 메뉴바의 닻 아이콘을 누르고 **파이프라인 고르기** 또는 `+` 버튼
2. 프로필별로 묶인 목록에서 검색하고 지켜볼 파이프라인을 체크
3. 행을 누르면 스테이지 · 액션을 다 펼쳐서 보여줌. 행에 마우스를 올리면 AWS 콘솔로 가는 버튼이 나옴
4. 행을 끌어서 순서를 바꾸거나, 행을 우클릭해서 **맨 위로**. 여러 배포가 동시에 돌면 메뉴바엔 위에 있는 걸 보여줌
5. 메뉴바 아이콘을 우클릭(또는 Control 클릭)하면 **Crowsnest 정보** · **종료** 가 바로 나옴. 설정은 패널의 `···` 메뉴에 있음

<p align="center">
  <img src="docs/images/picker.png" width="336" alt="AWS 프로필별로 묶인 파이프라인 선택 화면">
</p>

화면 언어는 한국어 · 영어. 기본은 macOS 언어를 따르고 **설정 → 일반 → 언어** 에서 바꿀 수 있음

## 설정

패널 오른쪽 위 `···` 메뉴의 **설정…**, 또는 패널이 열려 있을 때 ⌘, 로 열림. 바꾸면 바로 반영됨

<p align="center">
  <img src="docs/images/settings-general.png" width="556" alt="일반 설정: 언어, 로그인 시 자동 실행, 갱신 주기">
</p>

<p align="center">
  <img src="docs/images/settings-aws.png" width="556" alt="AWS 설정: aws CLI 경로, 기본 리전, 프로필별 보이기와 리전">
</p>

- **일반** — 언어, 로그인할 때 자동 실행, 패널을 AWS 프로필(롤) · 카테고리별로 묶기, 새 버전 확인, 갱신 주기(패널을 열어 두었을 때 · 닫혀 있을 때 · 배포나 승인 대기 중일 때), 저전력 모드에서 천천히
- **알림** — 종류별로 켜고 끄기(성공 · 실패와 중지 · 승인 필요 · 반려), 카테고리별로 켜고 끄기, 소리, 알림에 상태와 파이프라인 이름만 보이기
- **카테고리** — 상용 · 테섭처럼 파이프라인을 나눌 카테고리와 이름 키워드
- **AWS** — `aws` 실행 파일(못 찾았을 때만 보임), 기본 리전, 프로필마다 보일지와 쓸 리전

### 카테고리로 나누기

상용 · 테섭 파이프라인이 섞여 있으면 카테고리로 나눠 볼 수 있음. 처음엔 **상용**(`prod` · `prd` · `production` · `live`)과 **테섭**(`dev` · `develop` · `test` · `stg` · `stage` · `staging` · `qa` · `beta` · `sandbox`)이 들어 있음

- **이름 규칙** — 파이프라인 이름을 `-` · `_` · `.` 로 나눈 조각이 키워드와 같으면 그 카테고리. `web-api-prod` 는 상용, `product-api` 는 미분류. 여러 개에 걸리면 위에 있는 카테고리
- **직접 지정** — 패널에서 파이프라인을 우클릭해 **카테고리** 에서 고름. 이름 규칙보다 먼저임
- **패널** — 카테고리가 붙은 파이프라인이 있으면 위에 전체 · 카테고리 · 미분류 탭이 생김. 탭은 보기만 거르고 조회 · 알림은 그대로. **설정 → 일반** 에서 카테고리별로 묶어 볼 수도 있음
- **알림** — **설정 → 알림** 에서 카테고리마다 끌 수 있음. 미분류는 늘 알림
- **수정** — **설정 → 카테고리** 에서 **편집** 을 눌러 이름 · 키워드를 고치고 **저장** 해야 반영됨. 지울 땐 한 번 더 묻고, 잘못 고쳤으면 **기본값으로 되돌리기** 로 상용 · 테섭을 되살림

<p align="center">
  <img src="docs/images/panel-categories.png" width="456" alt="전체 · 상용 · 테섭 탭이 있고 카테고리별로 묶인 패널">
  <img src="docs/images/settings-categories.png" width="556" alt="카테고리 설정: 상용 · 테섭의 이름과 키워드">
</p>

### 롤 여러 개 쓰기

롤을 번갈아 쓴다면 **프로필** 옆 **+** 로 롤마다 프로필을 하나씩 추가하면 됨. 프로필은 모두 같이 조회해서 롤 전부가 패널 하나에 보임. 이미 있는 프로필을 기준으로 고름

- **SSO 롤** — 기준 프로필의 SSO 로그인을 그대로 쓰고 계정 ID · 롤 이름만 바꿈. `aws sso login` 한 번이면 다 풀림
- **롤 전환** — 기준 프로필의 자격 증명으로 `role_arn` 을 assume 함(`source_profile`). MFA 가 필요한 롤은 못 씀

`aws configure set` 으로 `~/.aws/config` 에 써짐. 지울 때는 그 파일에서 해당 섹션을 지우면 됨

롤마다 파이프라인이 많으면 **설정 → 일반** 의 **패널에서 묶어 보기** 를 **AWS 프로필(롤)별** 로 바꿔서 프로필마다 소제목 아래로 모아 볼 수 있음

<p align="center">
  <img src="docs/images/panel-grouped.png" width="456" alt="프로필마다 소제목 아래로 묶인 패널">
</p>

<p align="center">
  <img src="docs/images/settings-add-profile.png" width="460" alt="롤 프로필 추가 창: 기준 프로필, 롤 ARN, 새 프로필 이름">
</p>

모든 설정은 `~/.config/crowsnest/config.json` 에 저장돼서 dotfiles 로 관리해도 됨. 파일을 직접 고치면 다음 실행 때 반영됨

| 키 | 기본값 | 설명 |
| --- | --- | --- |
| `defaultRegion` | `"ap-northeast-1"` | `aws configure` 에 리전이 없는 프로필(SSO 전용 등)에 쓸 리전 |
| `regionOverrides` | `{}` | 프로필별 리전. 예: `{"billing-team": "us-west-2"}`. 이미 고른 파이프라인도 새 리전을 따라감 |
| `hiddenProfiles` | `[]` | 뺄 프로필. 그 파이프라인은 패널에서 빠지고 다시 보이게 할 때까지 조회하지 않음 |
| `awsCLIPath` | — | `aws` 실행 파일 경로. 여기 적은 경로는 이름이 `aws` 이고 나 · root 만 고칠 수 있는 파일일 때만 씀. 비우면 `/opt/homebrew/bin` · `/usr/local/bin` · `/usr/bin` 에서 실행할 수 있는 `aws` 를 찾고, 이 경로들엔 그 검사를 안 함 |
| `pollIntervalSeconds` | `30` | 패널을 열어 두었고 도는 배포가 없을 때 갱신 주기(초) |
| `backgroundPollIntervalSeconds` | `180` | 패널이 닫혀 있고 도는 배포가 없을 때 갱신 주기(초). 패널을 열면 바로 갱신함 |
| `activePollIntervalSeconds` | `10` | 배포나 승인 대기 중일 때 갱신 주기(초). 패널과 상관없음 |
| `idlePauseMinutes` | `10` | 키보드 · 마우스 입력이 이만큼(분) 없으면 배포 중이어도 갱신을 멈춤. `0` 이면 끔 |
| `slowDownInLowPowerMode` | `true` | 저전력 모드면 모든 주기를 두 배로 |
| `notificationsEnabled` | `true` | 알림 전체 켜기 · 끄기 |
| `notifyOnSuccess` · `notifyOnFailure` · `notifyOnApprovalRequest` · `notifyOnRejection` | `true` | 종류별 알림 |
| `notificationSound` | `true` | 알림 소리 |
| `hidesNotificationDetails` | `false` | 알림에 상태와 파이프라인 이름만 보임. 커밋 메시지 · 승인자 · 프로필 이름은 패널에서만 보여서 잠금 화면 · 화면 공유에 안 드러남 |
| `language` | `"system"` | `"system"` · `"en"` · `"ko"` |
| `panelGrouping` | `"none"` | 패널에서 소제목 아래로 묶기. `"none"` · `"profile"` · `"category"`. 예전 `groupByProfile: true` 는 `"profile"` 로 읽음 |
| `categories` | 상용 · 테섭 | 카테고리 목록. 예: `[{"name": "상용", "keywords": ["prod", "live"], "notifies": true}]`. 위에 있을수록 먼저 걸림 |
| `pipelineCategories` | `{}` | 패널에서 직접 지정한 카테고리. 키는 `"프로필|파이프라인"`, 값이 `""` 면 미분류 |
| `checkForUpdates` | `true` | 패널을 열 때 하루 한 번 GitHub 최신 릴리스를 확인하고 새 버전이면 알려줌. 그 요청 하나만 보냄 |

모든 파이프라인 조회가 실패하면(오프라인 등) 새로고침을 누르기 전까지 5분마다만 다시 시도함. SSO 세션이 만료되면 알림을 한 번 띄우고, 다시 로그인할 때까지 `aws` 를 아예 다시 부르지 않음(터미널에서 `aws sso login` 해도 알아챔)

## AWS 에서는 어떻게 보이나

보안 담당자에게 그대로 보여줘도 되게 정리함. Crowsnest 는 각자의 자격 증명으로 CodePipeline API 를 읽기만 하는 클라이언트임

- **부르는 API** — `ListPipelines` 는 파이프라인 고르기 화면이나 설정의 프로필 목록을 열 때, 거기서 AWS 설정을 바꿀 때만. 갱신할 때마다 고른 파이프라인마다 `GetPipelineState` 를 부르고, 배포가 돌고 있거나 스테이지가 바뀌었을 때만 `ListPipelineExecutions`(1건)를 더 부름. 승인 · 재시도 · 변경하는 API 는 부르지 않음
- **자격 증명** — `aws configure export-credentials` 로 이미 있는 프로필의 것을 씀. CloudTrail 에는 본인 IAM 사용자 · 롤 세션으로 찍힘
- **User-Agent** — 모든 요청에 `Crowsnest/<버전> (+https://github.com/ldhbenecia/crowsnest)` 를 붙여서 콘솔 · aws CLI 호출과 바로 구분됨
- **주기** — 배포나 승인 대기 중이면 10초, 패널을 열어 두었으면 30초, 그 밖엔 3분. 화면이 꺼지거나 잠겼을 때, 맥이 잠자기 중일 때, 키보드 · 마우스 입력이 10분(`idlePauseMinutes`) 없을 때는 배포 중이어도 아무것도 안 보냄. 충전기를 꽂아 화면이 켜진 채 자리를 비워도 조용함. 돌아왔는지는 30초마다 맥의 마지막 입력 시각만 보고(네트워크 호출 없음), 돌아오면 한 번 갱신해서 그사이 끝난 배포도 알림. 전부 실패하면 5분마다만 다시 시도함. 파이프라인 6개를 골라 두고 도는 배포가 없으면 자리에 있을 때 한 시간에 `GetPipelineState` 약 120번(예전엔 720번), 자리를 비우면 0번

돌아가는 데 필요한 최소 정책. `ListPipelines` 는 리소스 단위 권한이 없어서 `"*"` 이고, 나머지 둘은 볼 파이프라인으로 좁힐 수 있음

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "CrowsnestListPipelines",
      "Effect": "Allow",
      "Action": "codepipeline:ListPipelines",
      "Resource": "*"
    },
    {
      "Sid": "CrowsnestReadPipelineState",
      "Effect": "Allow",
      "Action": [
        "codepipeline:GetPipelineState",
        "codepipeline:ListPipelineExecutions"
      ],
      "Resource": "arn:aws:codepipeline:<region>:<account-id>:<pipeline-name>"
    }
  ]
}
```

`ListPipelines` 가 없으면 고르기 화면이 비지만 이미 고른 파이프라인은 계속 갱신됨

## 문제 해결

**"인증 만료 · 터미널에서 aws sso login --profile …"**
패널 맨 위의 **로그인** 을 누르면 그 프로필로 `aws sso login` 을 띄워 브라우저가 열리고, 브라우저에서 로그인을 마치면 바로 다시 조회함. 같은 SSO 세션을 쓰는 프로필은 한 번에 다 풀림. 터미널에서 직접 실행하고 새로고침(↻)을 눌러도 됨

<p align="center">
  <img src="docs/images/panel-sign-in.png" width="456" alt="인증이 만료된 프로필에 로그인 버튼이 뜬 패널">
</p>

**"aws CLI 를 못 찾음"**
`brew install awscli` 로 설치하거나 `which aws` 결과를 **설정 → AWS** 에서 지정

**프로필은 보이는데 파이프라인이 없음**
대부분 리전 문제. `aws configure get region --profile <프로필>` 을 확인하고 필요하면 **설정 → AWS** 에서 그 프로필의 리전을 지정

**메뉴바에 아이콘이 안 보임**
노치가 있는 맥은 메뉴바에 자리가 모자라면 넘치는 아이템이 숨겨짐. 다른 아이템을 줄이거나 ⌘ 를 누른 채 아이콘을 끌어서 순서를 바꾸기

**알림이 안 옴**
시스템 설정 → 알림 → Crowsnest 에서 허용했는지 확인. 처음 실행할 때 권한을 물어봄

**로그 보기**

```bash
log stream --info --predicate 'subsystem == "com.ldhbenecia.crowsnest"'
```

## 개발

```bash
swift build                    # 빌드
./script/test.sh               # 테스트 (Command Line Tools 만 있어도 swift-testing 이 돌게 경로를 넘김)
./script/build_and_run.sh      # .app 으로 조립해서 실행 (--logs · --verify · --install)
./script/make_icon.sh          # 앱 아이콘과 dmg 창 배경 다시 그리기
./script/screenshots.sh        # docs/images 의 스크린샷을 예시 데이터로 다시 그리기
```

### 릴리스

버전은 `VERSION` 파일 하나로 관리함. 빌드할 때 커밋 해시 · 빌드 날짜와 함께 `Info.plist` 에 들어가고 정보 창에 보임

```bash
echo 0.2.0 > VERSION && git commit -am "chore: 0.2.0"
git tag v0.2.0 && git push origin main v0.2.0
```

`v*` 태그를 push 하면 [Release 워크플로](.github/workflows/release.yml)가 태그와 `VERSION` 이 같은지 확인하고, 테스트를 돌리고, `Crowsnest-0.2.0.dmg` 를 만들어 GitHub Release 에 dmg 와 `Crowsnest-0.2.0.dmg.sha256` 을 올림

릴리스 노트는 직전 태그부터의 커밋 메시지로 만들어짐(`feat` → Features, `fix` → Fixes, `perf` → Performance, `refactor` → Changes. `chore` · `ci` · `docs` · `test` · `build` 는 뺌). 태그를 달기 전에 `./script/release_notes.sh HEAD` 로 미리 볼 수 있음. push · PR 마다 [CI](.github/workflows/ci.yml)(빌드 · 테스트)도 돎

로컬에서 dmg 를 만들려면 `./script/package.sh`. ad-hoc 서명만 하고 공증은 하지 않음

## 라이선스

[MIT](LICENSE)
