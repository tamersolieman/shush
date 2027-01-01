import ShushDictionary
import Foundation
import Observation

/// The dictionary, persisted as a plain text file you can edit by hand.
///
/// A text file rather than JSON, because the spec asks for something editable outside the UI
/// and JSON is only nominally that — quoting, escaping and a trailing-comma trap for anyone
/// adding a line in a hurry. The format is one entry per line:
///
/// ```
/// Anthropic
/// Vercel
/// cloud code -> Claude Code
/// # off: whisper flow -> Wispr Flow
/// ```
///
/// A bare line is a term. `X -> Y` is a correction. `#` starts a comment, and a disabled
/// entry is written as a `# off:` comment so it survives a round trip through the file
/// without silently disappearing.
///
/// The file is watched, so editing it in a text editor updates the UI live and vice versa.
@MainActor
@Observable
final class DictionaryStore {
    static let shared = DictionaryStore()

    private(set) var entries: [DictionaryEntry] = []

    /// Bumped whenever entries change, so the engine can rebuild its bias list lazily
    /// instead of on every transcription.
    private(set) var revision = 0

    private var watcher: DispatchSourceFileSystemObject?
    /// Set while we're writing, so our own save doesn't read back as an external edit.
    private var isSaving = false

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shush", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("dictionary.txt")
    }

    private init() {
        load()
        startWatching()
    }

    // MARK: - Editing

    func add(_ entry: DictionaryEntry) {
        entries.insert(entry, at: 0)
        save()
    }

    func update(_ entry: DictionaryEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index] = entry
        save()
    }

    func delete(_ entry: DictionaryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func delete(ids: Set<UUID>) {
        entries.removeAll { ids.contains($0.id) }
        save()
    }

    /// Adds or edits a word with all its mishearings. `original` is the spelling being edited.
    func save(_ word: DictionaryWord, replacing original: String?) {
        entries = DictionaryWord.saving(word, replacing: original, in: entries)
        save()
    }

    func setEnabled(_ enabled: Bool, write: String) {
        for index in entries.indices where entries[index].write == write { entries[index].isEnabled = enabled }
        save()
    }

    func delete(write: String) {
        entries.removeAll { $0.write == write }
        save()
    }

    /// Case- and diacritic-insensitive search across both sides of an entry and its note.
    func filtered(by query: String) -> [DictionaryEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        return entries.filter {
            $0.write.localizedStandardContains(trimmed) || $0.hear.localizedStandardContains(trimmed)
                || $0.note.localizedStandardContains(trimmed)
        }
    }

    /// A corrector over the current entries. Rebuilt on demand — compiling a few dozen small
    /// regexes is cheap next to transcription, and caching it invites staleness.
    var corrector: DictionaryCorrector { DictionaryCorrector(entries: entries) }

    var biasPhrases: [String] { DictionaryCorrector.biasPhrases(from: entries) }

    /// Whether anything has ever been saved here, so a fresh Mac doesn't count as having data
    /// to contribute to its first sync.
    var hasFile: Bool { FileManager.default.fileExists(atPath: Self.fileURL.path) }

    /// Writes text pulled from Drive straight to disk, reusing the existing `isSaving` guard so
    /// the file watcher doesn't mistake this for an external hand-edit and re-push it.
    func applyRemote(text: String) {
        isSaving = true
        defer { isSaving = false }
        try? text.write(to: Self.fileURL, atomically: true, encoding: .utf8)
        load()
    }

    /// Folds the Drive copy into this one when both changed since they last agreed. Goes
    /// through `save()`, so the result is written locally like any other edit.
    func merge(remoteText: String) {
        entries = DictionaryEntry.union(local: entries, remote: Self.parse(remoteText))
        save()
    }

    // MARK: - Persistence

    private func load() {
        guard let text = try? String(contentsOf: Self.fileURL, encoding: .utf8) else {
            // A file that is there but can't be read (saved in another encoding, say) is
            // copied aside, and the words in memory are kept, so the next save loses nothing.
            if hasFile {
                let backup = Self.fileURL.appendingPathExtension("bak")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.copyItem(at: Self.fileURL, to: backup)
                Log.app.error("dictionary.txt unreadable — copied to dictionary.txt.bak")
                return
            }
            entries = []
            revision += 1
            return
        }
        entries = Self.parse(text)
        revision += 1
    }

    static func parse(_ text: String) -> [DictionaryEntry] {
        // Set by a `# note:` line, taken by the entry on the next line.
        var pendingNote = ""
        return text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { rawLine in
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }

            // `# off:` is a disabled entry; any other comment is just a comment.
            var isEnabled = true
            var onlyWhenFits = false
            if line.hasPrefix("#") {
                var stripped = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if stripped.lowercased().hasPrefix("note:") {
                    pendingNote = stripped.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    return nil
                }
                if stripped.lowercased().hasPrefix("fits:") {
                    onlyWhenFits = true
                    stripped = stripped.dropFirst(5).trimmingCharacters(in: .whitespaces)
                }
                if stripped.lowercased().hasPrefix("off:") {
                    line = stripped.dropFirst(4).trimmingCharacters(in: .whitespaces)
                    isEnabled = false
                } else if onlyWhenFits {
                    line = stripped
                } else {
                    return nil
                }
                guard !line.isEmpty else { return nil }
            }

            let note = pendingNote
            pendingNote = ""

            if let arrow = line.range(of: "->") {
                let hear = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
                let write = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
                guard !hear.isEmpty, !write.isEmpty else { return nil }
                return DictionaryEntry(
                    kind: .correction, write: write, hear: hear, isEnabled: isEnabled, note: note,
                    onlyWhenFits: onlyWhenFits)
            }

            // "When it fits" only means something for a correction.
            guard !onlyWhenFits else { return nil }
            return DictionaryEntry(kind: .term, write: line, isEnabled: isEnabled, note: note)
        }
    }

    private func save() {
        revision += 1
        isSaving = true
        defer { isSaving = false }

        let body = entries.map(\.fileLine).joined(separator: "\n")
        let text = Self.header + body + "\n"
        try? text.write(to: Self.fileURL, atomically: true, encoding: .utf8)
        SyncEngine.shared.scheduleDictionaryPush()
    }

    private static let header = """
        # Shush dictionary
        #
        #   Anthropic                 a term — the engine is told this word exists
        #   cloud code -> Claude Code a correction — when you hear X, write Y
        #   # off: some rule -> Rule  a disabled entry
        #   # note: our AI tool       what the entry below it means
        #   # fits: boss -> BAUS      only when the sentence calls for it
        #
        # Edit this file directly if you like; the app picks up changes immediately.

        """

    // MARK: - External edits

    /// Watches the file so a hand edit shows up in the UI without a relaunch.
    ///
    /// Rearms after every event: an atomic write replaces the inode, so the descriptor we
    /// were watching is gone the moment the file changes — including when *we* save.
    private func startWatching() {
        watcher?.cancel()

        let descriptor = open(Self.fileURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .delete, .rename, .extend],
            queue: .main
        )

        source.setEventHandler { [weak self] in
            guard let self else { return }
            if !self.isSaving { self.load() }
            self.startWatching()
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()

        watcher = source
    }
}
