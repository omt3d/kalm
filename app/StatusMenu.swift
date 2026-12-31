import AppKit
import Combine

@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let model: KalmModel
    private let item: NSStatusItem
    private let menu = NSMenu()
    private var bag = Set<AnyCancellable>()
    private var syncScheduled = false
    private var lastButton: ButtonSnapshot?
    private var lastMenu: MenuSnapshot?

    var openSettings: () -> Void = {}
    var openSetup: () -> Void = {}

    private struct ButtonSnapshot: Equatable {
        var isWorking: Bool
        var headline: String
    }

    private struct AppItemSnapshot: Equatable {
        var path: String
        var name: String
        var enabled: Bool
        var missing: Bool
        var stateLabel: String
        var needsRelaunch: Bool
        var appBusy: Bool
        var relaunchBusy: Bool
    }

    private struct MenuSnapshot: Equatable {
        var usable: Bool
        var headline: String
        var isWorking: Bool
        var setup: SetupState?
        var needsSetup: Bool
        var engineRunning: Bool
        var enabled: Bool
        var bothMethodsOff: Bool
        var enabledBusy: Bool
        var apps: [AppItemSnapshot]
    }

    init(model: KalmModel) {
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        sync()
        model.objectWillChange
            .sink { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.scheduleSync() }
                } else {
                    DispatchQueue.main.async { self?.scheduleSync() }
                }
            }
            .store(in: &bag)
    }

    private static let onImage = menuBarImage(filled: true)
    private static let offImage = menuBarImage(filled: false)
    private static let boldMenuFont = NSFont.menuFont(ofSize: 0).withBold()

    private static func menuBarImage(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            drawKalmGlyph(in: ctx, rect: CGRect(x: 2, y: 2, width: 14, height: 14), lineWidth: 1.6,
                          color: CGColor(gray: 0, alpha: 1), filled: filled)
            return true
        }
        image.isTemplate = true
        return image
    }

    func menuWillOpen(_ menu: NSMenu) {
        model.menuOpen = true
        Task { await model.refresh() }
    }

    func menuDidClose(_ menu: NSMenu) { model.menuOpen = false }

    private func scheduleSync() {
        guard !syncScheduled else { return }
        syncScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.syncScheduled = false
            self.sync()
        }
    }

    private func sync() {
        let headline = model.headline
        let working = model.isWorking
        let btn = ButtonSnapshot(isWorking: working, headline: headline)
        if btn != lastButton {
            lastButton = btn
            if let button = item.button {
                let image = working ? Self.onImage : Self.offImage
                if button.image !== image { button.image = image }
                button.appearsDisabled = !working
                let tip = L10n.menuTooltip(headline)
                button.toolTip = tip
                button.setAccessibilityLabel(tip)
            }
        }

        let status = model.status
        let snap = MenuSnapshot(
            usable: model.usable,
            headline: headline,
            isWorking: working,
            setup: status?.setup,
            needsSetup: status?.needsSetup ?? false,
            engineRunning: status?.engineRunning ?? false,
            enabled: status?.enabled ?? false,
            bothMethodsOff: status?.bothMethodsOff ?? false,
            enabledBusy: model.isBusy("enabled"),
            apps: (status?.apps ?? []).map { app in
                AppItemSnapshot(
                    path: app.path,
                    name: app.name,
                    enabled: app.enabled,
                    missing: app.missing,
                    stateLabel: menuStateText(app),
                    needsRelaunch: app.state == .needsRelaunch,
                    appBusy: model.isBusy("app:" + app.path),
                    relaunchBusy: model.isBusy("relaunch:" + app.path)
                )
            }
        )
        guard snap != lastMenu else { return }
        lastMenu = snap
        rebuild(headline: headline, working: working, status: status)
    }

    private func rebuild(headline: String, working: Bool, status: KalmStatus?) {
        menu.removeAllItems()
        let ready = model.usable && status?.needsSetup == false

        // The switch comes first. A status line replaces or joins it only when something is wrong.
        if !ready || status?.engineRunning == false || status?.bothMethodsOff == true {
            let head = NSMenuItem(title: headline, action: nil, keyEquivalent: "")
            head.isEnabled = false
            menu.addItem(head)
        }
        if let status, model.usable, status.needsSetup {
            add(status.setup == .partial ? L10n.repairItem : L10n.setupItem, #selector(setupTapped))
        }
        if ready, let status {
            let toggle = add(L10n.menuToggle(on: status.enabled), #selector(toggleTapped))
            toggle.attributedTitle = NSAttributedString(
                string: toggle.title, attributes: [.font: Self.boldMenuFont])
            toggle.state = status.enabled ? .on : .off
            toggle.isEnabled = !model.isBusy("enabled")
            if !status.apps.isEmpty { menu.addItem(.separator()) }
            for app in status.apps { addApp(app, blocking: status.enabled) }
        }

        menu.addItem(.separator())
        add(L10n.settingsItem, #selector(settingsTapped), key: ",")
        menu.addItem(.separator())
        add(working ? L10n.quitKeepsBlocking : L10n.quit, #selector(quitTapped), key: "q")
    }

    private func addApp(_ app: KalmApp, blocking: Bool) {
        let it = add(blocking ? "\(app.name) — \(menuStateText(app))" : app.name, #selector(appTapped(_:)))
        it.representedObject = app.path
        it.state = app.enabled ? .on : .off
        it.image = menuAppIcon(app.path)
        it.isEnabled = blocking && !app.missing && !model.isBusy("app:" + app.path)
        if blocking && app.state == .needsRelaunch && !app.missing {
            let again = add(L10n.relaunchItem(app.name), #selector(relaunchTapped(_:)))
            again.representedObject = app.path
            again.indentationLevel = 1
            again.isEnabled = !model.isBusy("relaunch:" + app.path)
        }
    }

    /// The menu leaves out the ad counter, which the settings window shows.
    private func menuStateText(_ app: KalmApp) -> String {
        app.state == .protected && !app.missing ? L10n.stateProtected : stateText(app)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        menu.addItem(it)
        return it
    }

    @objc private func toggleTapped() {
        let on = !(model.status?.enabled ?? false)
        Task { await model.setEnabled(on) }
    }
    /// Turns blocking on or off for the clicked KakaoTalk only.
    @objc private func appTapped(_ sender: NSMenuItem) {
        guard let app = app(for: sender) else { return }
        Task { await model.setApp(app, enabled: !app.enabled) }
    }
    @objc private func relaunchTapped(_ sender: NSMenuItem) {
        guard let app = app(for: sender) else { return }
        let alert = NSAlert()
        alert.messageText = L10n.relaunchConfirmTitle(app.name)
        alert.informativeText = L10n.relaunchConfirmBody
        alert.addButton(withTitle: L10n.relaunch)
        alert.addButton(withTitle: L10n.cancel)
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task { await model.relaunch(app) }
    }
    private func app(for item: NSMenuItem) -> KalmApp? {
        guard let path = item.representedObject as? String else { return nil }
        return model.status?.apps.first { $0.path == path }
    }
    @objc private func settingsTapped() { openSettings() }
    @objc private func setupTapped() { openSetup() }
    @objc private func quitTapped() { NSApp.terminate(nil) }
}

private extension NSFont {
    func withBold() -> NSFont {
        NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask)
    }
}
