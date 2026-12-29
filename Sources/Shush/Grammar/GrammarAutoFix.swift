import Foundation

/// Fixes what Harper is sure about, without asking, before dictated text is typed.
///
/// Careful on purpose, since nobody reviews the change: only a mistake with exactly one
/// suggestion, and never a word with a capital letter (names, products) or one from the
/// dictionary. Anything slow or failing leaves the text as it was.
enum GrammarAutoFix {
    private static let timeout: Duration = .milliseconds(1500)

    static func apply(to text: String, protected words: [String]) async -> String {
        guard let client = HarperClient.shared, !text.isEmpty else { return text }

        let clock = ContinuousClock()
        let started = clock.now
        // Harper blocks its thread, so the check runs apart and is abandoned if it is late.
        let (stream, continuation) = AsyncStream<[GrammarFlag]?>.makeStream()
        Task.detached(priority: .userInitiated) {
            continuation.yield(try? client.check(text, accepting: words))
        }
        Task.detached {
            try? await Task.sleep(for: timeout)
            continuation.yield(nil)
        }
        var first = stream.makeAsyncIterator()
        guard let answer = await first.next(), let flags = answer else { return text }

        let (fixed, count) = applying(flags, to: text, protected: words)
        let ms = Int((clock.now - started) / .milliseconds(1))
        Log.speech.notice("grammar · \(count, privacy: .public) fix(es), \(ms, privacy: .public) ms")
        return fixed
    }

    /// The text with every safe fix made, and how many there were.
    static func applying(
        _ flags: [GrammarFlag], to text: String, protected words: [String]
    ) -> (String, Int) {
        let kept = Set(words.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
        var result = text
        var count = 0
        // From the end, so earlier ranges stay true.
        var limit = (text as NSString).length
        for flag in flags.sorted(by: { $0.range.location > $1.range.location }) {
            guard flag.fixes.count == 1, let fix = flag.fixes.first,
                  NSMaxRange(fix.range) <= limit,
                  !flag.text.contains(where: \.isUppercase),
                  !kept.contains(flag.text.lowercased())
            else { continue }
            result = GrammarFlag.applying(fix, to: result)
            limit = fix.range.location
            count += 1
        }
        return (result, count)
    }
}
