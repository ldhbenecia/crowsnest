import AppKit
import SwiftUI

/// 바꾸는 즉시 config.json 에 쓰고 재시작 없이 반영
/// macOS 설정 창처럼 툴바에 아이콘 탭 — SwiftUI TabView 는 가운데 세그먼트로 나와서 AppKit 탭 컨트롤러를 씀
@MainActor
enum SettingsWindow {
    private static var labels: [(item: NSTabViewItem, label: () -> String)] = []

    private static let tabs: NSTabViewController = {
        let store = PipelineStore.shared
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(tab({ L("일반", "General") }, symbol: "gearshape") { GeneralSettings(store: store) })
        tabs.addTabViewItem(tab({ L("알림", "Notifications") }, symbol: "bell") { NotificationSettings(store: store) })
        tabs.addTabViewItem(tab({ L("카테고리", "Categories") }, symbol: "tag") { CategorySettings(store: store) })
        // 프로필이 많으면 끝없이 길어져서 이 탭만 높이를 묶고 안에서 스크롤
        tabs.addTabViewItem(tab({ "AWS" }, symbol: "cloud", maximumHeight: 560) { AWSSettings(store: store) })
        // 만드는 중인 tabs 를 직접 넘김 — relabel 이 static tabs 를 다시 읽으면 아직 초기화 중이라 앱이 죽음
        relabel(tabs)
        observeLanguage(of: tabs, from: store.configuration.language)
        return tabs
    }()

    private static let window = AppWindow(title: nil, hidesTitleBar: false, contentViewController: tabs)  // 창 제목은 탭 컨트롤러가 선택된 탭 이름으로 붙임

    static let width: CGFloat = 500

    static func show() {
        window.show()
    }

    /// 탭 이름은 AppKit 쪽이라 언어가 바뀌면 직접 다시 붙임 — 다른 설정이 바뀔 때도 불리니 언어가 실제로 바뀐 때만
    private static func observeLanguage(of tabs: NSTabViewController, from language: AppLanguage) {
        withObservationTracking {
            _ = PipelineStore.shared.configuration
        } onChange: {
            DispatchQueue.main.async {
                let current = PipelineStore.shared.configuration.language
                if current != language { relabel(tabs) }
                observeLanguage(of: tabs, from: current)
            }
        }
    }

    private static func relabel(_ tabs: NSTabViewController) {
        for (item, label) in labels {
            item.label = label()
            item.viewController?.title = label()
        }
        // 열려 있는 창 제목은 탭을 바꿔야 갱신돼서 지금 탭 이름으로 바로 맞춤
        if let selected = tabs.tabView.selectedTabViewItem {
            tabs.view.window?.title = selected.label
        }
    }

    /// 탭마다 내용 높이가 달라서 창이 탭을 바꿀 때 그 높이로 맞춰짐
    /// 언어를 바꾸면 탭 내용을 다시 그리게 여기서 LanguageScope 로 감쌈 — 탭을 더할 때 빠뜨리지 않게
    private static func tab(
        _ label: @escaping () -> String,
        symbol: String,
        maximumHeight: CGFloat? = nil,
        @ViewBuilder _ content: () -> some View
    ) -> NSTabViewItem {
        let sized = LanguageScope(store: PipelineStore.shared, content: content)
            .frame(width: width)
            .frame(maxHeight: maximumHeight)
            .fixedSize(horizontal: false, vertical: maximumHeight == nil)
        let controller = NSHostingController(rootView: sized)
        controller.sizingOptions = .preferredContentSize
        let item = NSTabViewItem(viewController: controller)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        labels.append((item, label))
        return item
    }
}

@MainActor
private func setting<Value>(_ store: PipelineStore, _ keyPath: WritableKeyPath<AppConfiguration, Value>) -> Binding<Value> {
    Binding(
        get: { store.configuration[keyPath: keyPath] },
        set: { newValue in store.updateConfiguration { $0[keyPath: keyPath] = newValue } }
    )
}

