import AppKit
import Darwin
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared helpers (also used by StatusMenu and SetupView)

@MainActor
private var appIconCache: [String: (exists: Bool, full: NSImage, menu: NSImage)] = [:]

@MainActor
func appIcon(_ path: String) -> NSImage {
    let exists = FileManager.default.fileExists(atPath: path)
    if let hit = appIconCache[path], hit.exists == exists {
        return hit.full
    }
    if appIconCache.count >= 64 { appIconCache.removeAll() }
    let full = NSWorkspace.shared.icon(forFile: path)
    let menu = (full.copy() as? NSImage) ?? full
    menu.size = NSSize(width: 16, height: 16)
    appIconCache[path] = (exists, full, menu)
    return full
}

@MainActor
func menuAppIcon(_ path: String) -> NSImage {
    _ = appIcon(path)
    return appIconCache[path]!.menu
}

func shortPath(_ path: String) -> String {
    ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
}

func stateText(_ app: KalmApp) -> String {
    if app.missing { return L10n.stateMissing }
    switch app.state {
    case .protected: return L10n.stateProtected
    case .needsRelaunch: return L10n.stateNeedsRelaunch
    case .waiting: return L10n.stateWaiting
    case .off: return L10n.stateOff
    case .unknown: return L10n.stateUnknown
    }
}

enum SystemInfo {
    static let macOSVersion: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion == 0
            ? "\(v.majorVersion).\(v.minorVersion)"
            : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }()

    static let chipName: String = {
        var size: Int = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 0 else {
            return "Mac"
        }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0) == 0 else {
            return "Mac"
        }
        let s = String(decoding: buf.prefix { $0 != 0 }, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "Mac" : s
    }()
}

@MainActor
final class WindowVisibility: ObservableObject {
    @Published var isVisible = true
}

// MARK: - Scrollable settings window root

struct SettingsView: View {
    @ObservedObject var model: KalmModel
    @ObservedObject var visibility: WindowVisibility
    var onOpenSetup: () -> Void = {}

    var body: some View {
        SettingsContent(model: model, onOpenSetup: onOpenSetup, scrolls: true,
                        windowPaused: !visibility.isVisible)
            .ignoresSafeArea(.container, edges: .top) // the status header runs under the title bar
    }
}

/// Lets the header move the window like a title bar.
private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ view: NSView, context: Context) {}
}

/// Always-visible scroll bars take 15 pt from the fixed-width content and push it off centre.
private struct OverlayScroller: NSViewRepresentable {
    final class Probe: NSView {
        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            NotificationCenter.default.addObserver(
                self, selector: #selector(apply),
                name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        }
        required init?(coder: NSCoder) { fatalError() }
        deinit { NotificationCenter.default.removeObserver(self) }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { apply() }
        }
        @objc func apply() {
            // Always deferred: AppKit resets the style from the same notification.
            DispatchQueue.main.async { [weak self] in
                if let sv = self?.enclosingScrollView, sv.scrollerStyle != .overlay {
                    sv.scrollerStyle = .overlay
                }
            }
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.apply() }
}

// MARK: - Dashboard content (measured without scrolling, also used by KALM_RENDER_DIR)

private let heroFilledGlyph = kalmGlyphImage(size: 48, filled: true, srgb: Theme.inkRGB)
private let heroOutlineLightGlyph = kalmGlyphImage(size: 48, filled: false, srgb: Theme.inkRGB)
private let heroOutlineDarkGlyph = kalmGlyphImage(
    size: 48, filled: false, srgb: (0xF4 / 255.0, 0xF4 / 255.0, 0xF5 / 255.0)
)

private struct MethodAnimInput: Equatable {
    var ready: Bool
    var masterOn: Bool
    var country: Method
    var adfit: Method
}

struct SettingsContent: View {
    static let contentWidth: CGFloat = 760

