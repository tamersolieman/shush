import Foundation

/// Applies the spoken self-corrections that are safe to decide without a model:
/// "Monday, sorry, Tuesday" → "Tuesday".
///
/// Deliberately narrow. A cue ("sorry", "no wait", "I mean", "actually") only counts when what follows
/// it visibly repeats the shape of what came before, so a genuine apology is never touched:
/// - the same kind of thing: a day, date, number or time ("three, sorry, four");
/// - the same opening word: "at three, sorry, at 4:30", "to Ahmed, sorry, to Ali";
/// - the same ending: "12 open tickets, sorry, 15 open tickets", "the marketing team, sorry, the sales team";
/// - two names the user has in their dictionary: "Ahmed, sorry, Ali".
/// Longer retractions are left to the cleanup model.
///
/// Arabic follows the same idea with fewer shapes: a time, number or day said again after "قصدي",
/// "لأ" or "آسف", optionally with the same opening word ("الساعة 3، قصدي الساعة 4").
public enum SelfCorrector {
    /// Speech engines often write "no wait" as "No, wait." or "No weight.".
    private static let noWait = "no[,.]?[ \\t]+(?:wait|weight)"
    private static let apology = "(?:no,?[ \\t]+)?sorry|\(noWait)|i[ \\t]+mean"
    /// "actually" is an ordinary word, so it is a cue only after a pause.
    private static let anyWord = "(?:\(apology)|actually)"
    private static let pause = "(?:,|—|–|-|…|\\.\\.\\.)"
    /// The cue itself, repeats ("sorry, I mean") and any filler that follows it.
    private static let cueTail = "(?:,?[ \\t]+\(anyWord))*\\b[ \\t]*[,.:]?[ \\t]*(?:(?:um|uh|erm)\\b[ \\t]*,?[ \\t]*)*"

    /// Said in one breath, with or without commas.
    private static let inline =
        "(?:[ \\t]*\(pause)[ \\t]*(?:\(anyWord))|[ \\t]+(?:\(apology)))\(cueTail)"
    /// Also across a full stop the engine put at the pause. Only for patterns with a second anchor.
    private static let anyBreak =
        "(?:[ \\t]*(?:\(pause)|\\.)[ \\t]*(?:\(anyWord))|[ \\t]+(?:\(apology)))\(cueTail)"

    /// Words that show the second item starts a new clause: "see you Monday, sorry, Tuesday is booked".
    private static let newClause =
        "(?![ \\t]+(?:is|was|are|were|i|we|you|will|would|can|cannot|does|doesn|isn|won|works)\\b)(?![’'])"
    /// The correction ends here: punctuation, the end, or a word that only adds when or where.
    private static let clauseEnd =
        "(?=[ \\t]*(?:[.,!?;:]|$)|[ \\t]+(?:by|on|at|before|after|today|tonight|tomorrow|morning|afternoon|evening|instead|please)\\b)"
    private static let sentenceEnd = "(?=(?:[ \\t]+(?:morning|afternoon|evening|night))?[ \\t]*(?:[.!?]|$))"

    private static let unit = "(?:one|two|three|four|five|six|seven|eight|nine)"
    private static let unitth = "(?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth)"
    private static let tens = "(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)"
    private static let simple =
        "(?:\(tens)(?:[ -](?:\(unitth)|\(unit)))?"
        + "|zero|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|\(unit)"
        + "|tenth|eleventh|twelfth|thirteenth|fourteenth|fifteenth|sixteenth|seventeenth|eighteenth|nineteenth"
        + "|twentieth|thirtieth|\(unitth)"
        + "|\\$?\\d+(?:[.:,]\\d+)*(?:st|nd|rd|th|%)?)"
    /// "two hundred and fifty", "four thirty".
    private static let number =
        "\(simple)(?:[ -](?:hundred|thousand|million)(?:[ -](?:and[ -])?\(simple))?)*"
        + "(?:[ -](?:fifteen|thirty|forty[ -]five))?"
        + "(?:[ \\t]*(?:a\\.m\\.|p\\.m\\.|am\\b|pm\\b|o'clock|percent\\b))?"

    private static let weekday = "(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)"
    // "may" and "march" are ordinary words, so they count only when capitalised.
    private static let month =
        "(?:january|february|april|june|july|august|september|october|november|december|(?-i:March|May))"

    private static let kinds = [
        "(?:(?:next|this|last)[ \\t]+\(weekday)|\(weekday)|today|tonight|tomorrow)",
        "\(month)(?:[ \\t]+(?:the[ \\t]+)?\(number))?",
        number,
    ]