private struct SettingsActionRow: View {
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack {
            Text(text)
                .foregroundStyle(.secondary)
            Spacer()
            Button(button, action: action)
        }
    }
}

/// 섹션 각주 — Form 은 각주를 내용 폭만큼만 잡아서 가운데로 떠 보여서 왼쪽에 붙임
/// 문장마다 따로 줄을 잡음 — 이어 쓰면 한두 단어만 다음 줄로 넘어가서, 한 문장이 한 줄(13pt, 약 430pt)에 들어가게 씀
private struct SettingsFooter: View {
    let sentences: [String]

    init(_ sentences: String...) {
        self.sentences = sentences
    }

    init(sentences: [String]) {
        self.sentences = sentences
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(sentences.indices, id: \.self) { Text(sentences[$0]) }
        }
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GeneralSettings: View {
    let store: PipelineStore
    @State private var loginItem = LoginItem()

    private static let idleIntervals = [15, 30, 60, 120, 300]
    private static let backgroundIntervals = [60, 120, 180, 300, 600]
    private static let activeIntervals = [5, 10, 15, 30]
    private static let idlePauseMinutes = [0, 5, 10, 15, 30]

    var body: some View {
        Form {
            Section {
                // 메서드를 setter 로 바로 넘기면 Command Line Tools 컴파일러가 죽어서 클로저로 감쌈
                Picker(L("언어", "Language"), selection: setting(store, \.language)) {
                    Text(L("시스템 설정 따름", "System Default")).tag(AppLanguage.system)
                    Text("한국어").tag(AppLanguage.korean)
                    Text("English").tag(AppLanguage.english)
                }
                Toggle(L("로그인할 때 자동으로 실행", "Open at login"), isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) }))
                if loginItem.needsApproval {
                    SettingsActionRow(
                        text: L("시스템 설정에서 허용해야 켜짐", "Requires approval in System Settings"),
                        button: L("로그인 항목 열기", "Open Login Items"),
                        action: loginItem.openSystemSettings
                    )
                }
                if let errorMessage = loginItem.errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                }
                Picker(L("패널에서 묶어 보기", "Group pipelines in the panel"), selection: setting(store, \.panelGrouping)) {
                    Text(L("안 묶음", "None")).tag(PanelGrouping.none)
                    Text(L("AWS 프로필(롤)별", "By AWS Profile (Role)")).tag(PanelGrouping.profile)
                    Text(L("카테고리별", "By Category")).tag(PanelGrouping.category)
                }
            }

            Section {
                Toggle(L("새 버전 확인", "Check for updates"), isOn: setting(store, \.checkForUpdates))
            } footer: {
                SettingsFooter(L(
                    "하루 한 번 패널을 열 때 GitHub 최신 릴리스를 보고 새 버전이 있으면 알려줌",
                    "Once a day, opening the panel checks GitHub for a new release"
                ))
            }

            Section {
                choicePicker(L("패널을 열어 두었을 때", "While the panel is open"), \.pollIntervalSeconds, Self.idleIntervals, label: Self.describe(seconds:))
                choicePicker(L("패널이 닫혀 있을 때", "While the panel is closed"), \.backgroundPollIntervalSeconds, Self.backgroundIntervals, label: Self.describe(seconds:))
                choicePicker(L("배포 · 승인 대기 중일 때", "While deploying or awaiting approval"), \.activePollIntervalSeconds, Self.activeIntervals, label: Self.describe(seconds:))
                choicePicker(L("자리를 비우면 멈춤", "Pause when away"), \.idlePauseMinutes, Self.idlePauseMinutes) { minutes in
                    minutes == 0 ? L("안 멈춤", "Never") : L("\(minutes)분 동안 입력이 없으면", "After \(minutes) minutes without input")
                }
                Toggle(L("저전력 모드에서는 두 배로 천천히", "Refresh half as often in Low Power Mode"), isOn: setting(store, \.slowDownInLowPowerMode))
            } header: {
                Text(L("갱신 주기", "Refresh Interval"))
            } footer: {
                SettingsFooter(
                    L("배포나 승인 대기가 있으면 패널을 닫아 두어도 빠르게 갱신함", "Refreshes quickly while anything is deploying or awaiting approval."),
                    L("화면이 꺼지거나 잠겼을 때, 잠자기 · 자리 비움 중엔 멈추고 돌아오면 갱신함", "Pauses while the screen is off or locked or you're away.")
                )
            }
        }
        .formStyle(.grouped)
        // 창을 다시 쓰고 있어서, 시스템 설정에서 허용하고 돌아왔을 때도 새로 읽음
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }

    /// 설정 파일에 목록에 없는 값을 적어뒀어도 선택지에 보이게
    private func choicePicker(
        _ title: String,
        _ keyPath: WritableKeyPath<AppConfiguration, Int>,
        _ presets: [Int],
        label: @escaping (Int) -> String
    ) -> some View {
        let current = store.configuration[keyPath: keyPath]
        let options = presets.contains(current) ? presets : (presets + [current]).sorted()
        return Picker(title, selection: setting(store, keyPath)) {
            ForEach(options, id: \.self) { Text(label($0)).tag($0) }
        }
    }

    private static func describe(seconds: Int) -> String {
        seconds < 60
            ? L("\(seconds)초마다", "Every \(seconds) seconds")
            : L("\(seconds / 60)분마다", seconds == 60 ? "Every minute" : "Every \(seconds / 60) minutes")
    }
}