    @ObservedObject var model: KalmModel
    var onOpenSetup: () -> Void = {}
    var scrolls: Bool = false
    var windowPaused: Bool = false
    var isRenderHook: Bool = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var relaunchTarget: KalmApp?
    @State private var showUninstall = false
    @State private var showTrashOffer = false
    @State private var showLogs = false
    @State private var didCopyInfo = false
    @State private var copyResetTask: Task<Void, Never>?

    @State private var countryTracker = CardAnimTracker()
    @State private var adfitTracker = CardAnimTracker()

    private var s: KalmStatus? { model.status }
    /// Switches stay lit while their command runs: the model ignores repeated clicks by itself.
    private var enabledControls: Bool { model.usable }
    /// The scenes must not show blocking while nothing can be blocked.
    private var masterOn: Bool { s.map { $0.enabled && $0.engineRunning && !$0.needsSetup } ?? false }
    private var broken: Bool { s.map { !$0.engineRunning || $0.needsSetup } ?? false }
    private var theme: Theme { Theme(scheme) }

    private var animInput: MethodAnimInput {
        MethodAnimInput(
            ready: s != nil,
            masterOn: masterOn,
            country: s?.country ?? .off,
            adfit: s?.adfit ?? .off
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            statusHeader
            if scrolls {
                ScrollView(.vertical) { sections.background(OverlayScroller()) }
            } else {
                sections
            }
        }
        .frame(width: Self.contentWidth)
        .background(theme.bg)
        .foregroundColor(theme.text)
        .onAppear { syncTrackers(animInput) }
        .onChange(of: animInput) { next in syncTrackers(next) }
        .alert(relaunchTarget.map { L10n.relaunchConfirmTitle($0.name) } ?? "",
               isPresented: Binding(get: { relaunchTarget != nil }, set: { if !$0 { relaunchTarget = nil } }),
               presenting: relaunchTarget) { app in
            Button(L10n.relaunch) { Task { await model.relaunch(app) } }
            Button(L10n.cancel, role: .cancel) {}
        } message: { _ in Text(L10n.relaunchConfirmBody) }
        .alert(L10n.uninstallConfirmTitle, isPresented: $showUninstall) {
            Button(L10n.uninstall, role: .destructive) {
                Task { if await model.uninstall() { showTrashOffer = true } }
            }
            Button(L10n.cancel, role: .cancel) {}
        } message: { Text(L10n.uninstallConfirmBody) }
        .alert(L10n.uninstallDoneTitle, isPresented: $showTrashOffer) {
            Button(L10n.moveToTrash) { trashAppAndQuit() }
            Button(L10n.notNow, role: .cancel) {}
        } message: { Text(L10n.uninstallDoneBody) }
        .sheet(isPresented: $showLogs) { LogsView(model: model) }
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let text = bannerText {
                problemBanner(text)
            }
            methodsSection
            appsSection
            if let s, !s.needsSetup, !(s.networksMissing.isEmpty && s.networksConflicts.isEmpty) {
                networkSection(s)
            }
            bottomColumns
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(width: Self.contentWidth, alignment: .topLeading)
    }

    private func syncTrackers(_ input: MethodAnimInput) {
        let now = Date()
        let still = reduceMotion || isRenderHook
        countryTracker.update(ready: input.ready, masterOn: input.masterOn,
                              ownRole: input.country, otherRole: input.adfit, now: now, still: still)
        adfitTracker.update(ready: input.ready, masterOn: input.masterOn,
                            ownRole: input.adfit, otherRole: input.country, now: now, still: still)
    }

    private var bannerText: String? {
        if let m = model.message { return m }
        switch model.connection {
        case .cliMissing: return L10n.cliMissing
        case .failed(let t): return t
        default: return nil
        }
    }

    // MARK: 1. Problem banner

