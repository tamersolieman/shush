import Foundation

/// One word as the user thinks of it: the right spelling, every way it has been misheard, and a
/// note. The file keeps one line per mishearing; this groups those lines.
public struct DictionaryWord: Identifiable, Hashable, Sendable {
    public var id: String { write }
    public var write: String
    public var mishearings: [String]
    public var note: String
    public var isEnabled: Bool
    /// The mishearings (lowercased) replaced only "When it fits". The rest are "Always".
    public var whenItFits: Set<String>

    public init(
        write: String, mishearings: [String] = [], note: String = "", isEnabled: Bool = true,
        whenItFits: Set<String> = []
    ) {
        self.write = write
        self.mishearings = mishearings
        self.note = note
        self.isEnabled = isEnabled
        self.whenItFits = Set(whenItFits.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
    }

    /// Groups entries by their correct spelling, keeping the order words first appear in.
    public static func group(_ entries: [DictionaryEntry]) -> [DictionaryWord] {
        var order: [String] = []
        var words: [String: DictionaryWord] = [:]
        for entry in entries {
            var word = words[entry.write] ?? {
                order.append(entry.write)
                return DictionaryWord(write: entry.write, isEnabled: false)
            }()
            if entry.kind == .correction {
                word.mishearings.append(entry.hear)
                if entry.onlyWhenFits { word.whenItFits.insert(entry.hear.lowercased()) }
            }
            if word.note.isEmpty { word.note = entry.note }
            word.isEnabled = word.isEnabled || entry.isEnabled
            words[entry.write] = word
        }
        return order.compactMap { words[$0] }
    }

    /// The lines this word is stored as: one per mishearing, or a bare term if there are none.
    public var entries: [DictionaryEntry] {
        let write = write.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        let heard = mishearings
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        guard !heard.isEmpty else {
            return [DictionaryEntry(kind: .term, write: write, isEnabled: isEnabled, note: note)]
        }
        return heard.map {
            DictionaryEntry(
                kind: .correction, write: write, hear: $0, isEnabled: isEnabled, note: note,
                onlyWhenFits: whenItFits.contains($0.lowercased()))
        }
    }

    /// `entries` with the word called `original` (if any) replaced by `word`, in the same place.
    /// A word that already has the new spelling is folded in, so none of its mishearings are lost.
    public static func saving(
        _ word: DictionaryWord, replacing original: String?, in entries: [DictionaryEntry]
    ) -> [DictionaryEntry] {
        var merged = word
        merged.write = word.write.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = [original, merged.write].compactMap { $0?.lowercased() }
        for existing in group(entries) where existing.write.lowercased() == merged.write.lowercased()
            && existing.write != original {
            // The word being saved decides the mode of any mishearing it also lists.
            let listed = Set(word.mishearings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
            merged.whenItFits.formUnion(existing.whenItFits.subtracting(listed))
            merged.mishearings += existing.mishearings
            if merged.note.isEmpty { merged.note = existing.note }
        }
        let position = entries.firstIndex { names.contains($0.write.lowercased()) } ?? 0
        var result = entries.filter { !names.contains($0.write.lowercased()) }
        result.insert(contentsOf: merged.entries, at: min(position, result.count))
        return result
    }
}
