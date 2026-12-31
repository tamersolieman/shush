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
            HStack(spacing: DS.Space.base) {
                ForEach(Array(notice.changes.enumerated()), id: \.offset) { _, change in
                    HStack(spacing: DS.Space.tight) {
                        Text(change.heard)
                            .font(DS.Font.label)
                            .foregroundStyle(DS.Color.textPrimary)
                        Image(systemName: L.isArabic ? "arrow.left" : "arrow.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DS.Color.textTertiary)
                        Text(change.write)
                            .font(DS.Font.label)
                            .foregroundStyle(DS.Color.textPrimary)
                    }
                }
            }
            .lineLimit(1)

            Text(copied
                 ? L.t("Original copied. Paste it over the text.", "تم نسخ النص الأصلي. الصقه فوق النص.")
                 : L.t("Changed because it fits the sentence.", "تم التغيير لأنه يناسب السياق."))
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)

            HStack(spacing: DS.Space.snug) {
                Spacer()
                if !copied {
                    Button(L.t("Keep original", "إبقاء الأصل")) {
                        if notice.keepOriginal() { onDismiss() } else { copied = true }
                    }
                    .buttonStyle(.shushLink)
                    .padding(.trailing, DS.Space.base)
                }
                Button(L.t("OK", "حسناً"), action: onDismiss)
                    .buttonStyle(ShushButtonStyle(kind: .primary, height: 30))
            }
        }
        .padding(DS.Space.roomy)
        .frame(width: 360, alignment: .leading)
        .card()
        .shushEnvironment()
        .onHover(perform: onHoverChange)
    }
}