    private func problemBanner(_ text: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            WarningTriangleShape()
                .fill(theme.ad)
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if model.message != nil {
                Button(L10n.dismiss) { model.message = nil }
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.ad.opacity(0.45), lineWidth: 1))
    }

    // MARK: 2. Status header (fills the window's top edge, behind the window buttons)

    private var statusHeader: some View {
        let working = model.isWorking
        let bg = working ? Theme.yellow : theme.heroOffBg
        let fg = working ? Theme.ink : theme.heroOffText
        let glyph = working
            ? heroFilledGlyph
            : (theme.isDark ? heroOutlineDarkGlyph : heroOutlineLightGlyph)

        return HStack(spacing: 14) {
            Image(nsImage: glyph)
                .resizable()
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            Text("Kalm")
                .font(.system(size: 32, weight: .heavy))
                .tracking(-1)
                .foregroundColor(fg)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Text(model.headline)
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.3)
                .foregroundColor(fg)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if s?.needsSetup == true {
                Button(s?.setup == .partial ? L10n.repairItem : L10n.setupItem) { onOpenSetup() }
                    .buttonStyle(PrimaryButtonStyle(size: .medium))
            } else {
                KalmSwitch(
                    label: L10n.masterToggle,
                    isOn: s?.enabled ?? false,
                    enabled: enabledControls,
                    isHero: true
                ) { v in
                    Task { await model.setEnabled(v) }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 44)
        .padding(.bottom, 18)
        .background(WindowDragArea())
        .background(bg.animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: working))
        .accessibilityElement(children: .contain)
    }

    // MARK: 3. Blocking methods

    private var methodsSection: some View {
        let country = s?.country ?? .unknown
        let adfit = s?.adfit ?? .unknown

        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader(L10n.methodsTitle)
                .padding(.bottom, 8)

            HStack(alignment: .top, spacing: 12) {
                MethodCardView(
                    kind: .country,
                    role: country,
                    otherRole: adfit,
                    masterOn: masterOn,
                    broken: broken,
                    tracker: countryTracker,
                    paused: windowPaused,
                    forceStill: isRenderHook,
                    controlsEnabled: enabledControls
                ) { next in
                    Task { await model.setMethod(.country, next) }
                }
                .equatable()

                MethodCardView(
                    kind: .adfit,
                    role: adfit,
                    otherRole: country,
                    masterOn: masterOn,
                    broken: broken,
                    tracker: adfitTracker,
                    paused: windowPaused,
                    forceStill: isRenderHook,
                    controlsEnabled: enabledControls
                ) { next in
                    Task { await model.setMethod(.adfit, next) }
                }
                .equatable()
            }
            .opacity(masterOn || s == nil ? 1 : 0.7)

            if country != .unknown && adfit != .unknown {
                flowSummaryLine(country: country, adfit: adfit)
                    .padding(.top, 8)
                    .padding(.horizontal, 2)
            }
        }
    }

    private func flowSummaryLine(country: Method, adfit: Method) -> some View {
        let bothOff = (country == .off && adfit == .off)
        let isRecommended = (country == .main && adfit == .backup)
        let text: String = {
            if bothOff { return L10n.bothOffWarning }
            if country == .off || adfit == .off {
                return L10n.flowOnly(country == .off ? L10n.methodAdfit : L10n.methodCountry)
            }
            if country == .main && adfit == .main { return L10n.flowBothMain }
            if country == .backup && adfit == .backup { return L10n.flowBothBackup }
            let primary = (country == .main) ? L10n.methodCountry : L10n.methodAdfit
            let fallback = (country == .main) ? L10n.methodAdfit : L10n.methodCountry
            return L10n.flowMainBackup(primary, fallback)
        }()

        return HStack(spacing: 8) {
            if isRecommended {
                Text(L10n.recommended)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.isDark ? Theme.ink : Theme.yellow)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(theme.isDark ? Theme.yellow : Theme.ink)
                    )
            }
            Text(text)
                .font(.system(size: 13, weight: bothOff ? .semibold : .regular))
                .foregroundColor(bothOff ? theme.ad : theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if !isRecommended {
                Button(L10n.useRecommended) { Task { await model.useRecommendedMethods() } }
                    .buttonStyle(QuietButtonStyle())
                    .padding(.trailing, -QuietButtonStyle.inset) // text lines up with the cards
                    .disabled(!enabledControls)
                    .help(L10n.useRecommendedHelp)
            }
        }
        .frame(minHeight: 28) // same height with and without the button
    }

    // MARK: 4. KakaoTalk apps

    private var appsSection: some View {
        let apps = s?.apps ?? []
        let counts = Dictionary(apps.map { ($0.name, 1) }, uniquingKeysWith: +)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                sectionHeader(L10n.appsTitle)
                Spacer()
                if model.isBusy("add") {
                    ProgressView().controlSize(.small)
                }
                PlusButton(
                    label: L10n.addApp,
                    enabled: enabledControls && !model.isBusy("add"),
                    action: addApp
                )
                .padding(.trailing, 5) // icon edge lines up with the switches
            }
            .padding(.bottom, 7)

            VStack(alignment: .leading, spacing: 0) {
                if apps.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.noAppsTitle)
                            .font(.system(size: 13))
                            .foregroundColor(theme.text)
                        Text(L10n.noAppsHint)
                            .font(.system(size: 12))
                            .foregroundColor(theme.sub)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                } else {
                    ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                        if index > 0 {
                            Rectangle()
                                .fill(theme.line)
                                .frame(height: 1)
                        }
                        appRow(app, collides: (counts[app.name] ?? 0) > 1)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))
        }
    }

    private func appRow(_ app: KalmApp, collides: Bool) -> some View {
        let key = "app:" + app.path
        let busy = model.isBusy(key)

        return HStack(spacing: 11) {
            Image(nsImage: appIcon(app.path))
                .resizable()
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.system(size: 13))
                    .foregroundColor(theme.text)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    AppStateBadge(app: app, theme: theme)
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                    Text(appSubtitle(app))
                        .font(.system(size: 12))
                        .foregroundColor(theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if collides {
                    Text(shortPath(app.path))
                        .font(.system(size: 12))
                        .foregroundColor(theme.sub)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 8)

            if app.state == .needsRelaunch && !app.missing && s?.needsSetup != true {
                Button(L10n.relaunch) { relaunchTarget = app }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(!enabledControls || model.isBusy("relaunch:" + app.path))
                    .accessibilityLabel(L10n.relaunchLabel(app.name))
            }
            if app.manual {
                Button(L10n.removeApp) { Task { await model.removeApp(app) } }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(!enabledControls || busy)
                    .accessibilityLabel(L10n.removeLabel(app.name))
            }
            KalmSwitch(
                label: app.name,
                isOn: app.enabled,
                enabled: enabledControls && !app.missing
            ) { v in
                Task { await model.setApp(app, enabled: v) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .opacity(app.missing ? 0.55 : 1)
        .contextMenu {
            if app.manual {
                Button(L10n.removeApp) { Task { await model.removeApp(app) } }
            }
        }
    }

    private func appSubtitle(_ app: KalmApp) -> String {
        var parts = [stateText(app)]
        if !app.version.isEmpty { parts.append(app.version) }
        if !app.missing && app.state == .protected && app.adsBlocked > 0 {
            parts.append(L10n.adsBlocked(app.adsBlocked))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: 5. Network problems (only when missing or conflicting)

    private func networkSection(_ s: KalmStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L10n.networkTitle)
            VStack(alignment: .leading, spacing: 4) {
                if !s.networksMissing.isEmpty {
                    Text(L10n.networksMissing(s.networksMissing.joined(separator: ", ")))
                        .font(.system(size: 13))
                        .foregroundColor(theme.text)
                }
                if !s.networksConflicts.isEmpty {
                    Text(L10n.networksConflicts(s.networksConflicts.joined(separator: ", ")))
                        .font(.system(size: 12))
                        .foregroundColor(theme.sub)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))
        }
    }

    // MARK: 6. Manage & Info equal-height columns

    private var bottomColumns: some View {
        HStack(alignment: .top, spacing: 12) {
            manageColumn
            infoColumn
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var manageColumn: some View {
        let needsRepair = s.map { $0.setup == .partial || !$0.engineRunning } ?? false
        let restarting = model.isBusy("restart")
        let repairing = model.isBusy("setup")

        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L10n.manageTitle)
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    manageToggleRow(
                        title: L10n.launchAtLogin,
                        isOn: s?.launchAtLogin ?? false,
                        enabled: enabledControls
                    ) { v in
                        Task { await model.setLaunchAtLogin(v) }
                    }

                    manageToggleRow(
                        title: L10n.autoInclude,
                        isOn: s?.autoInclude ?? false,
                        enabled: enabledControls
                    ) { v in
                        Task { await model.setAutoInclude(v) }
                    }
                }

                Spacer(minLength: 14)

                HStack(spacing: 8) {
                    if needsRepair {
                        Button {
                            Task { await model.runSetup() }
                        } label: {
                            VStack(spacing: 7) {
                                SpinningRestartIcon(spinning: repairing && !reduceMotion && !windowPaused)
                                    .frame(width: 20, height: 20)
                                Text(L10n.repair).lineLimit(1)
                            }
                        }
                        .buttonStyle(TileButtonStyle())
                        .disabled(!enabledControls || repairing)
                    } else {
                        Button {
                            Task { await model.restartEngine() }
                        } label: {
                            VStack(spacing: 7) {
                                SpinningRestartIcon(spinning: restarting && !reduceMotion && !windowPaused)
                                    .frame(width: 20, height: 20)
                                Text(L10n.restartEngine).lineLimit(1)
                            }
                        }
                        .buttonStyle(TileButtonStyle())
                        .disabled(!enabledControls || restarting)
                        .help(L10n.restartEngineHelp)
                        .accessibilityLabel(L10n.restartEngineHelp)
                    }

                    Button {
                        showLogs = true
                    } label: {
                        VStack(spacing: 7) {
                            LogsTileIcon()
                                .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                                .frame(width: 20, height: 20)
                            Text(L10n.viewLogs).lineLimit(1)
                        }
                    }
                    .buttonStyle(TileButtonStyle())
                    .disabled(model.connection == .cliMissing)

                    Button {
                        showUninstall = true
                    } label: {
                        VStack(spacing: 7) {
                            TrashTileIcon()
                                .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                                .frame(width: 20, height: 20)
                            Text(L10n.uninstall).lineLimit(1)
                        }
                    }
                    .buttonStyle(TileButtonStyle(destructive: true))
                    .disabled(!enabledControls || model.isBusy("uninstall"))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func manageToggleRow(
        title: String,
        isOn: Bool,
        enabled: Bool,
        set: @escaping (Bool) -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            KalmSwitch(label: title, isOn: isOn, enabled: enabled, set: set)
        }
    }

    private var kalmVersionText: String {
        if let v = s?.version, !v.isEmpty { return v }
        return (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—"
    }

    private var engineStateText: String {
        if model.isBusy("restart") { return L10n.engineRestarting }
        guard let s else { return "—" }
        return s.engineRunning ? L10n.engineRunning : L10n.engineStopped
    }

    private var networksAppliedText: String {
        guard let s else { return "—" }
        let applied = max(0, s.networksTotal - s.networksMissing.count - s.networksConflicts.count)
        return L10n.networksApplied(applied)
    }

    private var infoColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L10n.infoTitle)
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 7) {
                    infoRow("Kalm", kalmVersionText)
                    infoRow(L10n.infoEngine, engineStateText)
                    infoRow(L10n.infoNetworks, networksAppliedText)
                    infoRow("macOS", SystemInfo.macOSVersion)
                    infoRow("Mac", isRenderHook ? "Apple M1" : SystemInfo.chipName) // screenshots show sample data
                }

                Spacer(minLength: 13)

                HStack(spacing: 8) {
                    Button(didCopyInfo ? L10n.copied : L10n.copyInfo) {
                        copyDiagnosticInfo()
                    }
                    .buttonStyle(QuietButtonStyle())

                    Button("GitHub") {
                        openURL("https://github.com/onemorething3d/kalm")
                    }
                    .buttonStyle(QuietButtonStyle())

                    Button(L10n.reportIssue) {
                        openURL("https://github.com/onemorething3d/kalm/issues/new/choose")
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                .padding(.leading, -QuietButtonStyle.inset)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(key)
                .font(.system(size: 13))
                .foregroundColor(theme.sub)
            Spacer(minLength: 0)
            Text(value)
                .font(.system(size: 13).monospacedDigit())
                .foregroundColor(theme.text)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .accessibilityElement(children: .combine)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(theme.text)
            .padding(.leading, 2)
    }

    // MARK: Actions

    private func copyDiagnosticInfo() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diagnosticInfoText(), forType: .string)
        didCopyInfo = true
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if !Task.isCancelled { didCopyInfo = false }
        }
    }

    private func diagnosticInfoText() -> String {
        let eng: String
        let net: String
        if let s {
            eng = s.engineRunning ? "running" : "stopped"
            let applied = max(0, s.networksTotal - s.networksMissing.count - s.networksConflicts.count)
            net = "\(applied)/\(s.networksTotal) applied"
        } else {
            eng = "unavailable"
            net = "unavailable"
        }
        var lines = [
            "Kalm: \(kalmVersionText)",
            "Engine: \(eng) (enabled: \(s?.enabled == true ? "on" : "off"))",
            "Networks: \(net)",
            "macOS: \(SystemInfo.macOSVersion)",
            "Mac: \(SystemInfo.chipName)",
            "Methods: country=\(s?.country.rawValue ?? "unknown"), adfit=\(s?.adfit.rawValue ?? "unknown")",
        ]
        if let apps = s?.apps, !apps.isEmpty {
            let items = apps.map { app -> String in
                let v = app.version.isEmpty ? "?" : app.version
                let st = app.missing ? "missing" : app.state.rawValue
                return "\(v) (\(st))"
            }
            lines.append("KakaoTalk: " + items.joined(separator: ", "))
        } else {
            lines.append("KakaoTalk: none")
        }
        return lines.joined(separator: "\n")
    }

    private func openURL(_ raw: String) {
        if let url = URL(string: raw) {
            NSWorkspace.shared.open(url)
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.addAppPrompt
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.addApp(path: url.path) }
    }

    private func trashAppAndQuit() {
        let url = Bundle.main.bundleURL
        guard url.pathExtension == "app" else { NSApp.terminate(nil); return }
        NSWorkspace.shared.recycle([url]) { _, error in
            DispatchQueue.main.async {
                if error != nil { model.message = L10n.trashFailed } else { NSApp.terminate(nil) }
            }
        }
    }
}

