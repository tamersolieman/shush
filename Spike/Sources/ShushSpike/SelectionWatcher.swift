import AppKit
import ApplicationServices
import SpikeCore

/// Follows the focused field and reports a selection once it has settled.
/// Polls, which is enough for a test; the real feature can use AXObserver.
@MainActor
final class SelectionWatcher {
    static let shared = SelectionWatcher()

    private var task: Task<Void, Never>?
    private var woken: Set<pid_t> = []
    private var candidate = ""
    private var offered = ""

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    private func tick() {
        guard let app = otherFrontApp() else { return reset() }
        if woken.insert(app.processIdentifier).inserted { AX.wakeUp(app) }

        guard let element = AX.focusedElement(of: app),
              !AX.isSecure(element), AX.isEditable(element),
              let selection = AX.selection(of: element),
              !selection.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !TextRules.isMostlyArabic(selection.text)
        else { return reset() }

        let key = "\(app.processIdentifier):\(selection.text)"
        guard key == candidate else {
            candidate = key
            if !Assistant.shared.isBusy { Assistant.shared.close() }
            return
        }
        guard key != offered else { return }
        offered = key
        Assistant.shared.offer(Target(
            app: app, element: element, text: selection.text, anchor: selection.anchor,
            label: Results.label(for: app)))
    }

    private func reset() {
        candidate = ""
        offered = ""
        if !Assistant.shared.isBusy { Assistant.shared.close() }
    }

    private func otherFrontApp() -> NSRunningApplication? {
        let app = NSWorkspace.shared.frontmostApplication
        return app?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : app
    }

    /// For the case where no icon appears: records what the app exposes, without any text.
    func diagnose() {
        guard let app = otherFrontApp() else { return }
        AX.wakeUp(app)
        let label = Results.label(for: app)
        var facts = "no focused element"
        if let element = AX.focusedElement(of: app) {
            facts = [
                "role \(AX.string(element, kAXRoleAttribute) ?? "?")",
                "editable \(AX.isEditable(element))",
                "value readable \(AX.string(element, kAXValueAttribute) != nil)",
                "selection \(AX.selection(of: element)?.anchor.name ?? "unreadable or empty")",
                "selected length \(AX.selectedRange(of: element).map { String($0.length) } ?? "?")",
            ].joined(separator: ", ")
        }
        Results.shared.update(label) { $0.diagnosis = facts }
    }
}
