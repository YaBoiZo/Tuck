import AppKit

@main
enum TuckMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ note: Notification) {
        // One Tuck at a time: a second launch just opens the first one's list.
        let me = NSRunningApplication.current
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first(where: { $0.processIdentifier != me.processIdentifier }) {
            other.activate()
            exit(0)
        }
        guard MenuBarHider.isAvailable else {
            let a = NSAlert()
            a.messageText = "Tuck needs macOS 27"
            a.informativeText = "This Mac's menu bar doesn't offer the hiding Tuck uses."
            a.runModal()
            NSApp.terminate(nil)
            return
        }
        StatusItemController.shared = StatusItemController()
        TuckModel.shared.start()
        if CommandLine.arguments.contains("--open") { StatusItemController.shared?.openPanel() }
    }

    /// Launching Tuck again (Dock, Spotlight, `open -a Tuck`) opens the list,
    /// so it's reachable even if its icon is off screen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        StatusItemController.shared?.openPanel()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {}

    func applicationWillTerminate(_ notification: Notification) {
        TuckModel.shared.hider.showAll()
    }
}

final class StatusItemController: NSObject {
    static var shared: StatusItemController?
    private let item: NSStatusItem

    override init() {
        item = NSStatusBar.system.statusItem(withLength: 22)
        super.init()
        item.autosaveName = "Tuck"
        item.behavior = []
        if let b = item.button {
            b.target = self
            b.action = #selector(clicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.setAccessibilityLabel("Tuck")
            b.toolTip = "Tuck"
        }
        refreshGlyph()
    }

    func refreshGlyph() {
        item.button?.image = Glyph.make(open: TuckModel.shared.revealed)
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        if e?.modifierFlags.contains(.option) == true {
            TuckModel.shared.toggleReveal()
            return
        }
        PanelController.shared.toggle(below: anchorRect())
    }

    func openPanel() { PanelController.shared.open(below: anchorRect()) }

    private func anchorRect() -> NSRect? {
        guard let b = item.button, let w = b.window else { return nil }
        let r = w.convertToScreen(b.convert(b.bounds, to: nil))
        // An item macOS has hidden has no real place on screen.
        guard r.width > 0, NSScreen.screens.contains(where: { $0.frame.intersects(r) }) else { return nil }
        return r
    }
}

/// Tuck's menu bar mark: a small, thin chevron. Points left while items are
/// tucked away, right while they're out.
enum Glyph {
    static func make(open: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 14, height: 16), flipped: false) { r in
            let p = NSBezierPath()
            let midY = r.midY, w: CGFloat = 4.2, h: CGFloat = 5.2
            let cx = r.midX
            if open {
                p.move(to: NSPoint(x: cx - w / 2, y: midY + h))
                p.line(to: NSPoint(x: cx + w / 2, y: midY))
                p.line(to: NSPoint(x: cx - w / 2, y: midY - h))
            } else {
                p.move(to: NSPoint(x: cx + w / 2, y: midY + h))
                p.line(to: NSPoint(x: cx - w / 2, y: midY))
                p.line(to: NSPoint(x: cx + w / 2, y: midY - h))
            }
            p.lineWidth = 1.6
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            NSColor.black.setStroke()
            p.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }
}