// MARK: - Custom vector icons

private struct AppStateBadge: View {
    let app: KalmApp
    let theme: Theme

    var body: some View {
        if app.missing {
            WarningTriangleShape().fill(theme.ad)
        } else {
            switch app.state {
            case .protected:
                ZStack {
                    Circle().fill(Theme.okGreen)
                    CheckmarkShape()
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            case .needsRelaunch:
                WarningTriangleShape().fill(Theme.warnAmber)
            case .waiting:
                ZStack {
                    Circle().strokeBorder(theme.sub, lineWidth: 1.5).padding(0.5)
                    Circle().fill(theme.sub).frame(width: 3.5, height: 3.5)
                }
            case .off, .unknown:
                Circle().strokeBorder(theme.sub, lineWidth: 1.5).padding(0.5)
            }
        }
    }
}

private struct WarningTriangleShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.width * 0.5, y: r.height * (1.0 / 12.0)))
        p.addLine(to: CGPoint(x: r.width * (11.5 / 12.0), y: r.height * (11.0 / 12.0)))
        p.addLine(to: CGPoint(x: r.width * (0.5 / 12.0), y: r.height * (11.0 / 12.0)))
        p.closeSubpath()
        return p
    }
}

private struct CheckmarkShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.width * (3.3 / 12.0), y: r.height * (6.2 / 12.0)))
        p.addLine(to: CGPoint(x: r.width * (5.2 / 12.0), y: r.height * (8.1 / 12.0)))
        p.addLine(to: CGPoint(x: r.width * (8.8 / 12.0), y: r.height * (4.1 / 12.0)))
        return p
    }
}

