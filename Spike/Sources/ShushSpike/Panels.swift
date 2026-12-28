import AppKit
import SpikeCore
import SwiftUI

/// A floating panel that never takes keyboard focus from the app being written in.
final class FloatingPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(_ view: some View, near point: NSPoint) {
        let host = FirstClickView(rootView: view)
        let size = host.fittingSize
        contentView = host
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        var origin = NSPoint(x: point.x, y: point.y - size.height - 4)
        if let visible = screen?.visibleFrame {
            if origin.y < visible.minY { origin.y = point.y + 24 }
            origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
            origin.y = min(origin.y, visible.maxY - size.height)
        }
        setFrame(NSRect(origin: origin, size: size), display: true)
        orderFrontRegardless()
    }
}

private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Icon, tone menu and preview.
@MainActor
final class Assistant {
    static let shared = Assistant()

    let panel = FloatingPanel()
    private var target: Target?
    private var work: Task<Void, Never>?
    /// True while the menu or a preview is open, so selection changes don't close it.
    private(set) var isBusy = false

    func offer(_ target: Target) {
        guard !isBusy else { return }
        self.target = target
        let rect = AX.bounds(of: target.element, at: target.anchor)
        let mouse = NSEvent.mouseLocation
        Results.shared.update(target.label) {
            $0.selectionRead = true
            $0.iconAnchor = rect == nil ? "mouse" : target.anchor.name
        }
        let point = rect.map { NSPoint(x: $0.maxX, y: $0.minY) } ?? mouse
        panel.show(
            Button { [weak self] in self?.showMenu(at: point) } label: {
                Image(systemName: "pencil.and.scribble").padding(6)
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle()),
            near: point)
    }

    func close() {
        work?.cancel()
        work = nil
        isBusy = false
        target = nil
        panel.orderOut(nil)
    }

    private func showMenu(at point: NSPoint) {
        isBusy = true
        panel.show(
            card {
                ForEach(Tone.allCases) { tone in
                    Button(tone.rawValue) { [weak self] in self?.rewrite(tone, at: point) }
                }
                Divider()
                Button("Test replace (no AI)") { [weak self] in
                    guard let self, let target else { return }
                    preview(target.text.uppercased(), at: point)
                }
                Button("Underline this") { [weak self] in
                    guard let self, let target else { return }
                    UnderlineOverlay.shared.pin(target)
                    close()
                }
                Button("Close") { [weak self] in self?.close() }
            },
            near: point)
    }

    private func rewrite(_ tone: Tone, at point: NSPoint) {
        guard let text = target?.text else { return }
        guard TextRules.wordCount(text) <= 500 else {
            message("Select 500 words or fewer.", at: point)
            return
        }
        message("Rewriting...", at: point)
        work = Task {
            do {
                let result = try await Rewriter.apple(text, tone: tone)
                if !Task.isCancelled { preview(result, at: point) }
            } catch {
                if !Task.isCancelled { message("Could not rewrite: \(error.localizedDescription)", at: point) }
            }
        }
    }

    private func message(_ text: String, at point: NSPoint) {
        panel.show(
            card {
                Text(text).frame(maxWidth: 320, alignment: .leading)
                Button("Close") { [weak self] in self?.close() }
            },
            near: point)
    }

    private func preview(_ result: String, at point: NSPoint) {
        panel.show(
            card {
                Text(result).frame(width: 320, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                Text("Bold, links and lists in the selection may be lost.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Replace") { [weak self] in self?.apply(result, at: point) }
                    Button("Copy") { [weak self] in
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(result, forType: .string)
                        self?.close()
                    }
                    Button("Cancel") { [weak self] in self?.close() }
                }
            },
            near: point)
    }

    private func apply(_ result: String, at point: NSPoint) {
        guard let target else { return }
        panel.orderOut(nil)
        work = Task {
            let outcome = await Replacer.replace(target, with: result)
            Results.shared.update(target.label) { $0.replace = outcome }
            if outcome.hasSuffix(", confirmed") {
                close()
            } else {
                message("Replace: \(outcome). Check the text.", at: point)
            }
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6, content: content)
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .fixedSize()
    }
}

/// Draws one red underline under a pinned selection and follows it.
@MainActor
final class UnderlineOverlay {
    static let shared = UnderlineOverlay()

    private let window = FloatingPanel()
    private var target: Target?
    private var timer: Task<Void, Never>?
    private var last: NSRect?

    func pin(_ target: Target) {
        remove()
        self.target = target
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.backgroundColor = .systemRed
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    func remove() {
        timer?.cancel()
        timer = nil
        target = nil
        last = nil
        window.orderOut(nil)
    }

    private func tick() {
        guard let target,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == target.app.processIdentifier,
              let rect = AX.bounds(of: target.element, at: target.anchor),
              visibleArea(of: target).map({ $0.contains(NSPoint(x: rect.midX, y: rect.midY)) }) ?? true
        else {
            window.orderOut(nil)
            last = nil
            return
        }
        // Hidden while the text is moving, redrawn once it rests.
        guard rect == last else {
            window.orderOut(nil)
            last = rect
            return
        }
        window.setFrame(NSRect(x: rect.minX, y: rect.minY - 1, width: rect.width, height: 2), display: true)
        window.orderFrontRegardless()
        Results.shared.update(target.label) { $0.underlineDrawn = true }
    }

    private func visibleArea(of target: Target) -> NSRect? {
        AX.element(target.element, kAXWindowAttribute).flatMap(AX.frame(of:))
    }
}
