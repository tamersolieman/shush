import Foundation

/// One correction that actually fired, kept so history can show whether the dictionary is
/// earning its place.
public struct AppliedCorrection: Codable, Hashable, Sendable {
    /// The text as the engine produced it.
    public let from: String
    /// What it was rewritten to.
    public let to: String
    /// How many times it fired in this transcript.
    public let count: Int

    public init(from: String, to: String, count: Int) {
        self.from = from
        self.to = to
        self.count = count
    }
}

/// Rewrites transcribed text using the dictionary's correction pairs.
///
/// This is the guaranteed half of the dictionary. Engine biasing is a nudge — it raises the
/// odds of the right word and promises nothing — so anything that must be correct has to be
/// fixed here, after the fact, deterministically.
///
/// Three rules, all load-bearing:
///
/// **Longest match first.** "Claude Code" is applied before "Claude", so the longer rule
/// isn't pre-empted by a shorter one that overlaps it.
///
/// **Whole matches only.** Every pattern is fenced by word boundaries, so a rule for
/// "cloud code" can never touch "Cloudflare" or the ordinary word "cloud".
///
/// **Glued words still match.** Engines run words together — "CloudCode", "cloud-code" — so
/// the gap between the parts of a phrase is matched as *optional* whitespace or hyphens
/// rather than a literal space.
public struct DictionaryCorrector: Sendable {
    private let rules: [Rule]
    /// "When it fits" rules. `apply` never uses these: each occurrence has to be judged first.
    private let fitRules: [(regex: NSRegularExpression, write: String, note: String)]

    private struct Rule: Sendable {
        let regex: NSRegularExpression
        /// As the user wrote it, and escaped for use as a template.
        let write: String
        let template: String
        let trigger: String
        /// Arabic words take attached letters in front, so those rules rebuild each match.
        let arabic: Bool
    }

    public init(entries: [DictionaryEntry]) {
        // Longest trigger first. Sorting by the trigger's length is what makes "Claude Code"
        // win over "Claude" — once the longer rule has rewritten the span, the shorter one
        // no longer sees the text it would have matched.
        let corrections = entries
            .filter { $0.isEnabled && $0.kind == .correction }
            .filter { !$0.hear.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.hear.count > $1.hear.count }

        fitRules = corrections.filter(\.onlyWhenFits).compactMap { entry in
            Self.makeRegex(for: entry.hear).map { ($0, entry.write, entry.note) }
        }
        rules = corrections.filter { !$0.onlyWhenFits }.compactMap { entry in
            let arabic = Self.isArabic(entry.hear)
            guard let regex = arabic ? Self.makeArabicRegex(for: entry.hear, write: entry.write) : Self.makeRegex(for: entry.hear)
            else { return nil }
            return Rule(
                regex: regex,
                write: entry.write,
                template: NSRegularExpression.escapedTemplate(for: entry.write),
                trigger: entry.hear,
                arabic: arabic
            )
        }
    }

    public var isEmpty: Bool { rules.isEmpty }

    /// Applies every rule in order.
    ///
    /// - Returns: the rewritten text, plus one `AppliedCorrection` per rule that fired.
    /// - Parameter skipping: correct spellings already written by an earlier pass, so a second
    ///   pass can't expand them again ("Claude" → "Claude Code" → "Claude Code Code").
    public func apply(
        to text: String, skipping: Set<String> = []
    ) -> (text: String, applied: [AppliedCorrection]) {
        guard !rules.isEmpty, !text.isEmpty else { return (text, []) }

        // Normalize to NFC before matching. macOS hands back decomposed (NFC vs NFD) strings
        // in several places — a filesystem read of the dictionary being the obvious one — and
        // "café" decomposed is five scalars where composed is four. The pattern and the text
        // must be in the same form or an accented trigger silently never matches. The Windows
        // implementation normalizes identically; this is part of the shared contract.
        var result = text.precomposedStringWithCanonicalMapping
        var applied: [AppliedCorrection] = []

        for rule in rules where !skipping.contains(rule.write) {
            let range = NSRange(result.startIndex..., in: result)
            let matches = rule.regex.numberOfMatches(in: result, range: range)
            guard matches > 0 else { continue }

            // Record what the engine actually produced, not the rule's trigger — seeing the
            // real mishearing is the point, and it can differ from the trigger in case or
            // spacing ("CloudCode" matched by "cloud code").
            let firstMatch = rule.regex.firstMatch(in: result, range: range)
            let heard = firstMatch
                .flatMap { Range($0.range, in: result) }
                .map { String(result[$0]) } ?? rule.trigger

            if rule.arabic {
                result = Self.replacingArabic(rule, in: result)
            } else {
                result = rule.regex.stringByReplacingMatches(
                    in: result,
                    range: range,
                    withTemplate: rule.template
                )
            }

            applied.append(AppliedCorrection(
                from: heard,
                to: rule.write,
                count: matches
            ))
        }

        return (result, applied)
    }

