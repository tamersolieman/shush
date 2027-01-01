import ShushDictionary
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Snippets: add, edit, delete, search, import and export as JSON.
///
/// Laid out like `DictionaryPanel` on purpose — same search/add bar, same row and editor
/// shapes — so the two pages read as one family.
struct SnippetsPanel: View {
    @State private var store = SnippetStore.shared
    @State private var query = ""
    @State private var editing: Snippet?
    @State private var isAdding = false
    @State private var justAddedID: UUID?
    @State private var notice: (text: String, isError: Bool)?

    private var snippets: [Snippet] { store.filtered(by: query) }

    /// Clears the search first: an active filter would hide the snippet that was just saved,
    /// which reads as "it wasn't recorded".
    private func markAdded(_ snippet: Snippet) {
        query = ""
        store.add(snippet)
        justAddedID = snippet.id
        Task {
            try? await Task.sleep(for: .seconds(3))
            if justAddedID == snippet.id { withAnimation(DS.Motion.base) { justAddedID = nil } }
        }
    }

    private func show(_ text: String, isError: Bool = false) {
        notice = (text, isError)
        Task {
            try? await Task.sleep(for: .seconds(4))
            if notice?.text == text { withAnimation(DS.Motion.base) { notice = nil } }
        }
    }

    private func importJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let count = try store.importFile(at: url)
            show(L.t("Imported \(L.english(count, "snippet"))", "تم استيراد \(ArabicNoun.ofSnippets.counted(count))"))
        } catch {
            show(L.t("Couldn't import — expected a JSON array of {\"cue\", \"text\"}.", "تعذر الاستيراد — يُتوقع ملف JSON يحتوي على مصفوفة {\"cue\", \"text\"}."), isError: true)
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "snippets.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.export(to: url)
            show(L.t("Exported \(L.english(store.snippets.count, "snippet"))", "تم تصدير \(ArabicNoun.ofSnippets.counted(store.snippets.count))"))
        } catch {
            show(L.t("Couldn't export: \(error.localizedDescription)", "تعذر التصدير: \(error.localizedDescription)"), isError: true)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.base) {
                SearchBar(text: $query, placeholder: L.t("Search snippets", "ابحث في المقتطفات"), trailing: 0)
                Button(L.t("Import", "استيراد"), action: importJSON)
                    .buttonStyle(ShushButtonStyle(kind: .secondary, height: 42))
                    .help(L.t("Import snippets from a JSON file", "استيراد المقتطفات من ملف JSON"))
                Button(L.t("Export", "تصدير"), action: exportJSON)
                    .buttonStyle(ShushButtonStyle(kind: .secondary, height: 42))
                    .help(L.t("Export snippets to a JSON file", "تصدير المقتطفات إلى ملف JSON"))
                    .disabled(store.snippets.isEmpty)
                Button(L.t("+ Add snippet", "+ إضافة مقتطف")) { isAdding = true }
                    .buttonStyle(ShushButtonStyle(kind: .primary, height: 42))
                    .keyboardShortcut("n", modifiers: .command)
            }
            .padding(.trailing, DS.Space.panel)

            if snippets.isEmpty {
                EmptyPage(
                    title: store.snippets.isEmpty ? L.t("No snippets yet", "لا توجد مقتطفات بعد") : L.t("No matches", "لا توجد نتائج"),
                    detail: store.snippets.isEmpty
                        ? L.t("Say a short cue and Shush types the full text. Add one, or import a JSON file.", "قُل عبارة قصيرة وسيكتب شُوش النص الكامل. أضف مقتطفاً أو استورد ملف JSON.")
                        : L.t("Try a different search.", "جرّب كلمة بحث أخرى.")
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: DS.Space.base) {
                            ForEach(snippets) { snippet in
                                SnippetRow(
                                    snippet: snippet,
                                    isHighlighted: snippet.id == justAddedID,
                                    onEdit: { editing = snippet },
                                    onToggle: {
                                        var updated = snippet
                                        updated.isEnabled.toggle()
                                        store.update(updated)
                                    },
                                    onDelete: { store.delete(snippet) }
                                )
                            }
                        }
                        .padding(.horizontal, DS.Space.panel)
                        .padding(.bottom, DS.Space.base)

                        Text(L.t("A snippet fires only when the cue is everything you said.", "يعمل المقتطف فقط عندما تكون العبارة هي كل ما قلته."))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.Color.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, DS.Space.panel)
                            .padding(.bottom, DS.Space.panel)
                    }
                    .onChange(of: justAddedID) { _, id in
                        guard let id else { return }
                        withAnimation(DS.Motion.base) { proxy.scrollTo(id, anchor: .top) }
                    }
                }
            }

            footer
        }
        .sheet(isPresented: $isAdding) {
            SnippetEditor(snippet: nil) { markAdded($0) }
        }
        .sheet(item: $editing) { snippet in
            SnippetEditor(snippet: snippet) { store.update($0) }
        }
    }

    private var footer: some View {
        HStack(spacing: DS.Space.roomy) {
            footerStatus
            Spacer()
            Text(L.t("Stored on this Mac, synced if you sign in", "محفوظة على هذا الجهاز وتُزامَن عند تسجيل الدخول"))
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)
        }
        .padding(.horizontal, DS.Space.panel)
        .padding(.vertical, DS.Space.base)
        .overlay(alignment: .top) {
            Rectangle().fill(DS.Color.border).frame(height: DS.Border.hairline)
        }
    }

    @ViewBuilder
    private var footerStatus: some View {
        if let notice {
            Text(notice.text)
                .font(DS.Font.meta)
                .foregroundStyle(notice.isError ? DS.Color.warning : DS.Color.primary)
        } else {
            Text(justAddedID == nil
                 ? L.t(L.english(store.snippets.count, "snippet"), ArabicNoun.snippets.counted(store.snippets.count))
                 : L.t("Saved · \(L.english(store.snippets.count, "snippet"))", "تم الحفظ · \(ArabicNoun.snippets.counted(store.snippets.count))"))
                .font(DS.Font.meta)
                .foregroundStyle(justAddedID == nil ? DS.Color.textTertiary : DS.Color.primary)
        }
    }
}

