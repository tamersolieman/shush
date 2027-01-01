import ShushDictionary
import AppKit
import SwiftUI

/// The dictionary: add, edit, delete, search.
///
/// Both entry kinds live in one list rather than separate tabs — they're two shapes of the
/// same idea and you want to see everything you've taught it at once. The kind is carried by
/// a small tag on each row.
struct DictionaryPanel: View {
    @State private var store = DictionaryStore.shared
    @State private var query = ""
    @State private var editing: DictionaryWord?
    @State private var isAdding = false

    @State private var justAdded: String?

    /// Every word with all its mishearings, narrowed to those with a line matching the search.
    private var words: [DictionaryWord] {
        let matching = Set(store.filtered(by: query).map(\.write))
        return DictionaryWord.group(store.entries).filter { matching.contains($0.write) }
    }

    private var wordCount: Int { DictionaryWord.group(store.entries).count }

    /// Clears the search first: an active filter would hide the word that was just saved,
    /// which reads as "it wasn't recorded".
    private func markAdded(_ word: DictionaryWord) {
        query = ""
        store.save(word, replacing: nil)
        let name = word.write.trimmingCharacters(in: .whitespacesAndNewlines)
        justAdded = name
        Task {
            try? await Task.sleep(for: .seconds(3))
            if justAdded == name { withAnimation(DS.Motion.base) { justAdded = nil } }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.base) {
                SearchBar(text: $query, placeholder: L.t("Search words, mishearings or notes", "ابحث في الكلمات أو النطق الخاطئ أو الملاحظات"), trailing: 0)
                Button(L.t("+ Add word", "+ إضافة كلمة")) { isAdding = true }
                    .buttonStyle(ShushButtonStyle(kind: .primary, height: 42))
                    .keyboardShortcut("n", modifiers: .command)
            }
            .padding(.trailing, DS.Space.panel)

            if words.isEmpty {
                EmptyPage(
                    title: store.entries.isEmpty ? L.t("Dictionary is empty", "القاموس فارغ") : L.t("No matches", "لا توجد نتائج"),
                    detail: store.entries.isEmpty
                        ? L.t("Add words it keeps getting wrong.", "أضف الكلمات التي يخطئ التطبيق في كتابتها.")
                        : L.t("Try a different search.", "جرّب كلمة بحث أخرى.")
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: DS.Space.base) {
                            ForEach(words) { word in
                                DictionaryRow(
                                    word: word,
                                    isHighlighted: word.write == justAdded,
                                    onEdit: { editing = word },
                                    onToggle: { store.setEnabled(!word.isEnabled, write: word.write) },
                                    onDelete: { store.delete(write: word.write) }
                                )
                            }
                        }
                        .padding(.horizontal, DS.Space.panel)
                        .padding(.bottom, DS.Space.panel)
                    }
                    .onChange(of: justAdded) { _, name in
                        guard let name else { return }
                        withAnimation(DS.Motion.base) { proxy.scrollTo(name, anchor: .top) }
                    }
                }
            }

            footer
        }
        .sheet(isPresented: $isAdding) {
            DictionaryEditor(word: nil) { markAdded($0) }
        }
        .sheet(item: $editing) { word in
            DictionaryEditor(word: word) { store.save($0, replacing: word.write) }
        }
    }

    /// The file path is shown because the spec asks for the dictionary to be editable outside
    /// the UI — which is only true if you can find it.
    private var footer: some View {
        HStack(spacing: DS.Space.snug) {
            Text(justAdded == nil
                 ? L.t(L.english(wordCount, "word"), ArabicNoun.words.counted(wordCount))
                 : L.t("Saved · \(L.english(wordCount, "word"))", "تم الحفظ · \(ArabicNoun.words.counted(wordCount))"))
                .font(DS.Font.meta)
                .foregroundStyle(justAdded == nil ? DS.Color.textTertiary : DS.Color.primary)
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([DictionaryStore.fileURL])
            } label: {
                Text(L.t("Reveal dictionary.txt", "إظهار dictionary.txt"))
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
            }
            .buttonStyle(.plain)
            .help(DictionaryStore.fileURL.path)
        }
        .padding(.horizontal, DS.Space.panel)
        .padding(.vertical, DS.Space.base)
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Color.border).frame(height: DS.Border.hairline)
        }
    }
}

// MARK: - Row

private struct DictionaryRow: View {
    let word: DictionaryWord
    let isHighlighted: Bool
    let onEdit: () -> Void
    let onToggle: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.snug) {
            HStack(spacing: DS.Space.base) {
                Text(word.write)
                    .font(DS.Font.cardTitle)
                    .foregroundStyle(DS.Color.textPrimary)

                Text(word.note)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
                    .lineLimit(1)

                Spacer()

                if isHovering {
                    Button(L.t("Delete", "حذف"), action: onDelete).buttonStyle(.shushDestructive)
                }
                Button(L.t("Edit", "تعديل"), action: onEdit).buttonStyle(.shushLink)

                Toggle("", isOn: Binding(get: { word.isEnabled }, set: { _ in onToggle() }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(DS.Color.primary)
            }

            if !word.mishearings.isEmpty {
                Text(L.t("Heard as  ", "تُسمع كـ:  ") + word.mishearings.map {
                    word.whenItFits.contains($0.lowercased())
                        ? L.t("\($0) (when it fits)", "\($0) (عندما يناسب السياق)")
                        : $0
                }.joined(separator: "  ·  "))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.primary)
            }
        }
        .opacity(word.isEnabled ? 1 : 0.5)
        .padding(.horizontal, DS.Space.wide)
        .padding(.vertical, DS.Space.roomy)
        .card(fill: isHighlighted ? DS.Color.primaryLight : DS.Color.surface)
        .onHover { isHovering = $0 }
    }
}

