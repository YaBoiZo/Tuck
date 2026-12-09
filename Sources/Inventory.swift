import AppKit
import ApplicationServices

/// One row in Tuck's list: an app's menu bar item(s), or one of Apple's.
struct BarItem: Identifiable, Equatable {
    enum Kind: Equatable { case app, apple, locked }
    let id: String          // bundle ID, or "apple.<name>"
    let name: String
    let kind: Kind
    let systemItems: [Int]  // MenuBarAgent system item numbers (Apple items)
    let symbol: String?     // SF Symbol for Apple items
    let running: Bool

    static func == (a: BarItem, b: BarItem) -> Bool {
        a.id == b.id && a.name == b.name && a.running == b.running
    }
}

/// Apple's own items. Numbers are MenuBarAgent's system item IDs, found by
/// testing on macOS 27.3: 0 battery, 1 bluetooth, 2 clock, 3 displays,
/// 4 keyboard, 5 sound, 6 wifi, 7-8 control center, 9 screen mirroring.
enum AppleItems {
    struct Def { let id: String; let name: String; let items: [Int]; let symbol: String; let moduleHints: [String] }

    static let all: [Def] = [
        Def(id: "apple.clock", name: "Clock", items: [2], symbol: "clock", moduleHints: ["clock"]),
        Def(id: "apple.controlcenter", name: "Control Center", items: [7, 8], symbol: "switch.2", moduleHints: ["bentobox", "controlcenter"]),
        Def(id: "apple.battery", name: "Battery", items: [0], symbol: "battery.75percent", moduleHints: ["battery"]),
        Def(id: "apple.wifi", name: "Wi-Fi", items: [6], symbol: "wifi", moduleHints: ["wifi"]),
        Def(id: "apple.bluetooth", name: "Bluetooth", items: [1], symbol: "dot.radiowaves.left.and.right", moduleHints: ["bluetooth"]),
        Def(id: "apple.sound", name: "Sound", items: [5], symbol: "speaker.wave.2", moduleHints: ["sound", "volume"]),
        Def(id: "apple.display", name: "Display", items: [3], symbol: "display", moduleHints: ["display"]),
        Def(id: "apple.keyboard", name: "Keyboard", items: [4], symbol: "keyboard", moduleHints: ["keyboard", "textinput"]),
        Def(id: "apple.mirroring", name: "Screen Mirroring", items: [9], symbol: "rectangle.on.rectangle", moduleHints: ["screenmirroring"]),
    ]

    static func def(_ id: String) -> Def? { all.first { $0.id == id } }

    /// Apple items macOS currently keeps on the bar, from MenuBarAgent's own prefs.
    static func present() -> [Def] {
        let positions = CFPreferencesCopyAppValue("TrailingItemPreferredPositions" as CFString,
                                                  "com.apple.MenuBarAgent" as CFString) as? [String: Any] ?? [:]
        let modules = positions.keys.filter { $0.hasPrefix("module:") }.map { $0.dropFirst(7).lowercased() }
        return all.filter { d in
            ["apple.clock", "apple.controlcenter"].contains(d.id)
                || modules.contains { m in d.moduleHints.contains { m.contains($0) } }
        }
    }
}

/// Finds the apps that have menu bar items.
enum Inventory {
    /// Bundles that host other things or never own a normal item.
    static let excluded: Set<String> = [
        "com.apple.MenuBarAgent", "com.apple.controlcenter", "com.apple.systemuiserver",
        "com.apple.dock", "com.apple.finder", "com.apple.WindowManager", "com.apple.notificationcenterui",
        "com.apple.loginwindow", "com.apple.Spotlight", "com.apple.screencaptureui",
    ]

    /// Menu bar apps seen on this Mac before (seeded from Thaw's list).
    static let seed: Set<String> = [
        "local.revgauge", "local.aiusage.menubar", "com.yaboizo.NetUsage", "eu.exelban.Stats",
        "com.anysphere.sand", "io.lawand.last-window-quits", "onebadidea.Swift-Quit",
        "app.monitorcontrol.MonitorControl", "pro.betterdisplay.BetterDisplay",
        "com.remotemouse.remotemouseserver", "local.autoquit", "ai.elementlabs.lmstudio",
        "com.anthropic.claudefordesktop", "com.carriez.rustdesk", "com.electron.ollama",
        "com.microsoft.teams2", "com.openai.codex", "ru.keepcoder.Telegram",
    ]

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// Running apps that own at least one menu bar item. With Accessibility
    /// this is exact (hidden items still answer); without it, a best guess.
    static func scanRunningApps(remembered: Set<String>) -> [(String, String)] {
        let me = Bundle.main.bundleIdentifier
        var out: [(String, String)] = []
        let trusted = hasAccessibility
        let statusBundles = trailingStatusBundles()
        for app in NSWorkspace.shared.runningApplications {
            guard let bid = app.bundleIdentifier, bid != me, !excluded.contains(bid) else { continue }
            // Helpers nested inside another app never own their own item.
            if let path = app.bundleURL?.path, path.contains(".app/Contents/") || path.contains(".appex") { continue }
            let has: Bool
            if trusted {
                has = hasExtrasItems(pid: app.processIdentifier)
            } else {
                has = seed.contains(bid) || remembered.contains(bid) || statusBundles.contains(bid)
                    || (app.activationPolicy == .accessory && !bid.hasPrefix("com.apple."))
            }
            let name = app.localizedName ?? bid
            if has, !name.localizedCaseInsensitiveContains("helper"), !bid.lowercased().hasSuffix(".helper") { out.append((bid, name)) }
        }
        return out
    }

    /// Bundles MenuBarAgent has positions stored for ("status:<bundle>::<item>").
    static func trailingStatusBundles() -> Set<String> {
        let positions = CFPreferencesCopyAppValue("TrailingItemPreferredPositions" as CFString,
                                                  "com.apple.MenuBarAgent" as CFString) as? [String: Any] ?? [:]
        return Set(positions.keys.compactMap { key -> String? in
            guard key.hasPrefix("status:"), let r = key.range(of: "::") else { return nil }
            return String(key[key.index(key.startIndex, offsetBy: 7)..<r.lowerBound])
        })
    }

    private static func hasExtrasItems(pid: pid_t) -> Bool {
        let ax = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(ax, 0.25)
        var bar: AnyObject?
        guard AXUIElementCopyAttributeValue(ax, "AXExtrasMenuBar" as CFString, &bar) == .success, let bar else { return false }
        var count: CFIndex = 0
        AXUIElementGetAttributeValueCount(bar as! AXUIElement, "AXChildren" as CFString, &count)
        return count > 0
    }

    private static var iconCache: [String: NSImage] = [:]

    static func icon(for bundleID: String) -> NSImage {
        if let i = iconCache[bundleID] { return i }
        let image: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        }
        image.size = NSSize(width: 32, height: 32)
        iconCache[bundleID] = image
        return image
    }
}
