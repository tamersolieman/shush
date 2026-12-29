import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

/// A small Shush button beside text the user has just selected with the mouse. Off unless turned
/// on in Settings.
///
/// Deliberately light on other apps: nothing is polled, no app is switched into an accessibility
/// mode, the clipboard is never touched, and the focused field is asked for its selection once,
/// after a drag or double-click. Apps that don't report a selection get no icon; the keyboard
/// shortcut still works there.
@MainActor
final class SelectionIcon {
    static let shared = SelectionIcon()

    private var monitors: [Any] = []
    private var activation: NSObjectProtocol?
    private var pressedAt: NSPoint?
    private var pending: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var panel: NSPanel?

    /// Selecting in a terminal or a code editor is rarely about rewriting.
    private static let skipped: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty",
        "com.microsoft.VSCode", "com.apple.dt.Xcode", "com.todesktop.230313mzl4w4u92", "com.google.antigravity",
    ]

    func setEnabled(_ enabled: Bool) {
        enabled ? start() : stop()
    }

    private func start() {
        guard monitors.isEmpty else { return }
        // Global monitors only see other apps' events, so clicking the icon doesn't count.
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .keyDown, .scrollWheel]
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let type = event.type
            let clicks = type == .leftMouseUp ? event.clickCount : 0
            let shift = event.modifierFlags.contains(.shift)
            Task { @MainActor in self?.handle(type, clicks: clicks, shift: shift) }
        }
        if let monitor { monitors.append(monitor) }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.hide() }
        }
    }

    private func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        hide()
    }

    private func handle(_ type: NSEvent.EventType, clicks: Int, shift: Bool) {
        let mouse = NSEvent.mouseLocation
        switch type {
        case .leftMouseDown:
            hide()
            pressedAt = mouse
        case .leftMouseUp:
            let dragged = pressedAt.map { hypot(mouse.x - $0.x, mouse.y - $0.y) > 4 } ?? false
            pressedAt = nil
            guard dragged || clicks >= 2 || shift else { return }
            pending = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                self?.offer(at: mouse)
            }
        default:
            hide()
        }
    }

    private func offer(at point: NSPoint) {
        guard !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !Self.skipped.contains(app.bundleIdentifier ?? ""),
              let text = Self.editableSelection(in: app.processIdentifier)
        else { return }
        show(text, from: app, at: point)
    }

    /// The selected text of the focused field, if it can be edited and isn't a password.
    private static func editableSelection(in pid: pid_t) -> String? {
        let application = AXUIElementCreateApplication(pid)
        // A busy app must not stall Shush.
        AXUIElementSetMessagingTimeout(application, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.25)

        func string(_ attribute: String) -> String? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
            return value as? String
        }
        func settable(_ attribute: String) -> Bool {
            var answer: DarwinBoolean = false
            return AXUIElementIsAttributeSettable(element, attribute as CFString, &answer) == .success && answer.boolValue
        }

        guard string(kAXSubroleAttribute) != kAXSecureTextFieldSubrole as String,
              settable(kAXValueAttribute) || settable(kAXSelectedTextAttribute),
              let text = string(kAXSelectedTextAttribute),
              text.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
        else { return nil }
        return text
    }

    private func show(_ text: String, from app: NSRunningApplication, at point: NSPoint) {
        hide()
        let size = NSSize(width: 30, height: 30)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = FirstClickHostingView(rootView: SelectionButton { [weak self] in
            self?.hide()
            RewritePanel.show(text, from: app)
        })

        // Just below and to the right of where the selection ended, kept on screen.
        var origin = NSPoint(x: point.x + 6, y: point.y - size.height - 6)
        if let visible = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame {
            origin.x = min(origin.x, visible.maxX - size.width)
            if origin.y < visible.minY { origin.y = point.y + 12 }
        }
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        self.panel = panel

        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func hide() {
        pending?.cancel()
        pending = nil
        hideTask?.cancel()
        hideTask = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct SelectionButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let url = Bundle.main.url(forResource: "BrandMark", withExtension: "png"),
                   let mark = NSImage(contentsOf: url) {
                    Image(nsImage: mark).resizable().scaledToFit()
                } else {
                    Image(systemName: "pencil")
                }
            }
            .frame(width: 20, height: 20)
            .frame(width: 30, height: 30)
            .background(DS.Color.surface, in: Circle())
            .overlay(Circle().strokeBorder(DS.Color.border, lineWidth: DS.Border.hairline))
        }
        .buttonStyle(.plain)
        .help("Rewrite with Shush")
    }
}

/// The click that lands on the icon must count, though Shush isn't the active app.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
