import ShushDictionary
import SwiftUI

/// "Fix a misheard word": pick the words Shush got wrong in a transcript, type what was said,
/// and both the transcript and the dictionary are corrected.
struct FixWordSheet: View {
    let run: DictationRun

    @Environment(\.dismiss) private var dismiss
    @State private var selection: ClosedRange<Int>?
    @State private var write = ""
    @State private var heard = ""
    @State private var note = ""
    /// `nil` until chosen: an everyday word then starts as "When it fits".
    @State private var fits: Bool?

    private var transcript: TranscriptWords { TranscriptWords(run.text) }

    /// Another Mac's transcript can't be rewritten from here, though the word can still be saved.
    private var canRewrite: Bool { RunStore.shared.localRuns.contains { $0.id == run.id } }

    private var draft: DictionaryWord {
        DictionaryWord(
            write: write.trimmingCharacters(in: .whitespacesAndNewlines),
            mishearings: [heard.trimmingCharacters(in: .whitespacesAndNewlines)],
            note: note,
            whenItFits: (fits ?? EverydayWord.matches(heard)) ? [heard] : []
        )
    }

    private var isValid: Bool {
        !draft.write.isEmpty && !draft.mishearings[0].isEmpty && draft.write != draft.mishearings[0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            VStack(alignment: .leading, spacing: DS.Space.tight) {
                Text("Fix a misheard word")
                    .font(DS.Font.pageTitle)
                    .foregroundStyle(DS.Color.textPrimary)
                Text("Click the word Shush got wrong. Click a second word to pick everything between.")
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }

            ScrollView {
                FlowLayout(spacing: DS.Space.snug) {
                    ForEach(Array(transcript.words.enumerated()), id: \.offset) { index, word in
                        chip(word, index: index)
                    }
                }
                .padding(DS.Space.base)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 160)
            .fixedSize(horizontal: false, vertical: transcript.words.count < 50)
            .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.control))

            field("Should be", text: $write, prompt: "What you said")
            field("Heard as", text: $heard, prompt: "Pick words above")
            HStack(spacing: DS.Space.base) {
                FitPicker(heard: heard, choice: $fits)
                Text("“When it fits” reads the sentence first.")
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            field("Note, optional", text: $note, prompt: "What it is, e.g. our AI coding tool")

            ForEach(draft.entries.flatMap(DictionaryWarning.check)) { warning in
                Text(warning.message)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(DS.Space.base)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Color.warning.opacity(0.1), in: .rect(cornerRadius: DS.Radius.control))
            }

            if let selection, isValid, canRewrite {
                VStack(alignment: .leading, spacing: DS.Space.tight) {
                    Text("Preview")
                        .font(DS.Font.sectionHeader)
                        .foregroundStyle(DS.Color.textTertiary)
                    Text(transcript.replacing(selection, with: draft.write))
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Color.textPrimary)
                        .lineLimit(4)
                }
            }

            HStack(spacing: DS.Space.snug) {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, DS.Space.roomy)
                    .frame(height: 32)
                    .background(DS.Color.surfaceSecondary, in: .rect(cornerRadius: DS.Radius.control))
                Button {
                    save()
                } label: {
                    Text(canRewrite ? "Save and fix transcript" : "Save word")
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Space.roomy)
                        .frame(height: 32)
                        .background(DS.Color.primary, in: .rect(cornerRadius: DS.Radius.control))
                }
                .buttonStyle(.plain)
                .disabled(!isValid)
                .opacity(isValid ? 1 : 0.5)
            }
        }
        .padding(DS.Space.panel)
        .frame(width: 520)
        .background(DS.Color.background)
    }

    private func chip(_ word: String, index: Int) -> some View {
        let isPicked = selection?.contains(index) == true
        return Button {
            selection = TranscriptWords.selection(selection, clicking: index)
            heard = selection.map(transcript.phrase) ?? ""
        } label: {
            Text(word)
                .font(DS.Font.body)
                .foregroundStyle(isPicked ? .white : DS.Color.textPrimary)
                .padding(.horizontal, DS.Space.snug)
                .frame(height: 28)
                .background(isPicked ? DS.Color.primary : DS.Color.background, in: .rect(cornerRadius: DS.Radius.chip))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        FormField(label) { TextField(prompt, text: text).frame(height: 32) }
    }

    private func save() {
        guard isValid else { return }
        DictionaryStore.shared.save(draft, replacing: nil)
        // Only the picked words change. If "Heard as" was retyped, the pick still says which
        // words in this transcript were meant.
        if let selection, canRewrite {
            RunLog.update(id: run.id, text: transcript.replacing(selection, with: draft.write))
        }
        dismiss()
    }
}

/// Left-to-right, wrapping onto new lines.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = arrange(subviews, width: width)
        return CGSize(
            width: proposal.width ?? frames.map(\.maxX).max() ?? 0,
            height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero
        var rowHeight: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(.unspecified)
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + rowHeight + spacing)
                rowHeight = 0
            }
            let frame = CGRect(origin: origin, size: size)
            origin.x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            return frame
        }
    }
}
