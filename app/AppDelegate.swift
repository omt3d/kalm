import AppKit
import SwiftUI

private let showSettingsNotification = Notification.Name("dev.omt3d.Kalm.showSettings")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = KalmModel()
    private let settingsVisibility = WindowVisibility()
    private var menu: StatusMenuController?
    private var settingsWindow: NSWindow?
    private var setupWindow: NSWindow?

    private var renderDir: String? {
        let v = ProcessInfo.processInfo.environment["KALM_RENDER_DIR"]
        return (v?.isEmpty == false) ? v : nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let dir = renderDir {
            Task { await renderAll(to: dir) }
            return
        }
        if activateExistingInstance() { exit(0) }

        DistributedNotificationCenter.default().addObserver(
            forName: showSettingsNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.showMain() }
        }

        NSApp.mainMenu = makeMainMenu()
        let menu = StatusMenuController(model: model)
        menu.openSettings = { [weak self] in self?.openSettings() }
        menu.openSetup = { [weak self] in self?.openSetup() }
        self.menu = menu
        model.startPolling()

        let background = CommandLine.arguments.contains("--background")
        Task {
            await model.refresh(force: true)
            // Right after login the engine may still be starting: give it time before
            // calling the setup broken.
            var tries = 0
            while background, model.status?.setup == .partial, tries < 10 {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await model.refresh(force: true)
                tries += 1
            }
            // Opened right after an update: the engine is just restarting as the new version.
            while !background, model.status?.setupProblems == ["engine"], tries < 5 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await model.refresh(force: true)
                tries += 1
            }
            if model.status?.needsSetup == true {
                openSetup()
            } else if !background {
                openSettings()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMain()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Single instance

    /// Returns true when an older instance runs; it is told to show its settings.
    /// Only the younger one gives way: at login two can start together and must not both quit.
    private func activateExistingInstance() -> Bool {
        guard let bid = Bundle.main.bundleIdentifier else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        let mine = Self.startOrder(me)
        guard let other = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            .first(where: { $0.processIdentifier != me && Self.startOrder($0.processIdentifier) < mine })
        else { return false }
        if CommandLine.arguments.contains("--background") { return true }
        DistributedNotificationCenter.default().postNotificationName(
            showSettingsNotification, object: nil, userInfo: nil, deliverImmediately: true)
        other.activate(options: [.activateIgnoringOtherApps])
        return true
    }

    private static func startOrder(_ pid: pid_t) -> (UInt64, UInt64, pid_t) {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return (.max, .max, pid) }
        return (info.pbi_start_tvsec, info.pbi_start_tvusec, pid)
    }

    // MARK: Main menu (shown while a window is open; gives the standard shortcuts)

    private func makeMainMenu() -> NSMenu {
        let bar = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem()
            holder.submenu = menu
            bar.addItem(holder)
        }
        func item(_ title: String, _ action: Selector, _ key: String, target: AnyObject? = nil) -> NSMenuItem {
            let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
            it.target = target
            return it
        }
        submenu("Kalm", [
            item(L10n.about, #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item(L10n.settingsItem, #selector(settingsFromMenu), ",", target: self),
            .separator(),
            item(L10n.quit, #selector(NSApplication.terminate(_:)), "q"),
        ])
        submenu(L10n.editMenu, [
            item(L10n.copy, #selector(NSText.copy(_:)), "c"),
            item(L10n.selectAll, #selector(NSText.selectAll(_:)), "a"),
        ])
        submenu(L10n.windowMenu, [
            item(L10n.minimize, #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(L10n.close, #selector(NSWindow.performClose(_:)), "w"),
        ])
        return bar
    }

    @objc private func settingsFromMenu() { openSettings() }

    // MARK: Windows

    private func showMain() {
        if model.status?.needsSetup == true { openSetup() } else { openSettings() }
    }

    func openSettings() {
        let width = SettingsContent.contentWidth
        if settingsWindow == nil {
            let openSetupAction: () -> Void = { [weak self] in self?.openSetup() }
            let probe = NSHostingView(rootView: SettingsContent(model: model, onOpenSetup: openSetupAction, windowPaused: true))
            probe.frame = NSRect(x: 0, y: 0, width: width, height: 2000)
            probe.layoutSubtreeIfNeeded()
            let measured = probe.fittingSize.height

            let view = SettingsView(model: model, visibility: settingsVisibility, onOpenSetup: openSetupAction)
            let win = makeWindow(NSHostingView(rootView: view), title: "Kalm", width: width, resizable: true)
            win.contentMinSize = NSSize(width: width, height: 360)
            win.contentMaxSize = NSSize(width: width, height: 10_000)
            let cap = max(360, (NSScreen.main?.visibleFrame.height ?? 900) - 40)
            let initialHeight = min(max(measured > 0 ? measured : 720, 360), cap)
            win.setContentSize(NSSize(width: width, height: initialHeight))
            // Restore first: setFrameAutosaveName saves the current frame right away.
            if !win.setFrameUsingName("KalmMain") { win.center() }
            win.setFrameAutosaveName("KalmMain")
            settingsWindow = win
        }
        present(settingsWindow)
    }

    func openSetup() {
        model.resetSetupRun()
        if setupWindow == nil {
            let view = SetupView(model: model,
                                 onOpenSettings: { [weak self] in
                                     self?.setupWindow?.close()
                                     self?.openSettings()
                                 },
                                 onFinish: { [weak self] in self?.setupWindow?.close() })
            let host = NSHostingView(rootView: view)
            let win = makeWindow(host, title: L10n.setupTitle, width: SetupView.contentWidth, resizable: false)
            host.layoutSubtreeIfNeeded()
            let fit = host.fittingSize
            if fit.height > 0 {
                win.setContentSize(NSSize(width: SetupView.contentWidth, height: fit.height))
            }
            win.center()
            setupWindow = win
        }
        present(setupWindow)
    }

    private func makeWindow(_ content: NSView, title: String, width: CGFloat, resizable: Bool) -> NSWindow {
        var mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        if resizable { mask.insert(.resizable) }
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 640),
                           styleMask: mask, backing: .buffered, defer: false)
        win.title = title // still used by the Window menu, Mission Control and VoiceOver
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.toolbar = NSToolbar() // empty: only moves the window buttons in from the corner
        win.toolbarStyle = .unifiedCompact
        win.isReleasedWhenClosed = false
        win.contentView = content
        win.delegate = self
        return win
    }

    private func present(_ win: NSWindow?) {
        guard let win else { return }
        NSApp.setActivationPolicy(.regular)
        win.makeKeyAndOrderFront(nil)
        if win === settingsWindow {
            settingsVisibility.isVisible = true
        }
        model.windowsOpen = max(1, unoccludedWindowCount())
        NSApp.activate(ignoringOtherApps: true)
        Task { await model.refresh() }
    }

    private func unoccludedWindowCount(excluding: NSWindow? = nil) -> Int {
        [settingsWindow, setupWindow].compactMap { $0 }
            .filter { $0 !== excluding && $0.isVisible && $0.occlusionState.contains(.visible) }
            .count
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let win = notification.object as? NSWindow,
              win === settingsWindow || win === setupWindow else { return }
        if win === settingsWindow {
            let visible = win.occlusionState.contains(.visible)
            if settingsVisibility.isVisible != visible {
                settingsVisibility.isVisible = visible
            }
        }
        let wasIdle = (model.windowsOpen == 0)
        let nowOpen = unoccludedWindowCount()
        model.windowsOpen = nowOpen
        if wasIdle && nowOpen > 0 {
            Task { await model.refresh() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === settingsWindow {
            settingsVisibility.isVisible = false
        }
        model.windowsOpen = unoccludedWindowCount(excluding: closing)
        DispatchQueue.main.async { [weak self] in
            // Counted after the close: setup closes and opens settings in one go, and hiding
            // from the Dock then would push the new window behind other apps.
            guard let self, ![self.settingsWindow, self.setupWindow].contains(where: { $0?.isVisible == true })
            else { return }
            // AppKit's own record can lag behind and refuse ("already accessory") while the
            // Dock icon is still there; going through .regular brings the two back in step.
            if !NSApp.setActivationPolicy(.accessory) {
                NSApp.setActivationPolicy(.regular)
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    // MARK: Render hook

    private func renderAll(to dir: String) async {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        await model.refresh(force: true)
        for lang in [Lang.ko, Lang.en] {
            for dark in [false, true] {
                L10n.override = lang
                let tag = "\(lang.rawValue)-\(dark ? "dark" : "light")"
                let scheme: ColorScheme = dark ? .dark : .light
                await render(
                    AnyView(SettingsContent(model: model, isRenderHook: true).environment(\.colorScheme, scheme)),
                    width: SettingsContent.contentWidth,
                    dark: dark,
                    to: "\(dir)/settings-\(tag).png"
                )
                await render(
                    AnyView(SetupView(model: model)
                        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 38) } // the title bar
                        .environment(\.colorScheme, scheme)),
                    width: SetupView.contentWidth,
                    dark: dark,
                    to: "\(dir)/setup-\(tag).png"
                )
            }
        }
        exit(0)
    }

    private func render(_ view: AnyView, width: CGFloat, dark: Bool, to path: String) async {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 3000),
                           styleMask: [.titled], backing: .buffered, defer: false)
        win.appearance = appearance
        win.contentView = host
        win.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 300_000_000)
        var height = host.fittingSize.height
        if height < 200 { height = 1500 }
        win.setContentSize(NSSize(width: width, height: height))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(nanoseconds: 400_000_000)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}
