import AppKit
import Combine

/// Tuck's whole state: which items are shown, and whether hidden ones are
/// peeking. Everything not in `shown` is hidden, so new items start hidden.
final class TuckModel: ObservableObject {
    static let shared = TuckModel()

    @Published private(set) var apps: [BarItem] = []
    @Published private(set) var appleItems: [BarItem] = []
    @Published private(set) var shown: Set<String>
    @Published private(set) var revealed = false
    @Published var shortcut: Shortcut { didSet { saveShortcut(); HotkeyCenter.shared.register(shortcut) } }
    @Published var opensAtLogin: Bool { didSet { LoginItem.set(opensAtLogin) } }
    @Published private(set) var hasAccessibility = Inventory.hasAccessibility

    let hider = MenuBarHider()
    private let defaults = UserDefaults.standard
    private var known: [String: String] // bundle ID -> name, every app ever listed
    private var rehide: DispatchWorkItem?
    private var retries = 0
    private var agentPID: pid_t = 0
    private var appsObservation: NSKeyValueObservation?
    private var scanPending = false

    static let defaultShown: Set<String> = [
        "local.revgauge", "local.aiusage.menubar", "com.yaboizo.NetUsage",
        "apple.clock", "apple.controlcenter", "apple.battery",
    ]
    /// Peeking ends on its own after this long.
    static let peekSeconds: Double = 30

    private init() {
        shown = Set(defaults.stringArray(forKey: "shown") ?? Array(Self.defaultShown))
        known = (defaults.dictionary(forKey: "knownApps") as? [String: String] ?? [:])
            .filter { !$0.value.localizedCaseInsensitiveContains("helper") && !$0.key.lowercased().hasSuffix(".helper") }
        if let d = defaults.data(forKey: "shortcut"), let s = try? JSONDecoder().decode(Shortcut.self, from: d) {
            shortcut = s
        } else {
            shortcut = .default
        }
        opensAtLogin = LoginItem.isEnabled
        defaults.set(Array(shown), forKey: "shown")
        hider.onResult = { [weak self] error in self?.handle(error) }
    }

    // MARK: - Start

    func start() {
        HotkeyCenter.shared.action = { [weak self] in self?.toggleReveal() }
        HotkeyCenter.shared.register(shortcut)
        if !defaults.bool(forKey: "didSetLogin") {
            defaults.set(true, forKey: "didSetLogin")
            opensAtLogin = true
        }
        apply()
        refreshItems()
        agentPID = Self.menuBarAgentPID()
        // One KVO callback per app launch or quit: no polling, near-zero idle cost.
        appsObservation = NSWorkspace.shared.observe(\.runningApplications, options: []) { [weak self] _, _ in
            DispatchQueue.main.async { self?.runningAppsChanged() }
        }
        let wc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            wc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.apply() }
            }
        }
    }

    // MARK: - Hide / show

    func isShown(_ id: String) -> Bool { shown.contains(id) }

    func setShown(_ id: String, _ on: Bool) {
        if on { shown.insert(id) } else { shown.remove(id) }
        defaults.set(Array(shown), forKey: "shown")
        apply()
    }

    func toggleReveal() { setRevealed(!revealed) }

    func setRevealed(_ on: Bool) {
        rehide?.cancel()
        revealed = on
        apply()
        if on {
            let w = DispatchWorkItem { [weak self] in self?.setRevealed(false) }
            rehide = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.peekSeconds, execute: w)
        }
        StatusItemController.shared?.refreshGlyph()
    }

    /// Pushes the current choice to the menu bar.
    func apply() {
        guard MenuBarHider.isAvailable else { return }
        if revealed { hider.showAll(); return }
        let me = Bundle.main.bundleIdentifier ?? "local.tuck"
        let bundles = shown.filter { !$0.hasPrefix("apple.") } + [me]
        let system = shown.compactMap { AppleItems.def($0)?.items }.flatMap { $0 }
        hider.hideAllExcept(bundleIDs: Array(Set(bundles)).sorted(), systemItems: Array(Set(system)).sorted())
    }

    private func handle(_ error: Error?) {
        guard let error else { retries = 0; return }
        NSLog("Tuck: menu bar update failed: \(error.localizedDescription)")
        guard retries < 5 else { return }
        retries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.apply() }
    }

    private func runningAppsChanged() {
        let pid = Self.menuBarAgentPID()
        if pid != agentPID {
            agentPID = pid
            // MenuBarAgent restarted: its old assertion is gone, so hide again.
            if pid != 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.apply() } }
        }
        // Coalesce bursts of launches into one rescan, a couple of seconds later
        // (menu bar apps take a moment to add their item).
        guard !scanPending else { return }
        scanPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.scanPending = false
            self?.refreshItems()
        }
    }

    private static func menuBarAgentPID() -> pid_t {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first?.processIdentifier ?? 0
    }

    // MARK: - Listing

    func refreshItems() {
        hasAccessibility = Inventory.hasAccessibility
        let remembered = Set(known.keys)
        DispatchQueue.global(qos: .utility).async {
            let found = Inventory.scanRunningApps(remembered: remembered)
            DispatchQueue.main.async { self.updateLists(found: found) }
        }
    }

    private func updateLists(found: [(String, String)]) {
        var changed = false
        for (bid, name) in found where known[bid] != name { known[bid] = name; changed = true }
        if Inventory.hasAccessibility {
            // With Accessibility the scan is exact: a running app it didn't find has no item.
            let runningNow = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            let found = Set(found.map(\.0))
            for bid in known.keys where runningNow.contains(bid) && !found.contains(bid) {
                known[bid] = nil; changed = true
            }
        }
        if changed { defaults.set(known, forKey: "knownApps") }
        let running = Set(found.map(\.0))
        let newApps = known.map { bid, name in
            BarItem(id: bid, name: name, kind: .app, systemItems: [], symbol: nil, running: running.contains(bid))
        }.sorted { a, b in
            if a.running != b.running { return a.running }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        if newApps != apps { apps = newApps }
        let newApple = AppleItems.present().map {
            BarItem(id: $0.id, name: $0.name, kind: .apple, systemItems: $0.items, symbol: $0.symbol, running: true)
        } + [BarItem(id: "apple.pills", name: "Activity pills", kind: .locked, systemItems: [], symbol: "capsule", running: true)]
        if newApple != appleItems { appleItems = newApple }
        DispatchQueue.main.async { PanelController.shared.fitToContent() }
    }

    func forget(_ id: String) {
        known[id] = nil
        defaults.set(known, forKey: "knownApps")
        apps.removeAll { $0.id == id }
    }

    private func saveShortcut() {
        if let d = try? JSONEncoder().encode(shortcut) { defaults.set(d, forKey: "shortcut") }
    }
}

/// Opens Tuck at login with a per-user LaunchAgent (works for an ad-hoc
/// signed app, needs no approval prompt).
enum LoginItem {
    static let label = "local.tuck.login"
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func set(_ on: Bool) {
        if on {
            let exe = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/Tuck").path
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [exe],
                "RunAtLoad": true,
                "LimitLoadToSessionType": "Aqua",
                "ProcessType": "Interactive",
            ]
            try? FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            (plist as NSDictionary).write(to: plistURL, atomically: true)
        } else {
            try? FileManager.default.removeItem(at: plistURL)
        }
    }
}
