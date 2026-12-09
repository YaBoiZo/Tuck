import AppKit
import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

struct PanelView: View {
    @ObservedObject var model = TuckModel.shared
    @ViewState private var recording = false
    @ViewState private var monitor: Any?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.6)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    section("Apps")
                    ForEach(model.apps) { row($0) }
                    if model.apps.isEmpty {
                        Text("No menu bar apps found yet.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                    }
                    section("Apple").padding(.top, 6)
                    ForEach(model.appleItems) { row($0) }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
            Divider().opacity(0.6)
            footer
        }
        .frame(width: 300)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Menu Bar").font(.system(size: 13, weight: .semibold))
            Spacer()
            Text("Show all").font(.system(size: 12)).foregroundStyle(.secondary)
            Toggle("Show all", isOn: Binding(get: { model.revealed }, set: { model.setRevealed($0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 2)
    }

    private func row(_ item: BarItem) -> some View {
        Row(item: item, model: model)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Text("Peek").font(.system(size: 12)).foregroundStyle(.secondary)
            Button(action: toggleRecording) {
                Text(recording ? "Type shortcut…" : model.shortcut.display)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(recording ? 0.14 : 0.07)))
            }
            .buttonStyle(.plain)
            .help("Shows hidden items for 30 seconds. Click to change.")
            Spacer()
            Menu {
                Toggle("Open at Login", isOn: $model.opensAtLogin)
                if !model.hasAccessibility {
                    Button("Allow Accessibility to Find Every Item…") { openAccessibility() }
                }
                Button("Rescan Menu Bar") { model.refreshItems() }
                Divider()
                Button("Quit Tuck (shows everything)") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 13))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private func toggleRecording() {
        if recording { stopRecording(); return }
        recording = true
        HotkeyCenter.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stopRecording(); return nil } // Esc cancels
            if let s = Shortcut(event: e) { model.shortcut = s; stopRecording() }
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        HotkeyCenter.shared.register(model.shortcut)
    }

    private func openAccessibility() {
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }
}

private struct Row: View {
    let item: BarItem
    @ObservedObject var model: TuckModel
    @ViewState private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name).font(.system(size: 13)).lineLimit(1)
                    .foregroundStyle(item.running ? .primary : .secondary)
                if let note { Text(note).font(.system(size: 10.5)).foregroundStyle(.tertiary).lineLimit(2) }
            }
            Spacer(minLength: 8)
            Toggle(item.name, isOn: Binding(get: { item.kind != .locked && model.isShown(item.id) },
                                            set: { model.setShown(item.id, $0) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                .disabled(item.kind == .locked)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hover ? 0.06 : 0)))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            if item.kind == .app && !item.running {
                Button("Remove from List") { model.forget(item.id) }
            }
        }
    }

    private var note: String? {
        switch item.kind {
        case .locked: return "Recording, sharing and Live Activity pills. macOS hides these while anything is hidden."
        case .app where !item.running: return "Not running"
        default: return nil
        }
    }

    @ViewBuilder private var icon: some View {
        if let symbol = item.symbol {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary)
        } else {
            Image(nsImage: Inventory.icon(for: item.id)).resizable().interpolation(.high)
                .opacity(item.running ? 1 : 0.5)
        }
    }
}

// MARK: - Window

final class TuckPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { PanelController.shared.close() }
}

final class PanelController: NSObject, NSWindowDelegate {
    static let shared = PanelController()
    private var panel: TuckPanel?
    private var clickMonitor: Any?
    var isOpen: Bool { panel?.isVisible ?? false }

    func toggle(below anchor: NSRect?) { isOpen ? close() : open(below: anchor) }

    func open(below anchor: NSRect?) {
        TuckModel.shared.refreshItems()
        let p = panel ?? makePanel()
        panel = p
        let host = p.contentView!.subviews.first as! NSHostingView<PanelView>
        let size = host.fittingSize
        let screen = anchor.flatMap { a in NSScreen.screens.first { $0.frame.contains(NSPoint(x: a.midX, y: a.midY)) } } ?? NSScreen.main
        var origin: NSPoint
        if let a = anchor {
            origin = NSPoint(x: a.minX - 6, y: a.minY - size.height - 6)
            if let vf = screen?.visibleFrame {
                origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
            }
        } else {
            let vf = screen?.visibleFrame ?? .zero
            origin = NSPoint(x: vf.midX - size.width / 2, y: vf.maxY - size.height - 12)
        }
        p.setFrame(NSRect(origin: origin, size: size), display: true)
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
    }

    /// Keeps the top edge put when the list changes size.
    func fitToContent() {
        guard let p = panel, p.isVisible, let host = p.contentView?.subviews.first else { return }
        let size = host.fittingSize
        let top = p.frame.maxY
        p.setFrame(NSRect(x: p.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
    }

    func close() {
        panel?.orderOut(nil)
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    private func makePanel() -> TuckPanel {
        let p = TuckPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 400),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .popUpMenu
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        let fx = NSVisualEffectView()
        fx.material = .popover
        fx.state = .active
        fx.blendingMode = .behindWindow
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 12
        fx.layer?.masksToBounds = true
        let host = NSHostingView(rootView: PanelView())
        host.sizingOptions = [.intrinsicContentSize]
        host.translatesAutoresizingMaskIntoConstraints = false
        fx.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: fx.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
            host.topAnchor.constraint(equalTo: fx.topAnchor),
            host.bottomAnchor.constraint(equalTo: fx.bottomAnchor),
        ])
        p.contentView = fx
        return p
    }
}
