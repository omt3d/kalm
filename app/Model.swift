import AppKit
import Combine

// MARK: - Decoding (tolerant: unknown fields ignored, unknown enum strings fall back)

private extension KeyedDecodingContainer {
    func lenient<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}

private struct Failable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

enum SetupState: String, Decodable, Equatable {
    case none, partial, ready, unknown
    init(from decoder: Decoder) throws {
        let s = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = SetupState(rawValue: s) ?? .unknown
    }
}

enum AppState: String, Decodable, Equatable {
    case protected, needsRelaunch = "needs_relaunch", waiting, off, unknown
    init(from decoder: Decoder) throws {
        let s = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = AppState(rawValue: s) ?? .unknown
    }
}

enum Method: String, Decodable, Equatable, CaseIterable {
    case main, backup, off, unknown
    init(from decoder: Decoder) throws {
        let s = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = Method(rawValue: s) ?? .unknown
    }
}

enum MethodKind: String { case country, adfit }

struct KalmApp: Decodable, Equatable, Identifiable {
    var path: String
    var name: String
    var bundleId: String
    var version: String
    var enabled: Bool
    var manual: Bool
    var missing: Bool
    var running: Bool
    var adsBlocked: Int
    var state: AppState
    var id: String { path }

    enum CodingKeys: String, CodingKey {
        case path, name, version, enabled, manual, missing, running, state
        case bundleId = "bundle_id"
        case adsBlocked = "ads_blocked"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        let fallbackName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let n: String = c.lenient(.name, fallbackName)
        name = n.isEmpty ? fallbackName : n
        bundleId = c.lenient(.bundleId, "")
        version = c.lenient(.version, "")
        enabled = c.lenient(.enabled, false)
        manual = c.lenient(.manual, false)
        missing = c.lenient(.missing, false)
        running = c.lenient(.running, false)
        adsBlocked = c.lenient(.adsBlocked, 0)
        state = c.lenient(.state, AppState.unknown)
    }
}

struct KalmStatus: Decodable, Equatable {
    var version: String
    var setup: SetupState
    var setupProblems: [String]
    var engineRunning: Bool
    var enabled: Bool
    var launchAtLogin: Bool
    var autoInclude: Bool
    var country: Method
    var adfit: Method
    var networksTotal: Int
    var networksMissing: [String]
    var networksConflicts: [String]
    var apps: [KalmApp]

    enum CodingKeys: String, CodingKey {
        case version, setup, enabled, methods, networks, apps
        case setupProblems = "setup_problems"
        case engineRunning = "engine_running"
        case launchAtLogin = "launch_at_login"
        case autoInclude = "auto_include"
    }
    private struct Methods: Decodable {
        var country: Method
        var adfit: Method
        enum CodingKeys: String, CodingKey { case country, adfit }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            country = c.lenient(.country, Method.unknown)
            adfit = c.lenient(.adfit, Method.unknown)
        }
    }
    private struct Networks: Decodable {
        var total: Int
        var missing: [String]
        var conflicts: [String]
        enum CodingKeys: String, CodingKey { case total, missing, conflicts }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            total = c.lenient(.total, 0)
            missing = c.lenient(.missing, [String]())
            conflicts = c.lenient(.conflicts, [String]())
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.lenient(.version, "")
        setup = c.lenient(.setup, SetupState.unknown)
        setupProblems = c.lenient(.setupProblems, [String]())
        engineRunning = c.lenient(.engineRunning, false)
        enabled = c.lenient(.enabled, false)
        launchAtLogin = c.lenient(.launchAtLogin, false)
        autoInclude = c.lenient(.autoInclude, false)
        let m: Methods? = c.lenient(.methods, nil)
        country = m?.country ?? .unknown
        adfit = m?.adfit ?? .unknown
        let n: Networks? = c.lenient(.networks, nil)
        networksTotal = n?.total ?? 0
        networksMissing = n?.missing ?? []
        networksConflicts = n?.conflicts ?? []
        let list: [Failable<KalmApp>] = c.lenient(.apps, [])
        apps = list.compactMap { $0.value }
    }

    var needsSetup: Bool { setup == .none || setup == .partial }
    var bothMethodsOff: Bool { country == .off && adfit == .off }

    func method(_ k: MethodKind) -> Method { k == .country ? country : adfit }
    mutating func setMethod(_ k: MethodKind, _ m: Method) {
        if k == .country { country = m } else { adfit = m }
    }
}

