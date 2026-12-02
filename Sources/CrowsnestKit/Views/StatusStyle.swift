import SwiftUI

extension Color {
    static let crowsnestAccent = Color.indigo  // 앱 아이콘과 맞춘 강조색
}

enum Appearance: Equatable {
    case unavailable  // 조회 자체가 실패함
    case notRun  // 실행된 적 없거나 끝난 지난 실행 결과
    case running
    case awaitingApproval
    case rejected
    case finished(PipelineStatus)

    var tint: Color {
        switch self {
        case .unavailable: .yellow
        case .notRun: Color(nsColor: .tertiaryLabelColor)
        case .running, .finished(.inProgress): .crowsnestAccent
        case .awaitingApproval: .orange
        case .finished(.succeeded): .green
        case .finished(.failed): .red
        case .rejected, .finished: .secondary
        }
    }

    var symbolName: String {
        switch self {
        case .unavailable: "exclamationmark.triangle.fill"
        case .notRun: "circle.dashed"
        case .running, .finished(.inProgress): "circle.dotted.circle"
        case .awaitingApproval: "hand.raised.circle.fill"
        case .rejected: "minus.circle.fill"
        case .finished(.succeeded): "checkmark.circle.fill"
        case .finished(.failed): "xmark.circle.fill"
        case .finished(.stopping), .finished(.stopped), .finished(.cancelled): "stop.circle.fill"
        case .finished(.superseded), .finished(.abandoned): "arrow.uturn.right.circle.fill"
        case .finished(.unknown): "questionmark.circle.fill"
        }
    }
}

extension PipelineCondition {
    var appearance: Appearance {
        switch self {
        case .unavailable: .unavailable
        case .neverRun: .notRun
        case .running: .running
        case .awaitingApproval: .awaitingApproval
        case .rejected: .rejected
        case .finished(let status): .finished(status)
        }
    }
}

extension StageSnapshot {
    var appearance: Appearance {
        guard isCurrent, let status else { return .notRun }
        if isAwaitingApproval { return .awaitingApproval }
        if status == .failed && actions.contains(where: \.isRejected) { return .rejected }
        return status == .inProgress ? .running : .finished(status)
    }
}

extension ActionSnapshot {
    var appearance: Appearance {
        if isAwaitingApproval { return .awaitingApproval }
        if isRejected { return .rejected }
        guard let status else { return .notRun }
        return status == .inProgress ? .running : .finished(status)
    }
}

/// appearance 가 nil 이면 아직 불러오는 중
struct StatusIcon: View {
    let appearance: Appearance?
    var size: CGFloat = 14

    var body: some View {
        Group {
            switch appearance {
            case nil:
                ProgressView().controlSize(.mini)
            case .running:
                SpinnerRing(tint: .crowsnestAccent)
            case let appearance?:
                Image(systemName: appearance.symbolName)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(appearance.tint)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Command Line Tools 엔 SwiftUI 매크로 플러그인이 없어서 @Entry 대신 키를 직접 둠
private struct PanelVisibilityKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// 메뉴바 패널은 닫혀도 뷰가 남아 있어서 끝없는 애니메이션을 여기 맞춰 멈춤
    var isPanelVisible: Bool {
        get { self[PanelVisibilityKey.self] }
        set { self[PanelVisibilityKey.self] = newValue }
    }

    /// 프로필별로 묶어 보면 소제목에 이미 있어서 행마다 붙은 프로필 표시는 뺌
    var showsProfileTag: Bool {
        get { self[ProfileTagVisibilityKey.self] }
        set { self[ProfileTagVisibilityKey.self] = newValue }
    }
}

private struct ProfileTagVisibilityKey: EnvironmentKey {
    static let defaultValue = true
}

/// 기본 ProgressView 는 회색이라 강조색으로 직접 그림
/// SwiftUI 반복 애니메이션은 행이 다시 그려질 때마다(갱신 · 호버 · 시각 표시) 끊기고, 시각으로 매 프레임 돌리면 body 를 초당 60번 다시 계산함
/// 그래서 회전은 Core Animation 에 맡김 — 렌더 서버가 돌려서 행을 다시 그려도 안 끊기고 앱은 프레임마다 할 일이 없음
private struct SpinnerRing: NSViewRepresentable {
    let tint: Color
    @Environment(\.isPanelVisible) private var isPanelVisible

    func makeNSView(context: Context) -> SpinnerRingView {
        SpinnerRingView()
    }

    func updateNSView(_ view: SpinnerRingView, context: Context) {
        view.tint = NSColor(tint)
        view.isSpinning = isPanelVisible
    }
}

private final class SpinnerRingView: NSView {
    private let ring = CAShapeLayer()

    var tint = NSColor.controlAccentColor {
        didSet { if tint != oldValue { updateColor() } }
    }

    var isSpinning = false {
        didSet { if isSpinning != oldValue { updateSpin() } }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        ring.fillColor = nil
        ring.lineWidth = 2
        ring.lineCap = .round
        layer?.addSublayer(ring)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("코드로만 만듦")
    }

    /// 눌러도 행이 펼쳐지게 클릭은 SwiftUI 쪽으로 넘김
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    /// 직접 더한 레이어는 배율을 안 물려받아서 레티나에서 흐리게 그려짐 — 창이 옮겨 갈 때도 맞춤
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        ring.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    /// SwiftUI 가 크기만 정해 주고 layout() 은 안 부를 수 있어서 크기가 바뀔 때 바로 다시 그림
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updatePath()
    }

    private func updatePath() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        // SwiftUI Circle().trim(from: 0.15, to: 1) 과 같은 호 — 이 좌표는 y 가 위로 커져서 3시 아래 15% 가 빈 칸
        let radius = min(bounds.width, bounds.height) / 2 - 1.5
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius, startAngle: 0, endAngle: 2 * .pi * 0.85, clockwise: false)
        ring.path = path
        CATransaction.commit()
    }

