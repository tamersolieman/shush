import Foundation

/// Which words of a rewrite are new, so a preview can highlight them.
public enum WordDiff {
    public struct Word: Equatable, Sendable {
        /// The word with the spaces and line breaks that follow it.
        public let text: String
        public let isNew: Bool
    }

    public static func marking(_ rewritten: String, against original: String) -> [Word] {
        let new = pieces(rewritten)
        let old = pieces(original).map(trimmed)
        let inserted = Set(new.map(trimmed).difference(from: old).compactMap { change -> Int? in
            guard case .insert(let offset, _, _) = change else { return nil }
            return offset
        })
        return new.enumerated().map { Word(text: $1, isNew: inserted.contains($0)) }
    }

    private static func trimmed(_ piece: String) -> String {
        piece.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Words, each keeping its trailing white space, so joining them gives the text back.
    private static func pieces(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inSpace = false
        for character in text {
            if inSpace && !character.isWhitespace {
                result.append(current)
                current = ""
            }
            inSpace = character.isWhitespace
            current.append(character)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
