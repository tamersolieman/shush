import AppKit
import SwiftUI

/// Harper's spelling and grammar flags for one transcript, each with its suggested fixes.
struct GrammarSheet: View {
    let run: DictationRun

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var flags: [GrammarFlag] = []
    @State private var status = "Checking…"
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
                Text("Check grammar")
                    .font(DS.Font.pageTitle)
                    .foregroundStyle(DS.Color.textPrimary)
                Text("Checked on this Mac by Harper. Nothing is sent anywhere.")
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
            }
            .frame(maxHeight: 140)
            .fixedSize(horizontal: false, vertical: text.count < 400)
            .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.control))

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
                Button("Close") { dismiss() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, DS.Space.roomy)
                    .frame(height: 32)
                    .background(DS.Color.surfaceSecondary, in: .rect(cornerRadius: DS.Radius.control))
                Button {
                    if canRewrite {
                        RunLog.update(id: run.id, text: text)
                    } else {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    dismiss()
                } label: {
                    Text(canRewrite ? "Save transcript" : "Copy")
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Space.roomy)
                        .frame(height: 32)
                        .background(DS.Color.primary, in: .rect(cornerRadius: DS.Radius.control))
                }
                .buttonStyle(.plain)
                .disabled(text == run.text)
                .opacity(text == run.text ? 0.5 : 1)
            }
        }
        .padding(DS.Space.panel)
        .frame(width: 520)
        .background(DS.Color.background)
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
                    Button(fix.text.isEmpty ? "Remove" : fix.text) {
                        text = GrammarFlag.applying(fix, to: text)
                        Task { await check() }
                    }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
                    .padding(.horizontal, DS.Space.snug)
                    .frame(height: 24)
                    .background(DS.Color.primaryLight, in: .rect(cornerRadius: DS.Radius.chip))
                    // Positions belong to the text that was checked.
                    .disabled(checking)
                }
            }
        }
        .padding(DS.Space.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.control))
    }

    private func check() async {
        guard let harper = HarperClient.shared else {
            status = "The grammar checker is not in this build."
            return
        }
        checking = true
        let source = text
        let words = DictionaryStore.shared.biasPhrases
        do {
            flags = try await Task.detached { try harper.check(source, accepting: words) }.value
            status = flags.isEmpty ? "No problems found." : ""
            checking = false
        } catch {
            flags = []
            status = error.localizedDescription
        }
    }
}
