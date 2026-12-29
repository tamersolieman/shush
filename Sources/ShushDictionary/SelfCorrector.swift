import Foundation

/// Applies the spoken self-corrections that are safe to decide without a model:
/// "Monday, sorry, Tuesday" → "Tuesday".
///
/// Deliberately narrow. It only fires when a cue ("sorry", "no wait", "I mean") sits between two
/// things of the same kind (day, month, number or time), so a genuine apology is never touched.
/// Names and longer retractions are left to the cleanup model. English only.
public enum SelfCorrector {
    private static let cue = "(?:sorry(?:,?[ \\t]+sorry)*|\(noWait)|i[ \\t]+mean)"
    /// Speech engines often write "no wait" as "No, wait." or "No weight.".
    private static let noWait = "no[,.]?[ \\t]+(?:wait|weight)"
    /// Words that show the second item starts a new clause: "see you Monday, sorry, Tuesday is booked".
    private static let newClause =
        "(?![ \\t]+(?:is|was|are|were|i|we|you|will|would|can|cannot|does|doesn|isn|won|works)\\b)(?![’'])"

    private static let unit = "(?:one|two|three|four|five|six|seven|eight|nine)"
    private static let number =
        "(?:(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:[ -]\(unit))?"
        + "|zero|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|\(unit)"
        + "|\\d+(?:[.:,]\\d+)*)"

    private static let kinds = [
        "(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|today|tonight|tomorrow)",
        // "may" and "march" are ordinary words, so they count only when capitalised.
        "(?:january|february|april|june|july|august|september|october|november|december|(?-i:March|May))",
        "\(number)(?:[ \\t]*(?:a\\.m\\.|p\\.m\\.|am\\b|pm\\b|o'clock))?",
    ]

    private static let patterns: [NSRegularExpression] = kinds.flatMap { kind -> [String] in
        let old = "(?<![\\p{L}\\p{N}'’.:,])(\(kind))"
        let new = "(\(kind))(?![\\p{L}\\p{N}])"
        return [
            // Said in one breath: the sentence may carry on after the correction.
            "\(old)(?:[ \\t]*(?:,|—|–|-|…|\\.\\.\\.)[ \\t]*|[ \\t]+)\(cue)\\b[ \\t]*[,:]?[ \\t]*\(new)\(newClause)",
            // The engine put a full stop at the pause: only when the correction ends the sentence.
            "\(old)\\.[ \\t]+\(cue)\\b[ \\t]*[,:]?[ \\t]*\(new)(?=[ \\t]*(?:[.!?]|$))",
            // "no wait" is never an apology, so full stops on either side of it don't matter.
            "\(old)[ \\t]*[,.]?[ \\t]*\(noWait)\\b[ \\t]*[,.:]?[ \\t]*\(new)",
        ]
    }.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private static let timeSuffix = try? NSRegularExpression(
        pattern: "[ \\t]*(?:a\\.m\\.|p\\.m\\.|am|pm|o'clock)$", options: [.caseInsensitive])

    public static func apply(to text: String) -> (text: String, count: Int) {
        var result = text
        var count = 0
        // One replacement at a time, so "Monday, sorry, Tuesday, no wait, Friday" resolves fully.
        var changed = true
        while changed {
            changed = false
            for pattern in patterns {
                let range = NSRange(result.startIndex..., in: result)
                guard let match = pattern.firstMatch(in: result, range: range),
                    let whole = Range(match.range, in: result),
                    let oldRange = Range(match.range(at: 1), in: result),
                    let newRange = Range(match.range(at: 2), in: result)
                else { continue }

                var replacement = String(result[newRange])
                // "3 pm, sorry, 4" keeps the "pm".
                if let suffix = suffix(of: String(result[oldRange])), self.suffix(of: replacement) == nil {
                    replacement += suffix
                }
                result.replaceSubrange(whole, with: replacement)
                count += 1
                changed = true
                break
            }
        }
        return (result, count)
    }

    private static func suffix(of text: String) -> String? {
        guard let match = timeSuffix?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let range = Range(match.range, in: text)
        else { return nil }
        return String(text[range])
    }
}