    private static let preposition = "(on|at|in|by|to|from|for|until|till|around|with)"
    private static let determiner = "(the|a|an|my|our|your|their|his|her|this|that|next|last)"
    private static let word = "[\\p{L}\\p{N}][\\p{L}\\p{N}'’-]*"
    private static let capitalised = "(?-i:\\p{Lu}[\\p{L}'’-]+)"
    private static let notBefore = "(?<![\\p{L}\\p{N}'’.:,$])"
    private static let notAfter = "(?![\\p{L}\\p{N}])"

    /// The new item, taken whole: a check after it can't be met by giving back its last words
    /// ("four thirty is booked" read as "four").
    private static func whole(_ kind: String) -> String { "(?<new>(?>(?:\(kind))\(notAfter)))" }

    /// Each pattern captures what is taken back as "old". Everything from there to the end of the
    /// match is replaced by "new".
    private static let patterns: [NSRegularExpression] = compile(
        // "at three. Sorry, at 4:30", "to Ahmed, sorry, to Ali".
        kinds.map { kind in
            "\\b\(preposition)[ \\t]+(?<old>\(kind))\(anyBreak)\\1[ \\t]+\(whole(kind))\(newClause)"
        }
            + [
                "\\b\(preposition)[ \\t]+(?<old>\(capitalised))\(anyBreak)\\1[ \\t]+(?<new>\(capitalised))\(clauseEnd)",
                // "12 open tickets. Sorry, 15 open tickets".
                "\(notBefore)(?<old>\(number))(?<tail>(?:[ \\t]+\(word)){1,3})\(anyBreak)(?<new>\(number)\\k<tail>)\(notAfter)\(newClause)",
                // "the marketing team, sorry, the engineering team".
                "\\b(?<old>\(determiner)(?:[ \\t]+\(word)){1,2}?[ \\t]+(?<head>\(word)))\(anyBreak)"
                    + "(?<new>\\2(?:[ \\t]+\(word)){1,2}?[ \\t]+\\k<head>)\(clauseEnd)",
            ]
            + kinds.flatMap { kind -> [String] in
                let old = "\(notBefore)(?<old>\(kind))"
                let new = whole(kind)
                return [
                    // Said in one breath: the sentence may carry on after the correction.
                    "\(old)\(inline)\(new)\(newClause)",
                    // The engine put a full stop at the pause: only when the correction ends the sentence.
                    "\(old)\\.[ \\t]+\(anyWord)\(cueTail)\(new)\(sentenceEnd)",
                    // "no wait" is never an apology, so full stops on either side of it don't matter.
                    "\(old)[ \\t]*[,.]?[ \\t]*\(noWait)\\b[ \\t]*[,.:]?[ \\t]*\(new)",
                ]
            })

    // "قصدي" says it is a correction. "لأ" and "آسف" are everyday words ("ولا لأ"), so they
    // count only after a pause, and only when no new clause follows.
    private static let arabicMeaning = "(?:قصدي|أقصد|اقصد)"
    private static let arabicNo = "(?:لأ|لا|آسف|اسف|معلش)"
    private static let arabicPause = "(?:،|,|…|\\.\\.\\.|\\.|—|–)"
    private static let arabicCueTail = "(?![\\p{L}])[ \\t]*[،,:]?[ \\t]*"
    private static let arabicMeaningCue =
        "(?:[ \\t]*\(arabicPause)[ \\t]*(?:\(arabicNo)[،,]?[ \\t]+)*"
        + "|[ \\t]+(?:\(arabicNo)[،,]?[ \\t]+)?)\(arabicMeaning)\(arabicCueTail)"
    private static let arabicNoCue =
        "[ \\t]*\(arabicPause)[ \\t]*(?:\(arabicNo)[،,]?[ \\t]+)*\(arabicNo)\(arabicCueTail)"

