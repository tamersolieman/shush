import AppKit
import ApplicationServices
import ShushDictionary
import SwiftUI

/// What was changed because it fitted the sentence, and what would have been typed otherwise.
struct FitNotice {
    let changes: [FitChange]
    let typed: String
    let original: String
    let runID: UUID?
    let target: NSRunningApplication?

    /// Puts the heard words back where the text was typed.
    ///
    /// Only text that can be found and selected is replaced. Anywhere else the original goes on
    /// the clipboard, so nothing is ever overwritten by guesswork.
    ///
    /// - Returns: `false` if the original was copied instead.
    @MainActor
    func keepOriginal() -> Bool {
        // Otherwise the watcher would read this as the user correcting the word.
        CorrectionWatcher.shared.cancel()
        if let runID { RunLog.update(id: runID, text: original) }
        if target?.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier,
           TextInjector.replace(typed, with: original) {
            return true
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(original, forType: .string)
        return false
    }
}

struct FitNoticeView: View {
    let notice: FitNotice
    let onDismiss: () -> Void
    var onHoverChange: (Bool) -> Void = { _ in }

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.snug) {
            Text(notice.changes.map { "\($0.heard) → \($0.write)" }.joined(separator: "   "))
                .font(DS.Font.label)
                .foregroundStyle(DS.Color.textPrimary)
                .lineLimit(1)

            Text(copied ? "Original copied. Paste it over the text." : "Changed because it fits the sentence.")
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)

            HStack(spacing: DS.Space.snug) {
                Spacer()
                if !copied {
                    Button("Keep original") {
                        if notice.keepOriginal() { onDismiss() } else { copied = true }
                    }
                    .buttonStyle(.shushLink)
                    .padding(.trailing, DS.Space.base)
                }
                Button("OK", action: onDismiss)
                    .buttonStyle(ShushButtonStyle(kind: .primary, height: 30))
            }
        }
        .padding(DS.Space.roomy)
        .frame(width: 360, alignment: .leading)
        .card()
        .shushText()
        .preferredColorScheme(Settings.shared.appearance.colorScheme)
        .onHover(perform: onHoverChange)
    }
}
