import AppKit
import SwiftUI

/// Harper's spelling and grammar flags for one transcript, each with its suggested fixes.
struct GrammarSheet: View {
    let run: DictationRun

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var flags: [GrammarFlag] = []
    @State private var status = L.t("Checking…", "جارٍ التدقيق…")
    @State private var checking = true

    init(run: DictationRun) {
        self.run = run
        _text = State(initialValue: run.text)
    }

    /// Another Mac's transcript can't be rewritten from here.
    private var canRewrite: Bool { RunStore.shared.localRuns.contains { $0.id == run.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            VStack(alignment: .leading, spacing: DS.Space.tight) {
                Text(L.t("Check grammar", "تدقيق نحوي"))
                    .font(DS.Font.sheetTitle)
                    .foregroundStyle(DS.Color.textPrimary)
                Text(L.t(
                    "Checked on this Mac by Harper. Nothing is sent anywhere.",
                    "يتم التدقيق محلياً على جهازك عبر Harper ولا يُرسل أي شيء للإنترنت."
                ))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }

            ScrollView {
                Text(text)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textPrimary)
                    .textSelection(.enabled)
                    .padding(DS.Space.base)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .readingDirection(of: text)
            }
            .frame(maxHeight: 140)
            .fixedSize(horizontal: false, vertical: text.count < 400)
            .card(radius: DS.Radius.control)

            if !status.isEmpty {
                Text(status)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textTertiary)
            } else {
                ScrollView {
                    VStack(spacing: DS.Space.snug) {
                        ForEach(flags) { row($0) }
                    }
                }
                .frame(maxHeight: 260)
                .fixedSize(horizontal: false, vertical: flags.count < 4)
            }

            HStack(spacing: DS.Space.snug) {
                Spacer()
                Button(L.t("Close", "إغلاق")) { dismiss() }
                    .buttonStyle(.shushSecondary)
                Button(canRewrite ? L.t("Save transcript", "حفظ النص") : L.t("Copy", "نسخ")) {
                    if canRewrite {
                        RunLog.update(id: run.id, text: text)
                    } else {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    dismiss()
                }
                .buttonStyle(.shushPrimary)
                .disabled(text == run.text)
            }
        }
        .padding(DS.Space.section)
        .frame(width: 520)
        .background(DS.Color.surface)
        .shushEnvironment()
        .task { await check() }
        // Harper holds about 160 MB, so it only runs while the sheet is open.
        .onDisappear { Task.detached { HarperClient.shared?.stop() } }
    }

    private func row(_ flag: GrammarFlag) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.tight) {
            Text("“\(flag.text)”")
                .font(DS.Font.label)
                .foregroundStyle(DS.Color.textPrimary)
            Text(flag.message)
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DS.Space.snug) {
                ForEach(flag.fixes.prefix(3), id: \.self) { fix in
                    Button(fix.text.isEmpty ? L.t("Remove", "حذف") : fix.text) {
                        text = GrammarFlag.applying(fix, to: text)
                        Task { await check() }
                    }
                    .buttonStyle(ShushButtonStyle(kind: .secondary, height: 28))
                    // Positions belong to the text that was checked.
                    .disabled(checking)
                }
            }
        }
        .padding(DS.Space.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: DS.Radius.control)
    }

    private func check() async {
        guard let harper = HarperClient.shared else {
            status = L.t("The grammar checker is not in this build.", "المدقق النحوي غير مدمج في هذه النسخة.")
            return
        }
        checking = true
        let source = text
        let words = DictionaryStore.shared.biasPhrases
        do {
            flags = try await Task.detached { try harper.check(source, accepting: words) }.value
            status = flags.isEmpty ? L.t("No problems found.", "لم يتم العثور على أخطاء.") : ""
            checking = false
        } catch {
            flags = []
            status = error.localizedDescription
        }
    }
}