    /// Builds the pattern for one trigger phrase.
    ///
    /// The parts are joined with `[\s\-]*` — zero or more spaces or hyphens — which is what
    /// catches "CloudCode" and "Cloud-Code" alongside the spaced form.
    ///
    /// The fences are lookarounds on letters and digits rather than `\b`. `\b` would treat a
    /// trailing hyphen or apostrophe as a boundary and let a rule bite into a longer word;
    /// requiring that no letter or digit sits on either side is the stricter guarantee, and
    /// it's what keeps "cloud code" off "Cloudflare".
    private static func makeRegex(for trigger: String) -> NSRegularExpression? {
        // NFC here too, matching `apply(to:)` — a trigger typed into the UI and a trigger read
        // back from the dictionary file can arrive in different normal forms.
        let parts = trigger
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "\t" })
            .map { NSRegularExpression.escapedPattern(for: String($0)) }

        guard !parts.isEmpty else { return nil }

        let body = parts.joined(separator: "[\\s\\-]*")
        let pattern = "(?<![\\p{L}\\p{N}])\(body)(?![\\p{L}\\p{N}])"

        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }
}

// MARK: - Arabic

extension DictionaryCorrector {
    private static func isArabic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) }
    }

    /// Like `makeRegex`, with two differences: أ, إ, آ and ا count as one letter, and the
    /// letters Arabic writes attached to the front of a word (و، ف، ب، ك، ل، ال) may precede
    /// it. They are captured so they can be kept.
    ///
    /// The shorter the word, the fewer are allowed: ك + بير spells the ordinary word كبير.
    ///
    /// A word heard with its article ("الجيرا" for "Jira") is matched as the word itself, so the
    /// article is kept and the word is found without it too. A short one still needs its article.
    private static func makeArabicRegex(for trigger: String, write: String) -> NSRegularExpression? {
        var words = trigger
            .precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" })
        guard !words.isEmpty else { return nil }
        let hasArticle = startsWithArticle(words[0], write: write)
        if hasArticle { words[0] = words[0].dropFirst(2) }

        let body = words
            .map {
                NSRegularExpression.escapedPattern(for: String($0))
                    .replacingOccurrences(of: "[اأإآ]", with: "[اأإآ]", options: .regularExpression)
            }
            .joined(separator: "[\\s\\-]*")

        let article = "[وف]?(?:[بك]?ال|لل)"
        let prefix: String
        let length = words.reduce(0) { $0 + $1.count }
        switch length {
        case ..<3: prefix = ""
        case 3: prefix = hasArticle ? article : "\(article)|و"
        default: prefix = "\(article)|[وف]?[بكل]|[وف]"
        }
        let group = prefix.isEmpty ? "()" : "(\(prefix))\(hasArticle && length == 3 ? "" : "?")"
        return try? NSRegularExpression(
            pattern: "(?<![\\p{L}\\p{N}])\(group)\(body)(?![\\p{L}\\p{N}])", options: [.caseInsensitive])
    }

    /// Whether the "ال" of a heard word is the article, not the word's own sound: "Alexa" is
    /// heard as "اليكسا", and "Ultra" as "الترا".
    private static func startsWithArticle(_ word: Substring, write: String) -> Bool {
        word.hasPrefix("ال") && word.count >= 5 && !isArabic(write)
            && write.range(of: "^[aeiou]l", options: [.regularExpression, .caseInsensitive]) == nil
    }

    private static func replacingArabic(_ rule: Rule, in text: String) -> String {
        let result = NSMutableString(string: text)
        let matches = rule.regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            let found = match.range(at: 1)
            let prefix = found.location == NSNotFound ? "" : (text as NSString).substring(with: found)
            result.replaceCharacters(in: match.range, with: attach(prefix, to: rule.write))
        }
        return result as String
    }

    /// "ال" + "Jira" is written "الـJira". A lone و or ف stands apart from an English word.
    private static func attach(_ prefix: String, to write: String) -> String {
        guard !prefix.isEmpty else { return write }
        guard isArabic(write) else {
            return prefix + (prefix == "و" || prefix == "ف" ? " " : "ـ") + write
        }
        // Don't write the article twice.
        if write.hasPrefix("ال") {
            if prefix.hasSuffix("ال") || prefix.hasSuffix("لل") { return prefix + write.dropFirst(2) }
        }
        return prefix + write
    }
}

// MARK: - "When it fits"

/// One place in a text where a "When it fits" rule could apply.
public struct FitCandidate: Sendable, Equatable {
    /// Where the heard words are, in the text `fitCandidates` was given (NFC).
    public let range: NSRange
    public let heard: String
    public let write: String
    public let note: String
    /// The sentence as heard, and the same sentence with the word swapped in.
    public let sentence: String
    public let replaced: String
}