// MARK: - Editor

/// Add or edit one word, with the false-positive warnings shown live as you type.
struct DictionaryEditor: View {
    private struct Heard: Identifiable {
        let id = UUID()
        var text: String
        /// `nil` until chosen: an everyday word then starts as "When it fits".
        var fits: Bool?
    }

    let original: DictionaryWord?
    let onSave: (DictionaryWord) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var write: String
    @State private var note: String
    @State private var heard: [Heard]

    init(word: DictionaryWord?, onSave: @escaping (DictionaryWord) -> Void) {
        original = word
        self.onSave = onSave
        _write = State(initialValue: word?.write ?? "")
        _note = State(initialValue: word?.note ?? "")
        let existing = (word?.mishearings ?? []).map {
            Heard(text: $0, fits: word?.whenItFits.contains($0.lowercased()) == true)
        }
        _heard = State(initialValue: existing.isEmpty ? [Heard(text: "")] : existing)
    }

    private var draft: DictionaryWord {
        DictionaryWord(
            write: write.trimmingCharacters(in: .whitespacesAndNewlines),
            mishearings: heard.map(\.text),
            note: note,
            isEnabled: original?.isEnabled ?? true,
            whenItFits: Set(heard.filter { $0.fits ?? EverydayWord.matches($0.text) }.map(\.text))
        )
    }

    private var warnings: [DictionaryWarning] { draft.entries.flatMap(DictionaryWarning.check) }

    private var isValid: Bool { !draft.write.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            Text(original == nil ? L.t("Add word", "إضافة كلمة") : L.t("Edit word", "تعديل كلمة"))
                .font(DS.Font.sheetTitle)
                .foregroundStyle(DS.Color.textPrimary)

            field(L.t("Should be", "الكتابة الصحيحة"), text: $write, prompt: "Claude Code")

            VStack(alignment: .leading, spacing: DS.Space.snug) {
                ScrollView {
                    VStack(spacing: DS.Space.snug) {
                        ForEach($heard) { $row in
                            HStack(alignment: .bottom, spacing: DS.Space.snug) {
                                field(L.t("Heard as", "تُسمع كـ"), text: $row.text, prompt: L.t("cloth code", "كلاود كود"))
                                FitPicker(
                                    heard: row.text,
                                    choice: $row.fits)
                                Button {
                                    heard.removeAll { $0.id == row.id }
                                } label: {
                                    Image(systemName: "xmark")
                                        .frame(width: 24, height: 32)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(DS.Color.textTertiary)
                                .help(L.t("Remove", "إزالة"))
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: heard.count <= 4)

                Button(L.t("+ Add another", "+ إضافة نطق آخر")) { heard.append(Heard(text: "")) }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
            }

            Text(L.t(
                "“When it fits” reads the sentence first. “Always” replaces every time.",
                "«عندما يناسب السياق» يقرأ الجملة أولاً. «دائماً» يستبدل الكلمة في كل مرة."
            ))
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)

            field(L.t("Note, optional", "ملاحظة (اختياري)"), text: $note, prompt: L.t("What it is, e.g. our AI coding tool", "وصف مختصر، مثلاً أداة البرمجة"))

            ForEach(warnings) { warning in
                HStack(alignment: .top, spacing: DS.Space.snug) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Color.warning)
                    Text(warning.message)
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.base)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Color.warning.opacity(0.1), in: .rect(cornerRadius: DS.Radius.control))
            }

            HStack(spacing: DS.Space.snug) {
                Spacer()
                Button(L.t("Cancel", "إلغاء")) { dismiss() }
                    .buttonStyle(.shushSecondary)
                Button(L.t("Save", "حفظ")) {
                    guard isValid else { return }
                    onSave(draft)
                    dismiss()
                }
                .buttonStyle(.shushPrimary)
                .disabled(!isValid)
            }
        }
        .padding(DS.Space.section)
        .frame(width: 520)
        .background(DS.Color.surface)
        .shushEnvironment()
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        FormField(label) { TextField(prompt, text: text).frame(height: 36) }
    }
}

/// "When it fits" or "Always" for one mishearing.
struct FitPicker: View {
    let heard: String
    @Binding var choice: Bool?

    var body: some View {
        SegmentedChoice(
            options: [(true, L.t("When it fits", "حسب السياق")), (false, L.t("Always", "دائماً"))],
            selection: Binding(get: { choice ?? EverydayWord.matches(heard) }, set: { choice = $0 })
        )
        .accessibilityLabel(L.t("Replace", "استبدال"))
    }
}

/// A two or three way switch in the design's colours.
struct SegmentedChoice<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(DS.Font.sectionHeader)
                        .foregroundStyle(isSelected ? DS.Color.textOnAccent : DS.Color.textSecondary)
                        .padding(.horizontal, DS.Space.base)
                        .frame(height: 30)
                        .background(
                            isSelected ? DS.Color.primary : .clear, in: .rect(cornerRadius: DS.Radius.control - 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(DS.Space.hair + 1)
        .background(DS.Color.raised, in: .rect(cornerRadius: DS.Radius.control))
        .fixedSize()
    }
}

/// A label above a bordered control, shared by the Dictionary and Snippets editors.
struct FormField<Content: View>: View {
    let label: String
    let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.tight) {
            Text(label)
                .font(DS.Font.sectionHeader)
                .foregroundStyle(DS.Color.textTertiary)
            content
                .textFieldStyle(.plain)
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textPrimary)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, DS.Space.base)
                .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.control))
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.control)
                        .strokeBorder(DS.Color.borderStrong, lineWidth: DS.Border.hairline)
                )
        }
    }
}
