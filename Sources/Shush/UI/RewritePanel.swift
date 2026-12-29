import AppKit
import ShushDictionary
import SwiftUI

/// The preview for a selection: pick a tone, see what changes, then Replace, Copy or Cancel.
///
/// A non-activating panel, like the HUD, so the selection stays where it is.
@MainActor
final class RewritePanel: NSPanel {
    private static var current: RewritePanel?

    private var monitors: [Any] = []

    static func show(_ text: String, from app: NSRunningApplication?) {
        current?.dismiss()
        let panel = RewritePanel()
        current = panel
        let host = NSHostingView(rootView: RewriteView(original: text, app: app) { [weak panel] in
            panel?.dismiss()
        })
        panel.contentView = host
        panel.setContentSize(NSSize(width: 520, height: 420))
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: min(max(mouse.x - 260, visible.minX + 8), visible.maxX - 528),
                y: min(max(mouse.y - 440, visible.minY + 8), visible.maxY - 428)))
        }
        panel.orderFrontRegardless()
        panel.watchForDismissal()
    }

    /// A click anywhere else, or Escape, closes the preview.
    private func watchForDismissal() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Clicks in other apps. Escape pressed there reaches this monitor too.
        let outside = NSEvent.addGlobalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard event.type != .keyDown || event.keyCode == 53 else { return }
            Task { @MainActor in self?.dismiss() }
        }
        // Clicks in Shush's own windows, which a global monitor doesn't see.
        let inside = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            if event.window !== self { self?.dismiss() }
            return event
        }
        monitors = [outside, inside].compactMap { $0 }
    }

    private func dismiss() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        orderOut(nil)
        // Drops the view, which stops a rewrite still running.
        contentView = nil
        if Self.current === self { Self.current = nil }
    }

    private init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct RewriteView: View {
    let original: String
    let app: NSRunningApplication?
    let close: () -> Void

    @State private var tone = Tone.fix
    @State private var result: String?
    @State private var problem: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            HStack(spacing: DS.Space.tight) {
                ForEach(Tone.allCases) { option in
                    Button(option.rawValue) { run(option) }
                        .buttonStyle(.plain)
                        .font(DS.Font.button)
                        .foregroundStyle(option == tone ? .white : DS.Color.textSecondary)
                        .padding(.horizontal, DS.Space.snug)
                        .frame(height: 26)
                        .background(
                            option == tone ? DS.Color.primary : DS.Color.surfaceSecondary,
                            in: .rect(cornerRadius: DS.Radius.chip))
                }
            }

            ScrollView {
                Group {
                    if let result {
                        Text(highlighted(result))
                    } else {
                        Text(problem ?? "Rewriting…").foregroundStyle(DS.Color.textTertiary)
                    }
                }
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textPrimary)
                .textSelection(.enabled)
                .padding(DS.Space.base)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.control))

            Text("New words are highlighted. Replacing can lose bold, links or lists. ⌘Z brings the text back.")
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)

            HStack(spacing: DS.Space.snug) {
                Text("Powered by Shush")
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
                Spacer()
                button("Cancel") { close() }
                button("Copy") {
                    guard let result else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result, forType: .string)
                    close()
                }
                .disabled(result == nil)
                button("Replace", primary: true) {
                    guard let result else { return }
                    Task {
                        if await SelectionReplacer.replace(original, with: result, in: app) {
                            close()
                        } else {
                            problem = "Couldn't confirm the selection, so nothing was replaced. "
                                + "Press Copy and paste it yourself."
                            // Keep the new text on screen under the explanation.
                            self.result = result
                        }
                    }
                }
                .disabled(result == nil || problem != nil)
            }

            if let problem, result != nil {
                Text(problem)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.panel)
        .frame(width: 520, height: 420)
        .background(DS.Color.background, in: .rect(cornerRadius: DS.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.card)
                .strokeBorder(DS.Color.border, lineWidth: DS.Border.hairline)
        )
        .onAppear { run(.fix) }
        .onDisappear { task?.cancel() }
    }

    private func button(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Font.button)
                .foregroundStyle(primary ? .white : DS.Color.textPrimary)
                .padding(.horizontal, DS.Space.roomy)
                .frame(height: 32)
                .background(
                    primary ? DS.Color.primary : DS.Color.surfaceSecondary,
                    in: .rect(cornerRadius: DS.Radius.control))
        }
        .buttonStyle(.plain)
    }

    private func highlighted(_ text: String) -> AttributedString {
        WordDiff.marking(text, against: original).reduce(into: AttributedString()) { output, word in
            var piece = AttributedString(word.text)
            if word.isNew { piece.backgroundColor = DS.Color.primaryLight }
            output += piece
        }
    }

    private func run(_ option: Tone) {
        task?.cancel()
        tone = option
        result = nil
        problem = nil
        let terms = DictionaryStore.shared.biasPhrases
        task = Task {
            do {
                let text = try await Rewriter.rewrite(original, tone: option, keeping: terms)
                guard !Task.isCancelled else { return }
                result = text
            } catch {
                guard !Task.isCancelled else { return }
                problem = error.localizedDescription
            }
        }
    }
}
