import AppKit
import ApplicationServices

/// Replaces a selection only after confirming it is still the one that was previewed.
@MainActor
enum SelectionReplacer {
    static func replace(_ original: String, with text: String, in app: NSRunningApplication?) async -> Bool {
        guard let app, app.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier
        else { return false }
        var selected = selectedText()
        // Many apps don't report their selection, so copy it and look.
        if selected?.isEmpty != false { selected = await copiedSelection() }
        guard let selected, normalized(selected) == normalized(original) else { return false }
        TextInjector.insert(text)
        return true
    }

    /// Services can hand over different line endings from what the app reports.
    private static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00a0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func selectedText() -> String? {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused
        ) == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            focused as! AXUIElement, kAXSelectedTextAttribute as CFString, &value
        ) == .success else { return nil }
        return value as? String
    }

    /// Presses ⌘C, reads the result and puts the clipboard back as it was.
    private static func copiedSelection() async -> String? {
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.pasteboardItems?.map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        } ?? []

        let before = pasteboard.changeCount
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 8 /* C */, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: false)
        else { return nil }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)

        for _ in 0..<20 where pasteboard.changeCount == before {
            try? await Task.sleep(for: .milliseconds(20))
        }
        // Nothing was copied, so the clipboard is still the user's.
        guard pasteboard.changeCount != before else { return nil }
        let copied = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        pasteboard.writeObjects(saved.map { entry in
            let item = NSPasteboardItem()
            for (type, data) in entry { item.setData(data, forType: type) }
            return item
        })
        return copied
    }
}