// MARK: - Model

enum SetupRun: Equatable {
    case idle, running, failed(String), done
}

@MainActor
final class KalmModel: ObservableObject {
    enum Connection: Equatable { case unknown, ok, cliMissing, failed(String) }

    @Published private(set) var status: KalmStatus?
    @Published private(set) var connection: Connection = .unknown
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var setupRun: SetupRun = .idle
    @Published var message: String?

    /// Number of visible windows / whether the menu is open: drives the poll interval.
    var windowsOpen = 0 {
        didSet {
            if (oldValue > 0) != (windowsOpen > 0) { reschedulePoll() }
        }
    }
    var menuOpen = false {
        didSet {
            if oldValue != menuOpen { reschedulePoll() }
        }
    }

    private static let decoder = JSONDecoder()
    /// Changes whose command has not finished: kept on top of any status read meanwhile.
    private var pending: [String: (inout KalmStatus) -> Void] = [:]
    private var refreshing = false
    private var polling = false
    private var pollTask: Task<Void, Never>?
    private var lastRefreshAt: Date?

    var usable: Bool { connection == .ok && status != nil }

    var headline: String {
        guard connection == .ok, let s = status else { return L10n.statusUnavailable }
        if s.setup == .none { return L10n.statusNeedsSetup }
        if !s.engineRunning { return L10n.statusEngineDown }
        if s.needsSetup { return L10n.statusNeedsRepair }
        if !s.enabled { return L10n.statusPaused }
        if s.bothMethodsOff { return L10n.statusNothing }
        return L10n.statusBlocking
    }

    /// Whether the engine is actually blocking (for the menu bar appearance).
    var isWorking: Bool {
        guard connection == .ok, let s = status else { return false }
        return !s.needsSetup && s.engineRunning && s.enabled && !s.bothMethodsOff
    }

    func isBusy(_ key: String) -> Bool { busy.contains(key) }

    // MARK: Polling

    func startPolling() {
        guard !polling else { return }
        polling = true
        reschedulePoll()
    }

