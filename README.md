<p align="center">
  <img src="docs/images/icon.png" width="128" alt="Crowsnest icon">
</p>

<h1 align="center">Crowsnest</h1>

<p align="center">Watch your AWS CodePipeline deployments from the macOS menu bar.</p>

<p align="center"><b>English</b> · <a href="README.ko.md">한국어</a></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/panel-light.png">
    <img src="docs/images/panel-dark.png" width="456" alt="Crowsnest panel showing a running build, a pending approval, a failed build, a rejected approval and a successful deployment">
  </picture>
</p>

## Features

- **Menu bar at a glance** — while a deployment runs, the menu bar shows the pipeline name with one bar per stage. When nothing is running it is just an icon.
- **Notifications that mean something** — you get notified when a deployment finishes (succeeded or failed) and when it starts waiting for a manual approval. An approval someone rejected on purpose is shown as **rejected**, not as a failure.
- **Why it failed, right there** — the failing action's error message and a link to its build log, without opening the console.
- **Zero setup** — uses the AWS profiles and SSO sessions already on your Mac. Profiles and pipelines are discovered automatically; nothing is hard-coded.
- **Light on battery** — polling calls the CodePipeline API directly instead of spawning `aws` processes, pauses while the screen is off or locked or the Mac is asleep, refreshes less often while the panel is closed and nothing is running, slows down in Low Power Mode, and stops animations while the panel is closed.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/menubar-light.png">
    <img src="docs/images/menubar-dark.png" width="452" alt="Menu bar states: running, waiting for approval, needs attention, idle">
  </picture>
</p>

| Menu bar | Meaning |
| --- | --- |
| Name + bars | A deployment is running. Solid bars are finished stages, the mid-tone bar is running, faint bars are still to come. |
| Hand + name + hollow bar | Waiting for a manual approval. |
| Icon with a dot | Something failed, or a pipeline could not be read (for example an expired SSO session). Open the panel for details. |
| Icon only | All quiet. |

## Requirements

- macOS 14 or later (Apple silicon)
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) 2.9 or later — `brew install awscli`
- At least one profile set up with `aws configure` or `aws configure sso`
- Read-only permissions: `codepipeline:ListPipelines`, `codepipeline:GetPipelineState`, `codepipeline:ListPipelineExecutions`

## Install

### From Terminal (quickest)