    private static let arabicCount =
        "(?:واحدة|واحد|اتنين|[اإ]ثنين|تلاتة|ثلاثة|[أا]ربعة|خمسة|ستة|سبعة|تمانية|ثمانية|تسعة|عشرة"
        + "|حداشر|اتناشر|تلتاشر|[أا]ربعتاشر|خمستاشر|ستاشر|سبعتاشر|تمنتاشر|تسعتاشر"
        + "|عشرين|تلاتين|ثلاثين|[أا]ربعين|خمسين|ستين|سبعين|تمانين|ثمانين|تسعين"
        + "|مية|مئة|مائة|ميتين|مئتين|(?:تلت|ثلاث|ربع|[أا]ربع|خمس|ست|سبع|تمن|ثمان|تسع)(?:مية|مئة|مائة)"
        + "|[أا]لفين|[أا]لف|مليونين|مليون|مليار)"
    /// "تلات" and the like are counted only in front of thousands: "تلات آلاف".
    private static let arabicThousands =
        "(?:تلات|ثلاث|[أا]ربع|خمس|ست|سبع|تمن|ثمان|ثماني|تسع|عشر)[ \\t]+(?:[آا]لاف|تلاف)"
    /// "خمسين ألف" is one amount. Matching only part of it would leave the rest behind.
    private static let arabicAmount =
        "(?:\(arabicThousands)|(?:\\d+(?:[.:,٫٬]\\d+)*[%٪]?|\(arabicCount))"
        + "(?:[ \\t]+(?:[أا]لف|[آا]لاف|تلاف|مليون|ملايين|مليار))?)"
    private static let arabicDayPart =
        "(?:الصبح|الضهر|الظهر|العصر|المغرب|بالليل|بليل|الفجر|صباح[اً]+|مساءً?)"
    private static let arabicNumber =
        "\(arabicAmount)(?:[ \\t]+و\(arabicAmount))*"
        + "(?:[ \\t]+(?:ونصف|ونص|وربع|وتلت|وثلث|[إا]لا (?:ربع|تلت|ثلث)))?(?:[ \\t]+\(arabicDayPart))?"
    private static let arabicDay =
        "(?:الحد|الأحد|الاتنين|الإثنين|الاثنين|التلات|الثلاثاء|الأربعاء|الأربع|الخميس|الجمعة|السبت"
        + "|بعد بكرة|بكرة|النهاردة|النهارده)"
    private static let arabicHead = "(الساعة|يوم|رقم|على|في|مع|من|إلى|الى|لحد)"

    /// Words that show the second item starts a new clause: "الاتنين، آسف التلات عندي دكتور".
    private static let arabicNewClause =
        "(?![ \\t]+(?:(?:\(arabicDayPart)|الجاي|الجاية)[ \\t]+)?"
        + "(?:مش|مو|ما|لا|لن|لم|ليس|م\\p{L}{2,}ش|عند(?:ي|نا|ه|ها|هم|ك|كم)|[أا]نا|[إا]حنا|[إا]نت|هو|هي|هم"
        + "|كان|كانت|هيكون|هتكون|هكون|محجوزة?|مشغولة?|مشغولين|فاضي|فيه|في[ \\t]+(?:اجتماع|مشكلة)|زحمة|[إا]جازة"
        + "|صعب|كتير|كفاية|ينفع|هينفع|مناسب)(?![\\p{L}]))"

    private static let arabicPatterns: [NSRegularExpression] = compile(
        [arabicNumber, arabicDay].flatMap { kind in
            [(arabicMeaningCue, ""), (arabicNoCue, arabicNewClause)].flatMap { cue, guardAfter in
                [
                    "(?<![\\p{L}\\p{N}])\(arabicHead)[ \\t]+(?<old>\(kind))\(cue)\\1[ \\t]+\(whole(kind))\(guardAfter)",
                    "(?<![\\p{L}\\p{N}.:,])(?<old>\(kind))\(cue)\(whole(kind))\(guardAfter)",
                ]
            }
        })

    /// "Ahmed, sorry, Ali" for names from the dictionary. Without a comma between them, a word
    /// like "to" or "ask" has to show the first name was part of the sentence, not thanked.
    private static func namePatterns(_ names: [String]) -> [NSRegularExpression] {
        let known = names.filter { $0.first?.isUppercase == true }
        guard known.count > 1 else { return [] }
        let name = "(?-i:" + known.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")"
        let new = "(?<new>\(name))\(notAfter)\(clauseEnd)"
        return compile([
            "\(notBefore)(?<old>\(name))\(inline)\(new)",
            "\\b(?:to|with|for|from|and|ask|tell|cc|call|email|message|ping)[ \\t]+(?<old>\(name))\(anyBreak)\(new)",
        ])
    }

    private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }

    private static let timeSuffix = try? NSRegularExpression(
        pattern: "(?:[ \\t]*(?:a\\.m\\.|p\\.m\\.|am|pm|o'clock)|[ \\t]+\(arabicDayPart))$", options: [.caseInsensitive])

    public static func apply(to text: String, names: [String] = []) -> (text: String, count: Int) {
        let all = patterns + arabicPatterns + namePatterns(names)
        var result = text
        var count = 0
        // One replacement at a time, so "Monday, sorry, Tuesday, no wait, Friday" resolves fully.
        var changed = true
        while changed {
            changed = false
            for pattern in all {
                let range = NSRange(result.startIndex..., in: result)
                guard let match = pattern.firstMatch(in: result, range: range),
                    let whole = Range(match.range, in: result),
                    let oldRange = Range(match.range(withName: "old"), in: result),
                    let newRange = Range(match.range(withName: "new"), in: result)
                else { continue }

                var replacement = String(result[newRange])
                // "3 pm, sorry, 4" keeps the "pm", and "3 العصر، قصدي 4" the "العصر".
                if let suffix = suffix(of: String(result[oldRange])), self.suffix(of: replacement) == nil {
                    replacement += suffix
                }
                result.replaceSubrange(oldRange.lowerBound..<whole.upperBound, with: replacement)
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
