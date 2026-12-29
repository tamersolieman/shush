import Foundation

/// A transcript split into words, so a run of them can be picked and replaced.
public struct TranscriptWords: Sendable {
    public let text: String
    /// Each word without the punctuation around it.
    public let words: [String]
    private let ranges: [Range<String.Index>]

    public init(_ text: String) {
        self.text = text
        var ranges: [Range<String.Index>] = []
        for token in text.split(whereSeparator: \.isWhitespace) {
            guard let first = token.firstIndex(where: { $0.isLetter || $0.isNumber }),
                let last = token.lastIndex(where: { $0.isLetter || $0.isNumber })
            else { continue }
            ranges.append(first..<token.index(after: last))
        }
        self.ranges = ranges
        words = ranges.map { String(text[$0]) }
    }

    /// The selection after clicking word `index`: a first click picks it, a click elsewhere
    /// stretches the selection to it, and a click inside the selection starts again there.
    public static func selection(_ current: ClosedRange<Int>?, clicking index: Int) -> ClosedRange<Int>? {
        guard let current else { return index...index }
        if current == index...index { return nil }
        if current.contains(index) { return index...index }
        return min(current.lowerBound, index)...max(current.upperBound, index)
    }

    /// What was heard: the picked words, without punctuation.
    public func phrase(_ selection: ClosedRange<Int>) -> String {
        words[selection].joined(separator: " ")
    }

    /// The transcript with the picked words replaced. Punctuation around them stays.
    public func replacing(_ selection: ClosedRange<Int>, with replacement: String) -> String {
        var result = text
        result.replaceSubrange(
            ranges[selection.lowerBound].lowerBound..<ranges[selection.upperBound].upperBound,
            with: replacement)
        return result
    }
}
