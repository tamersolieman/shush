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
                SearchBar(text: $query, placeholder: "Search words, mishearings or notes")
                    .padding(.trailing, 0)
                Button { isAdding = true } label: {
                    HStack(spacing: DS.Space.tight) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Add word")
                            .font(DS.Font.button)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Space.roomy)
                    .frame(height: 36)
                    .background(DS.Color.primary, in: .rect(cornerRadius: DS.Radius.control))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("n", modifiers: .command)
            }
            .padding(.trailing, DS.Space.panel)

            if words.isEmpty {
                EmptyPage(
                    title: store.entries.isEmpty ? "Dictionary is empty" : "No matches",
                    detail: store.entries.isEmpty
                        ? "Add words it keeps getting wrong."
                        : "Try a different search."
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
                        .padding(DS.Space.panel)
                        .padding(.top, 0)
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
            Text(justAdded == nil ? "\(wordCount) words" : "Saved · \(wordCount) words")
                .font(DS.Font.meta)
                .foregroundStyle(justAdded == nil ? DS.Color.textTertiary : DS.Color.primary)
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([DictionaryStore.fileURL])
            } label: {
                Text("Reveal dictionary.txt")
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            .buttonStyle(.plain)
            .help(DictionaryStore.fileURL.path)
        }
        .padding(.horizontal, DS.Space.panel)
        .padding(.vertical, DS.Space.base)
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Color.divider).frame(height: DS.Border.hairline)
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
                    .font(DS.Font.label)
                    .foregroundStyle(DS.Color.textPrimary)

                Text(word.note)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
                    .lineLimit(1)

                Spacer()

                if isHovering {
                    rowButton("Edit", action: onEdit)
                    rowButton("Delete", action: onDelete)
                }

                Toggle("", isOn: Binding(get: { word.isEnabled }, set: { _ in onToggle() }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(DS.Color.primary)
            }

            if !word.mishearings.isEmpty {
                Text("Heard as  " + word.mishearings.map {
                    word.whenItFits.contains($0.lowercased()) ? "\($0) (when it fits)" : $0
                }.joined(separator: "  ·  "))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.primary)
            }
        }
        .opacity(word.isEnabled ? 1 : 0.5)
        .padding(DS.Space.roomy)
        .background(isHighlighted ? DS.Color.primaryLight : DS.Color.surface, in: .rect(cornerRadius: DS.Radius.card))
        .onHover { isHovering = $0 }
    }

    private func rowButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textSecondary)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Editor

/// Add or edit one word, with the false-positive warnings shown live as you type.
private struct DictionaryEditor: View {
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
            Text(original == nil ? "Add word" : "Edit word")
                .font(DS.Font.pageTitle)
                .foregroundStyle(DS.Color.textPrimary)

            field("Should be", text: $write, prompt: "Claude Code")

            VStack(alignment: .leading, spacing: DS.Space.snug) {
                ScrollView {
                    VStack(spacing: DS.Space.snug) {
                        ForEach($heard) { $row in
                            HStack(alignment: .bottom, spacing: DS.Space.snug) {
                                field("Heard as", text: $row.text, prompt: "cloth code")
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
                                .help("Remove")
                            }
                        }
                    }
                }
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: heard.count <= 4)

                Button("+ Add another") { heard.append(Heard(text: "")) }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
            }

            Text("“When it fits” reads the sentence first. “Always” replaces every time.")
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)

            field("Note, optional", text: $note, prompt: "What it is, e.g. our AI coding tool")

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
                Button("Cancel") { dismiss() }
                    .buttonStyle(.plain)
                    .padding(.horizontal, DS.Space.roomy)
                    .frame(height: 32)
                    .background(DS.Color.surfaceSecondary, in: .rect(cornerRadius: DS.Radius.control))
                Button {
                    guard isValid else { return }
                    onSave(draft)
                    dismiss()
                } label: {
                    Text("Save")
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

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        FormField(label) { TextField(prompt, text: text).frame(height: 32) }
    }
}

/// "When it fits" or "Always" for one mishearing.
struct FitPicker: View {
    let heard: String
    @Binding var choice: Bool?

    var body: some View {
        Picker("Replace", selection: Binding(
            get: { choice ?? EverydayWord.matches(heard) },
            set: { choice = $0 }
        )) {
            Text("When it fits").tag(true)
            Text("Always").tag(false)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .frame(height: 32)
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
                .padding(.horizontal, DS.Space.base)
                .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.control))
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.control)
                        .strokeBorder(DS.Color.border, lineWidth: DS.Border.hairline)
                )
        }
    }
}