/// A "When it fits" replacement that was made, with enough to take it back later.
public struct FitChange: Sendable, Equatable {
    public let heard: String
    public let write: String
    /// Which occurrence of `write` in the rewritten text is ours, and how many there were.
    public let ordinal: Int
    public let total: Int
}

public extension DictionaryCorrector {
    /// Every place a "When it fits" rule matches, in reading order, longest rule winning overlaps.
    func fitCandidates(in text: String) -> [FitCandidate] {
        let text = text.precomposedStringWithCanonicalMapping
        let string = text as NSString
        var found: [FitCandidate] = []

        for rule in fitRules {
            for match in rule.regex.matches(in: text, range: NSRange(location: 0, length: string.length)) {
                let range = match.range
                guard !found.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) else { continue }
                let heard = string.substring(with: range)
                // Already written the right way.
                guard heard != rule.write else { continue }

                // The sentence around the match, capped so a long unpunctuated dictation stays small.
                let ends = CharacterSet(charactersIn: ".?!\n")
                let before = string.rangeOfCharacter(
                    from: ends, options: .backwards, range: NSRange(location: 0, length: range.location))
                let after = string.rangeOfCharacter(
                    from: ends, range: NSRange(location: NSMaxRange(range), length: string.length - NSMaxRange(range)))
                var start = before.location == NSNotFound ? 0 : NSMaxRange(before)
                var end = after.location == NSNotFound ? string.length : NSMaxRange(after)
                start = max(start, range.location - 150)
                end = min(end, NSMaxRange(range) + 150)

                let head = string.substring(with: NSRange(location: start, length: range.location - start))
                let tail = string.substring(with: NSRange(location: NSMaxRange(range), length: end - NSMaxRange(range)))
                found.append(FitCandidate(
                    range: range, heard: heard, write: rule.write, note: rule.note,
                    sentence: (head + heard + tail).trimmingCharacters(in: .whitespacesAndNewlines),
                    replaced: (head + rule.write + tail).trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
        return found.sorted { $0.range.location < $1.range.location }
    }

    /// Makes the accepted replacements. `accepted` must come from `fitCandidates(in: text)`.
    static func replacing(_ accepted: [FitCandidate], in text: String) -> (text: String, changes: [FitChange]) {
        let result = NSMutableString(string: text.precomposedStringWithCanonicalMapping)
        let ordered = accepted.sorted { $0.range.location < $1.range.location }
        for candidate in ordered.reversed() { result.replaceCharacters(in: candidate.range, with: candidate.write) }

        var shift = 0
        let changes = ordered.map { candidate in
            let location = candidate.range.location + shift
            shift += (candidate.write as NSString).length - candidate.range.length
            let matches = occurrences(of: candidate.write, in: result as String)
            return FitChange(
                heard: candidate.heard, write: candidate.write,
                ordinal: matches.firstIndex { $0.location == location } ?? 0, total: matches.count)
        }
        return (result as String, changes)
    }

    /// `text` with the changes taken back, or nil if it can't be said which words were changed
    /// (cleanup removed or added one in the meantime).
    static func reverting(_ changes: [FitChange], in text: String) -> String? {
        var edits: [(range: NSRange, heard: String)] = []
        for (write, group) in Dictionary(grouping: changes, by: \.write) {
            let matches = occurrences(of: write, in: text)
            if let total = group.first?.total, matches.count == total {
                edits += group.filter { $0.ordinal < matches.count }.map { (matches[$0.ordinal], $0.heard) }
            } else if matches.count == group.count {
                edits += zip(matches, group).map { ($0, $1.heard) }
            } else {
                return nil
            }
        }
        let result = NSMutableString(string: text)
        for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
            result.replaceCharacters(in: edit.range, with: edit.heard)
        }
        return result as String
    }

    private static func occurrences(of word: String, in text: String) -> [NSRange] {
        guard let regex = makeRegex(for: word) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range)
    }
}

// MARK: - Engine biasing

public extension DictionaryCorrector {
    /// The phrases to hand the speech engine as context before it transcribes.
    ///
    /// Kept deliberately short. These models drift when given a long context list — on quiet
    /// or ambiguous audio they start inventing text from the vocabulary they were primed
    /// with, which is a far worse failure than the misspelling it was meant to fix.
    public static let biasLimit = 40

    /// - Returns: the correct spellings — `.term` words and the *write* side of corrections —
    ///   most recently useful first, capped at `biasLimit`.
    public static func biasPhrases(from entries: [DictionaryEntry]) -> [String] {
        var seen = Set<String>()
        var phrases: [String] = []

        for entry in entries where entry.isEnabled {
            let phrase = entry.write.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !phrase.isEmpty, seen.insert(phrase.lowercased()).inserted else { continue }
            phrases.append(phrase)
            if phrases.count == biasLimit { break }
        }

        return phrases
    }
}