private struct SpinningRestartIcon: View {
    let spinning: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !spinning)) { ctx in
            let angle = spinning
                ? ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360.0
                : 0.0
            RestartTileIcon()
                .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                .rotationEffect(.degrees(angle))
        }
    }
}

private struct RestartTileIcon: Shape {
    func path(in r: CGRect) -> Path {
        let sx = r.width / 20.0
        let sy = r.height / 20.0
        var p = Path()
        p.addArc(center: CGPoint(x: 10 * sx, y: 10 * sy),
                 radius: 6.5 * min(sx, sy),
                 startAngle: .degrees(0),
                 endAngle: .degrees(314),
                 clockwise: false)
        p.move(to: CGPoint(x: 15 * sx, y: 2 * sy))
        p.addLine(to: CGPoint(x: 15 * sx, y: 5.6 * sy))
        p.addLine(to: CGPoint(x: 11.4 * sx, y: 5.6 * sy))
        return p
    }
}

private struct LogsTileIcon: Shape {
    func path(in r: CGRect) -> Path {
        let sx = r.width / 20.0
        let sy = r.height / 20.0
        var p = Path()
        p.move(to: CGPoint(x: 4 * sx, y: 5 * sy))
        p.addLine(to: CGPoint(x: 16 * sx, y: 5 * sy))
        p.move(to: CGPoint(x: 4 * sx, y: 10 * sy))
        p.addLine(to: CGPoint(x: 16 * sx, y: 10 * sy))
        p.move(to: CGPoint(x: 4 * sx, y: 15 * sy))
        p.addLine(to: CGPoint(x: 11 * sx, y: 15 * sy))
        return p
    }
}

