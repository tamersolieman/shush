import AppKit
import ApplicationServices

/// The selection being worked on.
struct Target {
    let app: NSRunningApplication
    let element: AXUIElement
    let text: String
    let anchor: SelectionAnchor
    let label: String
}

/// Replaces the selection, following the plan's rules: check nothing moved, confirm
/// the result, never paste twice, and put the clipboard back.
@MainActor
enum Replacer {
    static func replace(_ target: Target, with text: String) async -> String {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target.app.processIdentifier,
              let focused = AX.focusedElement(of: target.app), CFEqual(focused, target.element),
              AX.selection(of: focused)?.text == target.text
        else { return "stopped: selection changed" }

        let before = AX.string(focused, kAXValueAttribute)

        // Try a direct write only where its effect can be read back.
        if before != nil, AX.isSettable(focused, kAXSelectedTextAttribute) {
            AXUIElementSetAttributeValue(focused, kAXSelectedTextAttribute as CFString, text as CFString)
            try? await Task.sleep(for: .milliseconds(200))
            let after = AX.string(focused, kAXValueAttribute)
            if after != before {
                return after?.contains(text) == true ? "direct, confirmed" : "direct, unconfirmed"
            }
        }

        return await paste(text, into: focused, before: before)
    }

    private static func paste(_ text: String, into element: AXUIElement, before: String?) async -> String {
        let pasteboard = NSPasteboard.general
        let saved = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let ours = pasteboard.changeCount
        try? await Task.sleep(for: .milliseconds(40))
        press(key: 9) // V
        try? await Task.sleep(for: .milliseconds(600))
        let after = AX.string(element, kAXValueAttribute)

        // Restore, unless something new was copied in the meantime.
        if pasteboard.changeCount == ours {
            pasteboard.clearContents()
            pasteboard.writeObjects(saved.map { entries in
                let item = NSPasteboardItem()
                for (type, data) in entries { item.setData(data, forType: type) }
                return item
            })
        }

        if let after, after != before, after.contains(text) { return "paste, confirmed" }
        return "paste, unconfirmed"
    }

    private static func press(key: CGKeyCode) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