struct NotificationSettings: View {
    let store: PipelineStore

    var body: some View {
        Form {
            Section {
                Toggle(L("배포 알림", "Deployment notifications"), isOn: setting(store, \.notificationsEnabled))
            } footer: {
                SettingsFooter(L("돌던 배포가 끝나거나 승인 대기에 들어갈 때만 알림", "Only when a running deployment finishes or needs approval"))
            }

            Section(L("알림 받을 일", "Notify me when")) {
                Toggle(L("배포 완료", "A deployment succeeds"), isOn: setting(store, \.notifyOnSuccess))
                Toggle(L("실패 · 중지", "A deployment fails or stops"), isOn: setting(store, \.notifyOnFailure))
                Toggle(L("승인 필요", "An approval is needed"), isOn: setting(store, \.notifyOnApprovalRequest))
                Toggle(L("반려", "An approval is rejected"), isOn: setting(store, \.notifyOnRejection))
            }
            .disabled(!store.configuration.notificationsEnabled)

            if !store.configuration.categories.isEmpty {
                Section {
                    ForEach(store.configuration.categories, id: \.name) { category in
                        Toggle(category.name, isOn: Binding(
                            get: { category.notifies },
                            set: { notifies in
                                store.updateConfiguration { configuration in
                                    guard let index = configuration.categories.firstIndex(where: { $0.name == category.name }) else { return }
                                    configuration.categories[index].notifies = notifies
                                }
                            }
                        ))
                    }
                } header: {
                    Text(L("알림 받을 카테고리", "Notify for categories"))
                } footer: {
                    SettingsFooter(L("미분류 파이프라인은 늘 알림", "Uncategorized pipelines always notify"))
                }
                .disabled(!store.configuration.notificationsEnabled)
            }

            Section {
                Toggle(L("소리", "Play sound"), isOn: setting(store, \.notificationSound))
                    .disabled(!store.configuration.notificationsEnabled)
                Toggle(L("알림에 상태와 파이프라인 이름만 보이기", "Show only status and pipeline name"), isOn: setting(store, \.hidesNotificationDetails))
                    .disabled(!store.configuration.notificationsEnabled)
                SettingsActionRow(
                    text: L("배너 모양 · 집중 모드는 macOS 가 관리함", "Banner style and Focus are managed by macOS"),
                    button: L("시스템 알림 설정", "Notification Settings")
                ) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(BuildInfo.bundleIdentifier)") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct CategorySettings: View {
    let store: PipelineStore
    @State private var editing: CategoryEditTarget?
    @State private var deleting: PipelineCategory?
    @State private var isRestoringDefaults = false

    var body: some View {
        Form {
            Section {
                if store.configuration.categories.isEmpty {
                    Text(L("카테고리가 없음", "No categories"))
                        .foregroundStyle(.secondary)
                }
                ForEach(store.configuration.categories, id: \.name) { category in
                    CategoryRow(
                        category: category,
                        edit: { editing = .existing(category) },
                        delete: { deleting = category }
                    )
                }
            } footer: {
                SettingsFooter(
                    L("파이프라인 이름을 - _ . 로 나눈 조각이 키워드와 같으면 그 카테고리에 들어감", "A pipeline joins a category when a part of its name split by - _ . matches a keyword."),
                    L("여러 개에 걸리면 위에 있는 카테고리. 패널에서 우클릭해 직접 정할 수도 있음", "The first match wins. Right-click a pipeline in the panel to choose one yourself.")
                )
            }

            Section {
                HStack {
                    Button(L("카테고리 추가", "Add Category")) { editing = .new }
                    Spacer()
                    Button(L("기본값으로 되돌리기", "Restore Defaults")) { isRestoringDefaults = true }
                        .disabled(store.configuration.categories == PipelineCategory.defaults)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { target in
            CategoryEditorSheet(store: store, target: target)
        }
        .confirmationDialog(
            L("‘\(deleting?.name ?? "")’ 카테고리를 지울까요?", "Delete the “\(deleting?.name ?? "")” category?"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button(L("지우기", "Delete"), role: .destructive) {
                if let name = deleting?.name {
                    store.updateConfiguration { $0.removeCategory(name) }
                }
                deleting = nil
            }
        } message: {
            Text(L("이 카테고리로 직접 지정한 파이프라인은 이름 규칙으로 돌아감", "Pipelines you assigned to it go back to the name rules."))
        }
        .confirmationDialog(
            L("기본 카테고리로 되돌릴까요?", "Restore the default categories?"),
            isPresented: $isRestoringDefaults
        ) {
            Button(L("되돌리기", "Restore"), role: .destructive) {
                store.updateConfiguration { $0.restoreDefaultCategories() }
            }
        } message: {
            Text(L("지금 카테고리는 지워지고 상용 · 테섭과 기본 키워드만 남음", "Your categories are replaced with Production and Test and their default keywords."))
        }
    }
}

enum CategoryEditTarget: Identifiable {
    case new
    case existing(PipelineCategory)

    var id: String {
        switch self {
        case .new: ""
        case .existing(let category): category.name
        }
    }
}

/// 보기만 — 고치는 건 편집 시트에서 저장을 눌러야 반영돼서 실수로 바뀌지 않음
private struct CategoryRow: View {
    let category: PipelineCategory
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(category.name)
                Text(category.keywords.isEmpty ? L("키워드 없음 · 직접 지정한 것만", "No keywords · assigned only") : category.keywords.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button(L("편집", "Edit"), action: edit)
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L("카테고리 지우기", "Delete Category"))
        }
        .padding(.vertical, 2)
    }
}

struct CategoryEditorSheet: View {
    let store: PipelineStore
    let target: CategoryEditTarget
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var keywords: String
    @State private var error: CategoryEditError?

    init(store: PipelineStore, target: CategoryEditTarget) {
        self.store = store
        self.target = target
        if case .existing(let category) = target {
            _name = State(initialValue: category.name)
            _keywords = State(initialValue: category.keywords.joined(separator: ", "))
        } else {
            _name = State(initialValue: "")
            _keywords = State(initialValue: "")
        }
    }

    private var originalName: String? {
        if case .existing(let category) = target { category.name } else { nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField(L("이름", "Name"), text: $name, prompt: Text(L("상용", "Production")))
                    TextField(L("키워드", "Keywords"), text: $keywords, prompt: Text(verbatim: "prod, live"))
                } footer: {
                    SettingsFooter(L("쉼표로 구분. 대소문자는 안 가림", "Comma-separated, case-insensitive."))
                }
            }
            .formStyle(.grouped)

            HStack {
                if let error {
                    Text(error.message)
                        .foregroundStyle(.red)
                }
                Spacer()
                Button(L("취소", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(originalName == nil ? L("추가", "Add") : L("저장", "Save"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 420)
    }

    private func save() {
        do {
            try store.saveCategory(named: originalName, as: name, keywords: keywords)
            dismiss()
        } catch {
            self.error = error
        }
    }
}

struct AWSSettings: View {
    let store: PipelineStore

    var body: some View {
        Form {
            if store.isAWSCLIMissing {
                Section {
                    AWSCLIPathRow(store: store)
                } header: {
                    Text("aws CLI")
                } footer: {
                    SettingsFooter(L(
                        "프로필 · 자격 증명을 읽을 때만 씀. 파이프라인은 앱이 API 로 직접 조회함",
                        "Only reads profiles and credentials. Pipelines come from the API."
                    ))
                }
            }

            Section {
                Picker(L("기본 리전", "Default region"), selection: setting(store, \.defaultRegion)) {
                    RegionOptions(current: store.configuration.defaultRegion) { $0 }
                }
            } footer: {
                SettingsFooter(sentences: [
                    L("aws configure 에 region 이 없는 프로필(SSO 전용 등)에 씀", "Used for profiles without a region in aws configure (e.g. SSO-only)"),
                    store.discardedRegionNotice,
                ].compactMap { $0 })
            }

            ProfileSettings(store: store)

            Section {
                SettingsActionRow(
                    text: L("모든 설정은 config.json 에 저장됨", "All settings are stored in config.json"),
                    button: L("Finder 에서 보기", "Show in Finder")
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([AppConfiguration.fileURL])
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ProfileSettings: View {
    let store: PipelineStore
    @State private var isAddingProfile = false

    var body: some View {
        Section {
            if store.catalogs.isEmpty {
                HStack(spacing: 8) {
                    if store.isLoadingCatalogs {
                        ProgressView().controlSize(.small)
                    }
                    Text(store.isLoadingCatalogs
                        ? L("프로필을 불러오는 중", "Loading profiles")
                        : store.catalogError ?? L("aws configure 에 등록된 프로필이 없음", "No profiles in aws configure"))
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(store.catalogs) { catalog in
                let override = store.configuration.regionOverrides[catalog.profile]
                HStack(spacing: 10) {
                    Toggle(isOn: Binding(
                        get: { !store.configuration.hiddenProfiles.contains(catalog.profile) },
                        set: { isVisible in
                            store.updateConfiguration { configuration in
                                configuration.hiddenProfiles.removeAll { $0 == catalog.profile }
                                if !isVisible { configuration.hiddenProfiles.append(catalog.profile) }
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(catalog.profile)
                            // 덮어쓴 상태면 원래 값을 보여줌 — 되돌리기는 오른쪽 메뉴의 맨 위 항목
                            if override != nil {
                                Text(catalog.configuredRegion.map { L("aws configure 값 \($0)", "aws configure: \($0)") }
                                    ?? L("aws configure 값 없음", "Not set in aws configure"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    Spacer()
                    Picker(L("리전", "Region"), selection: Binding(
                        get: { override },
                        set: { region in store.updateConfiguration { $0.regionOverrides[catalog.profile] = region } }
                    )) {
                        let followed = store.configuration.followedRegion(configured: catalog.configuredRegion)  // 칸이 좁아서 리전 값만 괄호로
                        Text(L("aws configure 따름 (\(followed))", "From aws configure (\(followed))")).tag(String?.none)
                        Divider()
                        RegionOptions(current: override) { String?.some($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        } header: {
            HStack {
                Text(L("프로필", "Profiles"))
                Spacer()
                ToolbarIconButton(
                    systemName: "plus",
                    help: L("롤 프로필 추가", "Add Role Profile"),
                    action: { isAddingProfile = true }
                )
                .disabled(store.catalogs.isEmpty)
                ToolbarIconButton(
                    systemName: "arrow.clockwise",
                    help: L("프로필 목록 다시 불러오기", "Reload profiles"),
                    isBusy: store.isLoadingCatalogs,
                    action: store.reloadCatalogs
                )
            }
        } footer: {
            SettingsFooter(L(
                "체크를 끄면 그 프로필은 패널 · 고르기 목록에서 빠지고 조회도 안 함",
                "Unchecked profiles are hidden from the panel and not polled"
            ))
        }
        .onAppear(perform: store.loadCatalogsIfNeeded)
        .sheet(isPresented: $isAddingProfile) {
            AddRoleProfileSheet(store: store)
        }
    }
}

/// 롤을 여러 개 쓸 때 — 이미 있는 프로필을 골라 롤만 다른 프로필을 ~/.aws/config 에 추가
struct AddRoleProfileSheet: View {
    let store: PipelineStore
    @Environment(\.dismiss) private var dismiss
    @State private var baseProfile: String
    @State private var base: RoleProfile.BaseSettings?
    @State private var usesSingleSignOn = false
    @State private var accountID = ""
    @State private var roleName = ""
    @State private var roleARN = ""
    @State private var name = ""
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(store: PipelineStore) {
        self.store = store
        _baseProfile = State(initialValue: store.catalogs.first?.profile ?? "")
    }

    private var profile: RoleProfile {
        let trimmed = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let role: RoleProfile.Role = usesSingleSignOn
            ? .singleSignOn(accountID: trimmed(accountID), roleName: trimmed(roleName))
            : .assumeRole(roleARN: trimmed(roleARN))
        return RoleProfile(name: trimmed(name), baseProfile: baseProfile, role: role)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker(L("기준 프로필", "Based on"), selection: $baseProfile) {
                        ForEach(store.catalogs) { catalog in
                            Text(catalog.profile).tag(catalog.profile)
                        }
                    }
                    // SSO 로그인 정보는 기준 프로필에서 가져와서 기준이 SSO 일 때만 방식을 고를 수 있음
                    if base?.usesSingleSignOn == true {
                        Picker(L("방식", "Method"), selection: $usesSingleSignOn) {
                            Text(L("SSO 롤", "SSO Role")).tag(true)
                            Text(L("롤 전환 (role_arn)", "Assume Role (role_arn)")).tag(false)
                        }
                        .pickerStyle(.segmented)
                    }
                } footer: {
                    // 시트가 좁아서(각주 약 390pt) 두 문장으로 나눔
                    if base == nil {
                        SettingsFooter(L("기준 프로필 설정을 읽는 중", "Reading the base profile"))
                    } else if usesSingleSignOn {
                        SettingsFooter(
                            L("기준 프로필과 같은 SSO 로그인을 씀", "Uses the base profile's SSO sign-in."),
                            L("aws sso login 은 한 번이면 됨", "One aws sso login covers both.")
                        )
                    } else {
                        SettingsFooter(
                            L("기준 프로필의 자격 증명으로 이 롤을 assume 함", "Assumes this role with the base profile's credentials."),
                            L("MFA 가 필요한 롤은 못 씀", "Roles that require MFA aren't supported.")
                        )
                    }
                }

                Section {
                    if usesSingleSignOn {
                        TextField(L("계정 ID", "Account ID"), text: $accountID, prompt: Text(verbatim: "123456789012"))
                        TextField(L("롤 이름", "Role name"), text: $roleName, prompt: Text(verbatim: "ReadOnlyAccess"))
                    } else {
                        TextField(L("롤 ARN", "Role ARN"), text: $roleARN, prompt: Text(verbatim: "arn:aws:iam::123456789012:role/Name"))
                    }
                    TextField(L("새 프로필 이름", "New profile name"), text: $name, prompt: Text(verbatim: "team-readonly"))
                } footer: {
                    SettingsFooter(L("~/.aws/config 에 추가됨. 지울 때는 그 파일에서 직접 지움", "Added to ~/.aws/config. Remove it from that file to delete it."))
                }
            }
            .formStyle(.grouped)
            .disabled(isSaving)

            HStack {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
                Spacer()
                Button(L("취소", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L("추가", "Add"), action: add)
                    .keyboardShortcut(.defaultAction)
                    // 기준 프로필 설정을 읽는 동안엔 무엇을 쓸지 아직 모름
                    .disabled(isSaving || name.isEmpty || base == nil)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
        .task(id: baseProfile) {
            base = nil
            let loaded = await store.baseSettings(of: baseProfile)
            // 기준 프로필을 빨리 바꾸면 늦게 끝난 앞 조회가 새 값을 덮어쓸 수 있음
            guard !Task.isCancelled else { return }
            base = loaded
            usesSingleSignOn = loaded.usesSingleSignOn
        }
    }

    private func add() {
        guard let base else { return }
        let profile = profile
        if let error = profile.validationError(existingProfiles: store.catalogs.map(\.profile)) {
            errorMessage = error
            return
        }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await store.add(profile, base: base)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

/// aws 를 못 찾았을 때만 보임 — 직접 칠 일 없이 Finder 에서 고르고, 자동으로 찾기로 되돌림
private struct AWSCLIPathRow: View {
    let store: PipelineStore
    @State private var pickError: String?

    private var isCustom: Bool { store.configuration.awsCLIPath != nil }

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(store.configuration.awsCLIPath ?? L("못 찾음", "Not found"))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Text(store.configuration.awsCLIPath.map { AWSCommandLine.rejectionReason(forChosen: $0) ?? L("고른 경로를 쓸 수 없음", "Can't use the chosen path") }
                        ?? L("brew · 기본 경로에 없음", "Not in Homebrew or default paths"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button(L("변경…", "Change…"), action: choose)
                if isCustom {
                    Button(L("자동으로", "Use Default")) { store.updateConfiguration { $0.awsCLIPath = nil } }
                }
            }
        } label: {
            Text(L("실행 파일", "Executable"))
            if let pickError {
                Text(pickError)
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = L("aws 실행 파일 선택 — 터미널에서 which aws 로 경로 확인", "Choose the aws executable — run which aws in Terminal to find it")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        // /opt/homebrew/bin 같은 숨김 경로도 보여야 고를 수 있음
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: store.awsCLIPath.map { ($0 as NSString).deletingLastPathComponent } ?? "/usr/local/bin")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.path(percentEncoded: false)
        if let reason = AWSCommandLine.rejectionReason(forChosen: path) {
            pickError = reason
            return
        }
        pickError = nil
        store.updateConfiguration { $0.awsCLIPath = path }
    }
}

/// 설정 파일에 목록에 없는 리전을 적어뒀어도 선택지에 보이게
private struct RegionOptions<Tag: Hashable>: View {
    let current: String?
    let tag: (String) -> Tag  // Picker 선택 타입에 맞춤 — 덮어쓰기 Picker 는 String?

    private var codes: [String] {
        let known = AWSRegion.known.map(\.code)
        guard let current, !known.contains(current) else { return known }
        return [current] + known
    }

    var body: some View {
        ForEach(codes, id: \.self) { code in
            Text(AWSRegion.label(code)).tag(tag(code))
        }
    }
}