    private func reschedulePoll() {
        guard polling else { return }
        pollTask?.cancel()
        let intervalNs: UInt64 = (windowsOpen > 0 || menuOpen) ? 3_000_000_000 : 15_000_000_000
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: intervalNs)
                guard !Task.isCancelled, let self else { return }
                if self.busy.isEmpty { await self.refresh() }
            }
        }
    }

    /// Reads the status. Non-forced calls never overlap and are dropped while a command runs.
    func refresh(force: Bool = false) async {
        if !force, busy.isEmpty, let last = lastRefreshAt, Date().timeIntervalSince(last) < 1.0 {
            return
        }
        if refreshing {
            guard force else { return }
            while refreshing { try? await Task.sleep(nanoseconds: 50_000_000) }
        }
        refreshing = true
        defer { refreshing = false }
        let r = await KalmCLI.run(["status", "--json"], timeout: 8)
        if !force && !busy.isEmpty { return } // stale: a command started meanwhile
        switch r.kind {
        case .missing:
            setConnection(.cliMissing)
            if status != nil { status = nil }
        case .launchFailed, .timedOut:
            setConnection(.failed(r.errorLine))
        case .ran:
            guard r.code == 0 else { setConnection(.failed(r.errorLine)); return }
            do {
                var s = try Self.decoder.decode(KalmStatus.self, from: r.out)
                for change in pending.values { change(&s) }
                lastRefreshAt = Date()
                setConnection(.ok)
                if s != status { status = s }
            } catch {
                setConnection(.failed(L10n.cliInvalid))
            }
        }
    }

    /// Publishes only real changes, so an open menu is not rebuilt on every poll.
    private func setConnection(_ c: Connection) {
        if connection != c { connection = c }
    }

    private func clearMessage() {
        if message != nil { message = nil }
    }

    // MARK: Commands

    /// Runs a quick command with an optimistic change that is reverted on failure.
    @discardableResult
    private func perform(_ key: String, _ args: [String], timeout: TimeInterval? = 30,
                         optimistic: ((inout KalmStatus) -> Void)? = nil) async -> Bool {
        guard !busy.contains(key) else { return false }
        busy.insert(key)
        let before = status
        if let optimistic, var s = status {
            optimistic(&s)
            status = s
            pending[key] = optimistic
        }
        let r = await KalmCLI.run(args, timeout: timeout)
        pending[key] = nil
        if r.ok {
            clearMessage()
        } else {
            status = before
            message = r.errorLine
        }
        await refresh(force: true)
        busy.remove(key)
        return r.ok
    }

    func setEnabled(_ on: Bool) async {
        await perform("enabled", ["set", "enabled", on ? "on" : "off"]) { $0.enabled = on }
    }
    func setMethod(_ kind: MethodKind, _ m: Method) async {
        guard m != .unknown else { return }
        await perform(kind.rawValue, ["set", kind.rawValue, m.rawValue]) { $0.setMethod(kind, m) }
    }
    /// Country change as main, ad server block as backup. Same as the engine's default.
    func useRecommendedMethods() async {
        guard !isBusy(MethodKind.country.rawValue), !isBusy(MethodKind.adfit.rawValue) else { return }
        if status?.country != .main { await setMethod(.country, .main) }
        if status?.country == .main, status?.adfit != .backup { await setMethod(.adfit, .backup) }
    }
    func setAutoInclude(_ on: Bool) async {
        await perform("auto", ["set", "auto-include", on ? "on" : "off"]) { $0.autoInclude = on }
    }
    func setLaunchAtLogin(_ on: Bool) async {
        await perform("login", ["set", "launch-at-login", on ? "on" : "off"]) { $0.launchAtLogin = on }
    }
    func setApp(_ app: KalmApp, enabled on: Bool) async {
        await perform("app:" + app.path, ["app", on ? "enable" : "disable", app.path]) { s in
            if let i = s.apps.firstIndex(where: { $0.path == app.path }) {
                s.apps[i].enabled = on
                s.apps[i].state = on ? .waiting : .off
            }
        }
    }
    func addApp(path: String) async {
        await perform("add", ["app", "add", path])
    }
    func removeApp(_ app: KalmApp) async {
        await perform("app:" + app.path, ["app", "remove", app.path]) { s in
            s.apps.removeAll { $0.path == app.path }
        }
    }
    func restartEngine() async {
        await perform("restart", ["restart"], timeout: 60)
    }

    func fetchLogs() async -> String {
        let r = await KalmCLI.run(["logs"], timeout: 15)
        return r.ok ? r.outText : r.errorLine
    }

    func runSetup() async {
        guard !busy.contains("setup") else { return }
        busy.insert("setup")
        setupRun = .running
        clearMessage()
        let r = await KalmCLI.run(["setup"], timeout: nil)
        await refresh(force: true)
        if r.ok {
            setupRun = .done
        } else if r.cancelled {
            setupRun = .idle
        } else {
            setupRun = .failed(r.errorLine)
            message = r.errorLine
        }
        busy.remove("setup")
    }

    func resetSetupRun() {
        if !busy.contains("setup") { setupRun = .idle }
    }

    /// Returns true when the CLI uninstall succeeded; cancel is silent.
    func uninstall() async -> Bool {
        guard !busy.contains("uninstall") else { return false }
        busy.insert("uninstall")
        clearMessage()
        let r = await KalmCLI.run(["uninstall"], timeout: nil)
        if !r.ok && !r.cancelled { message = r.errorLine }
        await refresh(force: true)
        busy.remove("uninstall")
        return r.ok
    }

    // MARK: Relaunch of a KakaoTalk app instance

    func relaunch(_ app: KalmApp) async {
        let key = "relaunch:" + app.path
        guard !busy.contains(key) else { return }
        busy.insert(key)
        defer { busy.remove(key) }
        clearMessage()
        let url = URL(fileURLWithPath: app.path)
        let target = url.resolvingSymlinksInPath().standardizedFileURL.path
        let instances = NSWorkspace.shared.runningApplications.filter {
            guard let u = $0.bundleURL else { return false }
            return u.resolvingSymlinksInPath().standardizedFileURL.path == target
        }
        for r in instances { r.terminate() }
        var waited = 0.0
        while waited < 10, instances.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            waited += 0.25
        }
        if instances.contains(where: { !$0.isTerminated }) {
            message = L10n.didNotQuit(app.name)
            await refresh(force: true)
            return
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = false
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: cfg)
        } catch {
            message = L10n.reopenFailed(app.name)
        }
        await refresh(force: true)
    }
}
