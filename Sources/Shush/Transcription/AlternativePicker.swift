import Foundation

/// Chooses among the recogniser's guesses for one stretch of speech, leaning towards the
/// dictionary: a lower guess wins only if it has more of the dictionary's words than the ones
/// above it. With no dictionary words in any guess, the recogniser's first choice stands.
enum AlternativePicker {
    /// - Parameters:
    ///   - alternatives: the guesses, best first.
    ///   - terms: the dictionary's spellings.
    ///   - corrected: the dictionary's replacements, so that a guess holding a known
    ///     mishearing counts for the word it will become.
    static func pick(
        _ alternatives: [String], terms: [String], corrected: (String) -> String
    ) -> String {
        guard var best = alternatives.first else { return "" }
        var bestCount = count(terms, in: corrected(best))
        for other in alternatives.dropFirst() {
            let found = count(terms, in: corrected(other))
            if found > bestCount {
                best = other
                bestCount = found
            }
        }
        return best
    }

    /// How many of `terms` appear in `text` as whole words.
    private static func count(_ terms: [String], in text: String) -> Int {
        terms.filter { term in
            let pattern = "(?i)(?<!\\p{L})" + NSRegularExpression.escapedPattern(for: term) + "(?!\\p{L})"
            return text.range(of: pattern, options: .regularExpression) != nil
        }.count
    }
}
