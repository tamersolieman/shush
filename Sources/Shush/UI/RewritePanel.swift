import AppKit
import ShushDictionary
import SwiftUI

/// The preview for a selection: pick a tone, see what changes, then Replace, Copy or close.
///
/// A non-activating panel, like the HUD, so the selection stays where it is.
@MainActor
final class RewritePanel: NSPanel {
    private static var current: RewritePanel?

    private var monitors: [Any] = []

    /// Under the pointer when the tallest panel fits there, over it when not. The same edge
    /// then stays put while the height follows the text.
    private var hangsBelow = true
    private var isPlaced = false

    static func show(_ text: String, from app: NSRunningApplication?) {
        current?.dismiss()
        let panel = RewritePanel()
        current = panel
        let host = NSHostingView(rootView: RewriteView(
            original: text, app: app,
            close: { [weak panel] in panel?.dismiss() },
            resized: { [weak panel] size in panel?.fit(size) }))
        // The panel sets its own frame, from the size the view reports.
        host.sizingOptions = []
        panel.contentView = host
        panel.fit(NSSize(width: RewriteView.width, height: 96))
        panel.orderFrontRegardless()
        panel.watchForDismissal()
    }

    /// Sizes the panel to its content, keeping it on the screen.
    private func fit(_ size: NSSize) {
        let mouse = NSEvent.mouseLocation
        let screen = isPlaced ? screen : NSScreen.screens.first(where: { $0.frame.contains(mouse) })
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let origin: NSPoint
        if isPlaced {
            // From where it is now, so a panel the user dragged doesn't jump back.
            origin = NSPoint(x: frame.minX, y: hangsBelow ? frame.maxY - size.height : frame.minY)
        } else {
            hangsBelow = mouse.y - Self.gap - RewriteView.maxHeight >= visible.minY
            origin = NSPoint(
                x: mouse.x - size.width / 2,
                y: hangsBelow ? mouse.y - Self.gap - size.height : mouse.y + Self.gap)
            isPlaced = true
        }
        setFrame(NSRect(origin: Self.keptOnScreen(origin, size: size, visible: visible), size: size), display: true)
        invalidateShadow()
    }

    private static let gap: CGFloat = 12

    static func keptOnScreen(_ origin: NSPoint, size: NSSize, visible: NSRect) -> NSPoint {
        NSPoint(
            x: min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8),
            y: min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8))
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
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // The help on Replace has to show while another app is in front.
        allowsToolTipsWhenApplicationIsInactive = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct RewriteView: View {
    static var width: CGFloat { L.isArabic ? 360 : 320 }
    static let maxHeight: CGFloat = 320
    private static let maxTextHeight: CGFloat = 220

    let original: String
    let app: NSRunningApplication?
    let close: () -> Void
    var resized: (CGSize) -> Void = { _ in }

    /// Shown instead of rewriting, for the screen tests: a result, an error, both, or
    /// neither for the busy state.
    var sample: (result: String?, problem: String?)?

    @State private var tone = Tone.fix
    @State private var result: String?
    @State private var problem: String?
    @State private var task: Task<Void, Never>?
    @State private var textHeight: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.snug) {
            tabs

            if result != nil || problem == nil {
                ScrollView {
                    Group {
                        if let result {
                            marked(result)
                                .textRenderer(NewWordUnderline())
                                .readingDirection(of: result)
                        } else {
                            Text(L.t("Rewriting…", "جارٍ إعادة الصياغة…")).foregroundStyle(DS.Color.textTertiary)
                        }
                    }
                    .font(DS.Font.popupBody)
                    .foregroundStyle(DS.Color.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { textHeight = $0 }
                }
                .frame(height: min(textHeight, Self.maxTextHeight))
                .scrollBounceBehavior(.basedOnSize)
            }

            if let problem {
                Text(problem)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.danger)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: DS.Space.base) {
                Spacer()
                Button(L.t("Copy", "نسخ")) {
                    guard let result else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result, forType: .string)
                    close()
                }
                .buttonStyle(.plain)
                .font(DS.Font.button)
                .foregroundStyle(DS.Color.primary)
                .frame(height: 24)
                .opacity(result == nil ? 0.4 : 1)
                .disabled(result == nil)

                Button(L.t("Replace", "استبدال")) {
                    guard let result else { return }
                    Task {
                        if await SelectionReplacer.replace(original, with: result, in: app) {
                            close()
                        } else {
                            // The new text stays on screen above the explanation.
                            problem = L.t("Could not replace it. Copy and paste instead.", "تعذّر الاستبدال. انسخ النص والصقه يدوياً.")
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(DS.Font.button)
                .foregroundStyle(DS.Color.textOnAccent)
                .padding(.horizontal, DS.Space.base)
                .frame(height: 24)
                .background(DS.Color.primary, in: .capsule)
                .opacity(result == nil || problem != nil ? 0.4 : 1)
                .disabled(result == nil || problem != nil)
                .help(L.t(
                    "New words are underlined. Replacing can lose bold, links or lists. ⌘Z brings the text back.",
                    "الكلمات الجديدة تحتها خط. قد يفقد الاستبدال التنسيق أو الروابط. اضغط ⌘Z للتراجع."
                ))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, DS.Space.base)
        .frame(width: Self.width)
        .card()
        .shushEnvironment()
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { resized($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear {
            if let sample { (result, problem) = sample } else { run(.fix) }
        }
        .onDisappear { task?.cancel() }
    }

    private var tabs: some View {
        HStack(spacing: DS.Space.tight) {
            ForEach(Tone.allCases) { option in
                Button(option.tabTitle) { run(option) }
                    .buttonStyle(.plain)
                    .font(DS.Font.popupTab)
                    .foregroundStyle(option == tone ? DS.Color.textOnAccent : DS.Color.textSecondary)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(option == tone ? DS.Color.primary : DS.Color.raised, in: .capsule)
                    .fixedSize()
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DS.Color.textTertiary)
                    .frame(width: 18, height: 22)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.t("Close", "إغلاق"))
        }
    }

    /// The result, with the words that are new carrying a mark for the underline.
    private func marked(_ text: String) -> Text {
        var runs: [(text: String, isNew: Bool)] = []
        func add(_ piece: Substring, _ isNew: Bool) {
            guard !piece.isEmpty else { return }
            if runs.last?.isNew == isNew {
                runs[runs.count - 1].text += piece
            } else {
                runs.append((String(piece), isNew))
            }
        }
        for word in WordDiff.marking(text, against: original) {
            // The spaces after a new word are not underlined.
            let end = word.text.lastIndex { !$0.isWhitespace }.map(word.text.index(after:)) ?? word.text.startIndex
            add(word.text[..<end], word.isNew)
            add(word.text[end...], false)
        }
        return runs.reduce(Text(verbatim: "")) { whole, run in
            let piece = run.isNew ? Text(run.text).customAttribute(NewWord()) : Text(run.text)
            return Text("\(whole)\(piece)")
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

private struct NewWord: TextAttribute {}

/// A 2 pt amber line under new words, which a plain underline can't draw.
private struct NewWordUnderline: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                context.draw(run)
                guard run[NewWord.self] != nil else { continue }
                let bounds = run.typographicBounds.rect
                context.fill(
                    Path(CGRect(x: bounds.minX, y: bounds.maxY - 2, width: bounds.width, height: 2)),
                    with: .color(DS.Color.accent))
            }
        }
    }
}