// MARK: - Row

private struct SnippetRow: View {
    let snippet: Snippet
    let isHighlighted: Bool
    let onEdit: () -> Void
    let onToggle: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.tight) {
            HStack(spacing: DS.Space.base) {
                Text("\u{201C}\(snippet.cue)\u{201D}")
                    .font(DS.Font.cardTitle)
                    .foregroundStyle(DS.Color.textPrimary)

                Spacer()

                Button(L.t("Delete", "حذف"), action: onDelete).buttonStyle(.shushDestructive)
                Button(L.t("Edit", "تعديل"), action: onEdit).buttonStyle(.shushLink)

                Toggle("", isOn: Binding(get: { snippet.isEnabled }, set: { _ in onToggle() }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(DS.Color.primary)
            }

            Text(snippet.text)
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)
                .lineLimit(2)
        }
        .opacity(snippet.isEnabled ? 1 : 0.5)
        .padding(.horizontal, DS.Space.wide)
        .padding(.vertical, DS.Space.roomy)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: isHighlighted ? DS.Color.primaryLight : DS.Color.surface)
    }
}

// MARK: - Editor

struct SnippetEditor: View {
    let snippet: Snippet?
    let onSave: (Snippet) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cue: String
    @State private var text: String
    @State private var selection: TextSelection?

    init(snippet: Snippet?, onSave: @escaping (Snippet) -> Void) {
        self.snippet = snippet
        self.onSave = onSave
        _cue = State(initialValue: snippet?.cue ?? "")
        _text = State(initialValue: snippet?.text ?? "")
    }

    private var draft: Snippet {
        Snippet(
            id: snippet?.id ?? UUID(),
            cue: cue.trimmingCharacters(in: .whitespacesAndNewlines),
            text: text,
            isEnabled: snippet?.isEnabled ?? true
        )
    }

    private var isDuplicate: Bool {
        SnippetStore.shared.hasCue(draft.cue, excluding: snippet?.id)
    }

    private var isValid: Bool {
        !SnippetMatcher.key(draft.cue).isEmpty
            && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isDuplicate
    }

    /// With no selection yet (the box was never focused) the edit lands at the end.
    private func format(_ style: SnippetFormat.Style) {
        var lower = text.count
        var upper = lower
        if case .selection(let range)? = selection?.indices {
            lower = text.distance(from: text.startIndex, to: range.lowerBound)
            upper = text.distance(from: text.startIndex, to: range.upperBound)
        }
        let edit = SnippetFormat.apply(style, to: text, selection: lower..<upper)
        text = edit.text
        selection = TextSelection(range:
            text.index(text.startIndex, offsetBy: edit.selection.lowerBound)
                ..< text.index(text.startIndex, offsetBy: edit.selection.upperBound)
        )
    }

    private var formatBar: some View {
        HStack(spacing: DS.Space.tight) {
            formatButton("bold", L.t("Bold", "عريض"), .bold)
            formatButton("italic", L.t("Italic", "مائل"), .italic)
            barDivider
            formatButton("list.bullet", L.t("Bulleted list", "قائمة نقطية"), .bulletList)
            formatButton("list.number", L.t("Numbered list", "قائمة مرقّمة"), .numberedList)
            barDivider
            formatButton("link", L.t("Link", "رابط"), .link)
        }
        .padding(.vertical, DS.Space.tight)
    }

    private var barDivider: some View {
        Rectangle().fill(DS.Color.border).frame(width: DS.Border.hairline, height: 16)
    }

    private func formatButton(_ symbol: String, _ label: String, _ style: SnippetFormat.Style) -> some View {
        Button { format(style) } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DS.Color.textSecondary)
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            Text(snippet == nil ? L.t("New snippet", "مقتطف جديد") : L.t("Edit snippet", "تعديل مقتطف"))
                .font(DS.Font.sheetTitle)
                .foregroundStyle(DS.Color.textPrimary)

            VStack(alignment: .leading, spacing: DS.Space.base) {
                FormField(L.t("When you say", "عندما تقول")) {
                    TextField(L.t("my calendly", "رابط اجتماعي"), text: $cue).frame(height: 36)
                }
                FormField(L.t("Type", "يكتب")) {
                    VStack(alignment: .leading, spacing: 0) {
                        formatBar
                        TextEditor(text: $text, selection: $selection)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 120, maxHeight: 200)
                    }
                }
            }

            Text(L.t(
                "Only fires when the cue is all you say, never inside a longer sentence. Formatting is typed as Markdown, so it renders where Markdown does.",
                "يعمل فقط عندما تكون العبارة هي كل ما تقوله، وليس داخل جملة أطول. يُكتب التنسيق بصيغة Markdown."
            ))
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textTertiary)

            if isDuplicate {
                HStack(alignment: .top, spacing: DS.Space.snug) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.Color.warning)
                    Text(L.t("Another snippet already uses this cue.", "يوجد مقتطف آخر يستخدم هذه العبارة بالفعل."))
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Color.textPrimary)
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
        .frame(width: 460)
        .background(DS.Color.surface)
        .shushEnvironment()
    }
}
