import AppKit

/// "Rewrite with Shush" in the Services menu, including the right-click menu of a selection.
///
/// It only receives text when the user picks it, so nothing in other apps is watched.
@MainActor
final class RewriteService: NSObject {
    /// The selector name matches `NSMessage` in Info.plist.
    @objc func rewriteSelection(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            error.pointee = "Select some text first." as NSString
            return
        }
        // Read before the panel appears: this is the app the selection is in.
        RewritePanel.show(text, from: NSWorkspace.shared.frontmostApplication)
    }
}