    /// 강조색은 다크 · 라이트에 따라 달라서 CGColor 로 바꿀 때 지금 모양을 기준으로
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }

    private func updateColor() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ring.strokeColor = tint.cgColor
        }
        CATransaction.commit()
    }

    /// 1초에 한 바퀴, 패널이 안 보이면 뺌
    private func updateSpin() {
        guard isSpinning else {
            ring.removeAnimation(forKey: "spin")
            return
        }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi  // y 가 위로 커지는 좌표라 음수가 시계 방향
        spin.duration = 1
        spin.repeatCount = .infinity
        spin.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: 1)  // 여러 스피너가 같은 각도로 돌게
        spin.isRemovedOnCompletion = false
        ring.add(spin, forKey: "spin")
    }
}

/// 상대 시각은 데이터가 안 바뀌어도 흘러가야 해서 따로 다시 그림
struct RelativeTimeText: View {
    let date: Date
    var prefix = ""
    var suffix = ""

    private static let koreanFormatter = makeFormatter(Locale(identifier: "ko_KR"))
    private static let englishFormatter = makeFormatter(Locale(identifier: "en_US"))

    private static func makeFormatter(_ locale: Locale) -> RelativeDateTimeFormatter {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .short
        return formatter
    }

    @Environment(\.isPanelVisible) private var isPanelVisible

    var body: some View {
        TimelineView(.animation(minimumInterval: 30, paused: !isPanelVisible)) { context in
            Text(prefix + Self.describe(date, relativeTo: context.date) + suffix)
        }
    }

    private static func describe(_ date: Date, relativeTo now: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return L("방금", "just now") }
        return (Localization.isKorean ? koreanFormatter : englishFormatter).localizedString(for: date, relativeTo: now)
    }
}

struct NoticeView: View {
    let message: String

    var body: some View {
        Label {
            Text(message).textSelection(.enabled)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noticeChrome()
    }
}

extension View {
    func noticeChrome() -> some View {
        font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// 인증이 만료된 프로필 — 누르면 aws sso login 이 브라우저를 엶
struct SignInNotice: View {
    let store: PipelineStore
    let profile: String

    private var isSigningIn: Bool { store.signingInProfile == profile }

    var body: some View {
        HStack(spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isSigningIn
                        ? L("\(profile) · 브라우저에서 로그인 마저 하기", "\(profile) · Finish signing in in your browser")
                        : L("\(profile) · 인증 만료", "\(profile) · Session expired"))
                    if let error = store.signInErrors[profile], !isSigningIn {
                        Text(error).foregroundStyle(.red).lineLimit(2).textSelection(.enabled)
                    }
                }
            } icon: {
                Image(systemName: "person.badge.key.fill").foregroundStyle(.yellow)
            }
            Spacer(minLength: 0)
            if isSigningIn {
                ProgressView().controlSize(.small)
                Button(L("취소", "Cancel"), action: store.cancelSignIn)
                    .controlSize(.small)
            } else {
                Button(L("로그인", "Sign In")) { store.signIn(profile) }
                    .controlSize(.small)
                    // 한 번에 하나만 — 같은 SSO 세션이면 하나로 다 풀림
                    .disabled(store.signingInProfile != nil)
            }
        }
        .noticeChrome()
    }
}

/// GitHub 에 새 버전이 올라왔을 때 — 받기는 릴리스 페이지에서 직접
struct UpdateNotice: View {
    let store: PipelineStore
    let update: AppUpdate

    var body: some View {
        HStack(spacing: 8) {
            Label {
                Text(L("새 버전 \(update.version) 나옴", "Crowsnest \(update.version) is available"))
            } icon: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.crowsnestAccent)
            }
            Spacer(minLength: 0)
            Button(L("받기", "Download")) { NSWorkspace.shared.open(update.releaseURL) }
                .controlSize(.small)
            Button(action: store.dismissUpdate) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help(L("이 버전은 다시 알리지 않음", "Don't remind me about this version"))
        }
        .noticeChrome()
    }
}

struct ToolbarIconButton: View {
    let systemName: String
    let help: String
    var isBusy = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ToolbarIcon(systemName: systemName, isBusy: isBusy)
                .hoverBackground(isHovered)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .disabled(isBusy)
        .help(help)
        .onHover { isHovered = $0 }
    }
}

/// 언어를 바꾸면 안쪽 화면을 통째로 다시 만듦 — L() 문구는 관찰 대상이 아니라 그냥 두면 안 바뀜
struct LanguageScope<Content: View>: View {
    let store: PipelineStore
    @ViewBuilder let content: Content

    var body: some View {
        content.id(store.configuration.language)
    }
}

/// 헤더 아이콘 버튼과 패널 메뉴 라벨이 같이 씀
struct ToolbarIcon: View {
    let systemName: String
    var isBusy = false

    var body: some View {
        Group {
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: systemName)
                    .font(.system(size: 13, weight: .medium))
            }
        }
        .frame(width: 26, height: 26)
    }
}

extension View {
    /// 기본값은 헤더 아이콘용
    func hoverBackground(_ isHovered: Bool, opacity: Double = 1, cornerRadius: CGFloat = 6) -> some View {
        background(.quaternary.opacity(isHovered ? opacity : 0), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    func rowHoverBackground(_ isHovered: Bool) -> some View {
        hoverBackground(isHovered, opacity: 0.6, cornerRadius: 8)
    }
}