Needs the [GitHub CLI](https://cli.github.com) signed in (`brew install gh && gh auth login`). Paste this into Terminal. It downloads the latest release into a fresh temporary folder, [checks that it was built by this repository's release workflow](#verifying-a-download), and only then puts it in Applications and opens it. Run it again to update.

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

If verification fails nothing is installed. Files downloaded with `curl` don't get the quarantine flag that triggers the "unidentified developer" warning, which is why the check above matters. If `/Applications` isn't writable, replace both `/Applications` with `~/Applications` (create it with `mkdir -p ~/Applications`).

### From the dmg

1. Download `Crowsnest-<version>.dmg` from [Releases](https://github.com/ldhbenecia/crowsnest/releases), [verify it](#verifying-a-download), open it and drag **Crowsnest** onto **Applications**.
2. Run this once in Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Crowsnest.app
   ```

3. Open **Crowsnest** from Applications. The anchor icon appears in the menu bar.

#### Why the command?

Crowsnest is ad-hoc signed but not notarized, because there is no paid Apple Developer account behind it. Without step 2, the first launch is blocked with this warning:

<p align="center">
  <img src="docs/images/gatekeeper-warning.png" width="372" alt="macOS warning: Apple could not verify Crowsnest.app is free of malware, with Move to Trash and Done buttons">
</p>

It means Apple has not scanned the app, not that anything was found. Click **Done** (not **Move to Trash**), run the command from step 2 and open the app again. Instead of the command you can also go to **System Settings → Privacy & Security** and click **Open Anyway** — on macOS 15 and later, right-click → Open no longer skips the warning.

A newly downloaded version is blocked the same way, so repeat step 2 after each update — or switch to the Terminal install above.

### Verifying a download

The release workflow signs a [build provenance attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations) for `Crowsnest.zip` and the dmg. It records which repository, workflow and commit produced the file, so a file swapped on the release page afterwards won't pass. To check a file yourself:

```bash
gh attestation verify ~/Downloads/Crowsnest-<version>.dmg --repo ldhbenecia/crowsnest --signer-workflow ldhbenecia/crowsnest/.github/workflows/release.yml
```

It should end with `✓ Verification succeeded!`. The `.sha256` files next to each download only catch a broken download — they sit in the same release, so they would be replaced along with the file. Releases up to 0.2.4 were published before attestations and can't be verified this way.

### From source

Needs Xcode. The Command Line Tools alone don't ship the SwiftUI macro plugin, so `swift build` fails on `@State`; with only them you can run the non-UI logic tests (`./script/test.sh`).

```bash
git clone https://github.com/ldhbenecia/crowsnest.git
cd crowsnest
./script/build_and_run.sh --install
```

## Usage

1. Click the anchor icon in the menu bar, then **Choose Pipelines** or the `+` button.
2. Pipelines are grouped by profile. Search and tick the ones you want to watch.
3. Click a row to expand every stage and action. Hover a row to reveal a button that opens it in the AWS console.
4. Drag rows to reorder them, or right-click a row for **Move to Top**. When several deployments run at once, the menu bar shows the highest one.
5. Right-click (or Control-click) the menu bar icon for **About Crowsnest** and **Quit**. Settings live in the panel's `···` menu.

<p align="center">
  <img src="docs/images/picker.png" width="336" alt="Pipeline picker grouped by AWS profile">
</p>

The interface is available in English and Korean (한국어). It follows your macOS language by default and can be changed in **Settings → General → Language**.

## Settings

Open **Settings** from the `···` menu in the panel header, or press ⌘, while the panel is open. Changes apply immediately.

<p align="center">
  <img src="docs/images/settings-general.png" width="556" alt="General settings: language, open at login and refresh intervals">
</p>

<p align="center">
  <img src="docs/images/settings-aws.png" width="556" alt="AWS settings: aws CLI path, default region and per-profile visibility and region">
</p>

- **General** — language, open at login, group the panel by AWS profile (role) or category, check for updates, refresh intervals (panel open, panel closed, while deploying or awaiting approval), slow down in Low Power Mode.
- **Notifications** — turn notifications on or off per event (succeeded, failed or stopped, approval needed, rejected), toggle the sound, turn notifications off per category, and show only the status and pipeline name in notifications.
- **Categories** — categories such as production and test, and the name keywords that sort pipelines into them.
- **AWS** — the `aws` executable (shown only when it can't be found), default region, and for every profile whether to show it and which region to use.

### Categories

If production and test pipelines are mixed together, sort them into categories. It starts with **Production** (`prod`, `prd`, `production`, `live`) and **Test** (`dev`, `develop`, `test`, `stg`, `stage`, `staging`, `qa`, `beta`, `sandbox`).

- **Name rules** — a pipeline joins a category when a part of its name split by `-`, `_` or `.` matches a keyword, so `web-api-prod` is production and `product-api` stays uncategorized. The first matching category wins.
- **Choose yourself** — right-click a pipeline in the panel and pick one under **Category**. This beats the name rules.
- **Panel** — once any pipeline has a category, tabs for All, each category and Uncategorized appear at the top. Tabs only filter the view; polling and notifications carry on. You can also group the panel by category in **Settings → General**.
- **Notifications** — turn them off per category in **Settings → Notifications**. Uncategorized pipelines always notify.
- **Edit** — in **Settings → Categories**, press **Edit** to change a name or keywords and **Save** to apply. Delete asks first, and **Restore Defaults** brings back Production and Test.

<p align="center">
  <img src="docs/images/panel-categories.png" width="456" alt="Panel with All, Production and Test tabs, grouped under Production and Test">
  <img src="docs/images/settings-categories.png" width="556" alt="Category settings: name and keywords for Production and Test">
</p>

### Multiple roles

If you switch between several roles, add one profile per role with **+** next to **Profiles**. Every profile is polled at the same time, so all roles show up in one panel. Pick an existing profile to base it on:

- **SSO role** — reuses the base profile's SSO sign-in and only changes the account ID and role name. One `aws sso login` covers all of them.
- **Assume role** — assumes a `role_arn` with the base profile's credentials (`source_profile`). Roles that require MFA are not supported.

The profile is written to `~/.aws/config` with `aws configure set`. To remove it, delete its section from that file.

With many pipelines across roles, set **Group pipelines in the panel** to **By AWS Profile (Role)** in **Settings → General** to show each profile under its own heading.

<p align="center">
  <img src="docs/images/panel-grouped.png" width="456" alt="Panel with pipelines grouped under each profile">
</p>

<p align="center">
  <img src="docs/images/settings-add-profile.png" width="460" alt="Add role profile sheet: base profile, role ARN and new profile name">
</p>

Everything is stored in `~/.config/crowsnest/config.json`, so you can also keep it in your dotfiles. Edits made to the file directly are picked up on the next launch.

| Key | Default | Description |
| --- | --- | --- |
| `defaultRegion` | `"ap-northeast-1"` | Region for profiles that have none in `aws configure` (e.g. SSO-only profiles). |
| `regionOverrides` | `{}` | Region per profile, e.g. `{"billing-team": "us-west-2"}`. Pipelines you already picked follow the new region. |
| `hiddenProfiles` | `[]` | Profiles to leave out. Their pipelines disappear from the panel and are not polled until shown again. |
| `awsCLIPath` | — | Path to the `aws` executable. A path set here is used only if the file is named `aws` and writable only by you or root. When empty, `/opt/homebrew/bin`, `/usr/local/bin` and `/usr/bin` are searched for an executable `aws`, without those checks. |
| `pollIntervalSeconds` | `30` | Refresh interval while the panel is open and nothing is running. |
| `backgroundPollIntervalSeconds` | `180` | Refresh interval while the panel is closed and nothing is running. Opening the panel refreshes right away. |
| `activePollIntervalSeconds` | `10` | Refresh interval while a deployment is running or waiting for approval, whether or not the panel is open. |
| `idlePauseMinutes` | `10` | Stop refreshing after this many minutes without keyboard or mouse input, even during a deployment. `0` turns it off. |
| `slowDownInLowPowerMode` | `true` | Double every interval in Low Power Mode. |
| `notificationsEnabled` | `true` | Master switch for notifications. |
| `notifyOnSuccess` · `notifyOnFailure` · `notifyOnApprovalRequest` · `notifyOnRejection` | `true` | Per-event notifications. |
| `notificationSound` | `true` | Play a sound with notifications. |
| `hidesNotificationDetails` | `false` | Show only the status and pipeline name in notifications. Commit messages, approvers and profile names stay in the panel, so they don't show up on the lock screen or while sharing your screen. |
| `language` | `"system"` | `"system"`, `"en"` or `"ko"`. |
| `panelGrouping` | `"none"` | Show pipelines under headings: `"none"`, `"profile"` or `"category"`. An old `groupByProfile: true` is read as `"profile"`. |
| `categories` | Production, Test | Categories, e.g. `[{"name": "Production", "keywords": ["prod", "live"], "notifies": true}]`. Earlier ones match first. |
| `pipelineCategories` | `{}` | Categories chosen in the panel. Keys are `"profile|pipeline"`; `""` means uncategorized. |
| `checkForUpdates` | `true` | Once a day, when the panel opens, check the latest GitHub release and show a note if it's newer. Only that one request is sent. |

If every pipeline fails to load (offline and so on), Crowsnest retries every 5 minutes until you press refresh. When an SSO session expires it notifies you once and stops calling `aws` until you sign in again, including with `aws sso login` in Terminal.

## What AWS sees

For your security team: Crowsnest is a read-only client that calls the CodePipeline API with your own credentials.

- **Calls** — `ListPipelines` when you open the pipeline picker or the profile list in Settings, or change AWS settings there. Each refresh sends `GetPipelineState` for every selected pipeline, plus `ListPipelineExecutions` (one result) when a pipeline is running or its stages changed. Nothing that approves, retries, or changes a pipeline is ever called.
- **Credentials** — taken from your existing profiles with `aws configure export-credentials`, so CloudTrail shows your own IAM user or role session.
- **User agent** — every request carries `Crowsnest/<version> (+https://github.com/ldhbenecia/crowsnest)`, so the calls are easy to tell apart from the console or the aws CLI.
- **How often** — every 10 seconds while a deployment is running or waiting for approval, every 30 seconds while the panel is open, and every 3 minutes otherwise. Nothing is sent while the screen is off or locked, the Mac is asleep, or there has been no keyboard or mouse input for 10 minutes (`idlePauseMinutes`), even if a deployment is running, so a Mac left on a charger with the screen on stays quiet. Returning checks the local last-input time every 30 seconds without any network call, then refreshes once so anything that finished meanwhile is still notified. If every call fails it retries only every 5 minutes. With 6 pipelines and nothing running, that is about 120 `GetPipelineState` calls an hour while you're at the Mac, instead of 720 before, and none while you're away.

The smallest policy that works. `ListPipelines` has no resource-level permissions, so it needs `"*"`; the other two can be limited to the pipelines people may watch:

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

Without `ListPipelines` the picker stays empty, but pipelines already picked keep refreshing.

## Troubleshooting

**"Session expired · run aws sso login --profile …"**
Press **Sign In** at the top of the panel. It runs `aws sso login` for that profile, opens the browser, and refreshes once you finish signing in there. Profiles that share the same SSO session are all unlocked by one sign-in. You can also run the command in Terminal and press refresh (↻).

<p align="center">
  <img src="docs/images/panel-sign-in.png" width="456" alt="Panel with a Sign In button for a profile whose session expired">
</p>

**"aws CLI not found"**
Install it with `brew install awscli`, or enter the output of `which aws` in **Settings → AWS**.

**A profile shows no pipelines**
Usually the region is wrong. Check `aws configure get region --profile <profile>` and set the profile's region in **Settings → AWS** if needed.

**The menu bar icon is missing**
On Macs with a notch, menu bar items that do not fit are hidden. Remove some items, or ⌘-drag icons to reorder them.

**No notifications**
Check System Settings → Notifications → Crowsnest. Permission is requested on first launch.

**Logs**

```bash
log stream --info --predicate 'subsystem == "com.ldhbenecia.crowsnest"'
```

## Development

```bash
swift build                    # build
./script/test.sh               # tests (passes swift-testing paths when only Command Line Tools are installed)
./script/build_and_run.sh      # assemble the .app and launch it (--logs, --verify, --install)
./script/make_icon.sh          # redraw the app icon and the DMG window background
./script/screenshots.sh        # regenerate the images in docs/images from sample data
```

### Releasing

The version lives in the `VERSION` file. The build writes it into `Info.plist` together with the commit hash and build date, which the About window shows.

```bash
echo 0.2.0 > VERSION && git commit -am "chore: 0.2.0"
git tag v0.2.0 && git push origin main v0.2.0
```

Pushing a `v*` tag runs the [Release workflow](.github/workflows/release.yml): it checks the tag matches `VERSION`, runs the tests, builds `Crowsnest-0.2.0.dmg` and publishes a GitHub Release with the DMG and `Crowsnest-0.2.0.dmg.sha256`.

Release notes are generated from the conventional commits since the previous tag (`feat` → Features, `fix` → Fixes, `perf` → Performance, `refactor` → Changes; `chore`, `ci`, `docs`, `test` and `build` are left out). Preview them before tagging with `./script/release_notes.sh HEAD`. Every push and pull request also runs [CI](.github/workflows/ci.yml) (build and tests).

To build the DMG locally instead, run `./script/package.sh`. Builds are ad-hoc signed and not notarized.

## License

[MIT](LICENSE)