private struct TrashTileIcon: Shape {
    func path(in r: CGRect) -> Path {
        let sx = r.width / 20.0
        let sy = r.height / 20.0
        var p = Path()
        p.move(to: CGPoint(x: 3.5 * sx, y: 5.5 * sy))
        p.addLine(to: CGPoint(x: 16.5 * sx, y: 5.5 * sy))
        p.move(to: CGPoint(x: 8 * sx, y: 5 * sy))
        p.addLine(to: CGPoint(x: 8 * sx, y: 3 * sy))
        p.addLine(to: CGPoint(x: 12 * sx, y: 3 * sy))
        p.addLine(to: CGPoint(x: 12 * sx, y: 5 * sy))
        p.move(to: CGPoint(x: 5.5 * sx, y: 5.5 * sy))
        p.addLine(to: CGPoint(x: 6.3 * sx, y: 17 * sy))
        p.addLine(to: CGPoint(x: 13.7 * sx, y: 17 * sy))
        p.addLine(to: CGPoint(x: 14.5 * sx, y: 5.5 * sy))
        return p
    }
}

// MARK: - Logs sheet

struct LogsView: View {
    @ObservedObject var model: KalmModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var text = ""
    @State private var loading = true

    var body: some View {
        let theme = Theme(scheme)
        VStack(spacing: 0) {
            HStack {
                Text(L10n.logsTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(theme.text)
                if loading { ProgressView().controlSize(.small) }
                Spacer()
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 8)

            ScrollView {
                Text(text.isEmpty && !loading ? L10n.logsEmpty : text)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.line, lineWidth: 1))
            .padding(.horizontal, 16)

            HStack(spacing: 8) {
                Button(L10n.copy) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .buttonStyle(QuietButtonStyle())
                .disabled(text.isEmpty)

                Button(L10n.refresh) { Task { await load() } }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(loading)

                Spacer()

                Button(L10n.close) { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: 380)
        .background(theme.bg)
        .task { await load() }
    }

    private func load() async {
        loading = true
        text = await model.fetchLogs()
        loading = false
    }
}
