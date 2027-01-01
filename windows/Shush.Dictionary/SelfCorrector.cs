using System.Text.RegularExpressions;

namespace Shush.Dictionary;

/// <summary>
/// Applies the spoken self-corrections that are safe to decide without a model:
/// "Monday, sorry, Tuesday" → "Tuesday". Mirrors <c>SelfCorrector.swift</c>.
///
/// Deliberately narrow. A cue ("sorry", "no wait", "I mean", "actually") only counts when what
/// follows it visibly repeats the shape of what came before, so a genuine apology is never
/// touched. Arabic follows the same idea after "قصدي", "لأ" or "آسف".
/// </summary>
public static class SelfCorrector
{
    /// Speech engines often write "no wait" as "No, wait." or "No weight.".
    private static readonly string NoWait =
        "no[,.]?[ \\t]+(?:wait|weight)";

    private static readonly string Apology =
        $"(?:no,?[ \\t]+)?sorry|{NoWait}|i[ \\t]+mean";

    /// "actually" is an ordinary word, so it is a cue only after a pause.
    private static readonly string AnyWord =
        $"(?:{Apology}|actually)";

    private static readonly string Pause =
        "(?:,|—|–|-|…|\\.\\.\\.)";

    /// The cue itself, repeats ("sorry, I mean") and any filler that follows it.
    private static readonly string CueTail =
        $"(?:,?[ \\t]+{AnyWord})*\\b[ \\t]*[,.:]?[ \\t]*(?:(?:um|uh|erm)\\b[ \\t]*,?[ \\t]*)*";

    /// Said in one breath, with or without commas.
    private static readonly string Inline =
        $"(?:[ \\t]*{Pause}[ \\t]*(?:{AnyWord})|[ \\t]+(?:{Apology})){CueTail}";

    /// Also across a full stop the engine put at the pause. Only for patterns with a second anchor.
    private static readonly string AnyBreak =
        $"(?:[ \\t]*(?:{Pause}|\\.)[ \\t]*(?:{AnyWord})|[ \\t]+(?:{Apology})){CueTail}";

    /// Words that show the second item starts a new clause: "see you Monday, sorry, Tuesday is booked".
    private static readonly string NewClause =
        "(?![ \\t]+(?:is|was|are|were|i|we|you|will|would|can|cannot|does|doesn|isn|won|works)\\b)(?![’'])";

    /// The correction ends here: punctuation, the end, or a word that only adds when or where.
    private static readonly string ClauseEnd =
        "(?=[ \\t]*(?:[.,!?;:]|$)|[ \\t]+(?:by|on|at|before|after|today|tonight|tomorrow|morning|afternoon|evening|instead|please)\\b)";

    private static readonly string SentenceEnd =
        "(?=(?:[ \\t]+(?:morning|afternoon|evening|night))?[ \\t]*(?:[.!?]|$))";

    private static readonly string Unit =
        "(?:one|two|three|four|five|six|seven|eight|nine)";

    private static readonly string Unitth =
        "(?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth)";

    private static readonly string Tens =
        "(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)";

    private static readonly string Simple =
        $"(?:{Tens}(?:[ -](?:{Unitth}|{Unit}))?"
        + $"|zero|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|{Unit}"
        + "|tenth|eleventh|twelfth|thirteenth|fourteenth|fifteenth|sixteenth|seventeenth|eighteenth|nineteenth"
        + $"|twentieth|thirtieth|{Unitth}"
        + "|\\$?\\d+(?:[.:,]\\d+)*(?:st|nd|rd|th|%)?)";

    /// "two hundred and fifty", "four thirty".
    private static readonly string Number =
        $"{Simple}(?:[ -](?:hundred|thousand|million)(?:[ -](?:and[ -])?{Simple})?)*"
        + "(?:[ -](?:fifteen|thirty|forty[ -]five))?"
        + "(?:[ \\t]*(?:a\\.m\\.|p\\.m\\.|am\\b|pm\\b|o'clock|percent\\b))?";

    private static readonly string Weekday =
        "(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)";

    // "may" and "march" are ordinary words, so they count only when capitalised.
    private static readonly string Month =
        "(?:january|february|april|june|july|august|september|october|november|december|(?-i:March|May))";

    private static readonly string Preposition =
        "(on|at|in|by|to|from|for|until|till|around|with)";

    private static readonly string Determiner =
        "(the|a|an|my|our|your|their|his|her|this|that|next|last)";

    private static readonly string Word =
        "[\\p{L}\\p{N}][\\p{L}\\p{N}'’-]*";

    private static readonly string Capitalised =
        "(?-i:\\p{Lu}[\\p{L}'’-]+)";

    private static readonly string NotBefore =
        "(?<![\\p{L}\\p{N}'’.:,$])";

    private static readonly string NotAfter =
        "(?![\\p{L}\\p{N}])";

    // "قصدي" says it is a correction. "لأ" and "آسف" are everyday words ("ولا لأ"), so they
    // count only after a pause, and only when no new clause follows.
    private static readonly string ArabicMeaning =
        "(?:قصدي|أقصد|اقصد)";

    private static readonly string ArabicNo =
        "(?:لأ|لا|آسف|اسف|معلش)";

    private static readonly string ArabicPause =
        "(?:،|,|…|\\.\\.\\.|\\.|—|–)";

    private static readonly string ArabicCueTail =
        "(?![\\p{L}])[ \\t]*[،,:]?[ \\t]*";

    private static readonly string ArabicMeaningCue =
        $"(?:[ \\t]*{ArabicPause}[ \\t]*(?:{ArabicNo}[،,]?[ \\t]+)*"
        + $"|[ \\t]+(?:{ArabicNo}[،,]?[ \\t]+)?){ArabicMeaning}{ArabicCueTail}";

    private static readonly string ArabicNoCue =
        $"[ \\t]*{ArabicPause}[ \\t]*(?:{ArabicNo}[،,]?[ \\t]+)*{ArabicNo}{ArabicCueTail}";

    private static readonly string ArabicCount =
        "(?:واحدة|واحد|اتنين|[اإ]ثنين|تلاتة|ثلاثة|[أا]ربعة|خمسة|ستة|سبعة|تمانية|ثمانية|تسعة|عشرة"
        + "|حداشر|اتناشر|تلتاشر|[أا]ربعتاشر|خمستاشر|ستاشر|سبعتاشر|تمنتاشر|تسعتاشر"
        + "|عشرين|تلاتين|ثلاثين|[أا]ربعين|خمسين|ستين|سبعين|تمانين|ثمانين|تسعين"
        + "|مية|مئة|مائة|ميتين|مئتين|(?:تلت|ثلاث|ربع|[أا]ربع|خمس|ست|سبع|تمن|ثمان|تسع)(?:مية|مئة|مائة)"
        + "|[أا]لفين|[أا]لف|مليونين|مليون|مليار)";

    /// "تلات" and the like are counted only in front of thousands: "تلات آلاف".
    private static readonly string ArabicThousands =
        "(?:تلات|ثلاث|[أا]ربع|خمس|ست|سبع|تمن|ثمان|ثماني|تسع|عشر)[ \\t]+(?:[آا]لاف|تلاف)";

    /// "خمسين ألف" is one amount. Matching only part of it would leave the rest behind.
    private static readonly string ArabicAmount =
        $"(?:{ArabicThousands}|(?:\\d+(?:[.:,٫٬]\\d+)*[%٪]?|{ArabicCount})"
        + "(?:[ \\t]+(?:[أا]لف|[آا]لاف|تلاف|مليون|ملايين|مليار))?)";

    private static readonly string ArabicDayPart =
        "(?:الصبح|الضهر|الظهر|العصر|المغرب|بالليل|بليل|الفجر|صباح[اً]+|مساءً?)";

    private static readonly string ArabicNumber =
        $"{ArabicAmount}(?:[ \\t]+و{ArabicAmount})*"
        + $"(?:[ \\t]+(?:ونصف|ونص|وربع|وتلت|وثلث|[إا]لا (?:ربع|تلت|ثلث)))?(?:[ \\t]+{ArabicDayPart})?";

    private static readonly string ArabicDay =
        "(?:الحد|الأحد|الاتنين|الإثنين|الاثنين|التلات|الثلاثاء|الأربعاء|الأربع|الخميس|الجمعة|السبت"
        + "|بعد بكرة|بكرة|النهاردة|النهارده)";

    private static readonly string ArabicHead =
        "(الساعة|يوم|رقم|على|في|مع|من|إلى|الى|لحد)";

    /// Words that show the second item starts a new clause: "الاتنين، آسف التلات عندي دكتور".
    private static readonly string ArabicNewClause =
        $"(?![ \\t]+(?:(?:{ArabicDayPart}|الجاي|الجاية)[ \\t]+)?"
        + "(?:مش|مو|ما|لا|لن|لم|ليس|م\\p{L}{2,}ش|عند(?:ي|نا|ه|ها|هم|ك|كم)|[أا]نا|[إا]حنا|[إا]نت|هو|هي|هم"
        + "|كان|كانت|هيكون|هتكون|هكون|محجوزة?|مشغولة?|مشغولين|فاضي|فيه|في[ \\t]+(?:اجتماع|مشكلة)|زحمة|[إا]جازة"
        + "|صعب|كتير|كفاية|ينفع|هينفع|مناسب)(?![\\p{L}]))";

    /// The new item, taken whole.
    private static string Whole(string kind) => $@"(?<new>(?>(?:{kind}){NotAfter}))";

    private static readonly string[] Kinds =
    [
        $"(?:(?:next|this|last)[ \\t]+{Weekday}|{Weekday}|today|tonight|tomorrow)",
        $"{Month}(?:[ \\t]+(?:the[ \\t]+)?{Number})?",
        Number,
    ];

    /// <summary>
    /// Each pattern captures what is taken back as "old". Everything from there to the end of
    /// the match is replaced by "new".
    /// </summary>
    private static readonly Regex[] Patterns = Compile(
    [
        .. Kinds.Select(kind =>
            $"\\b{Preposition}[ \\t]+(?<old>{kind}){AnyBreak}\\1[ \\t]+{Whole(kind)}{NewClause}"),
        $"\\b{Preposition}[ \\t]+(?<old>{Capitalised}){AnyBreak}\\1[ \\t]+(?<new>{Capitalised}){ClauseEnd}",
        // "12 open tickets. Sorry, 15 open tickets".
        $"{NotBefore}(?<old>{Number})(?<tail>(?:[ \\t]+{Word}){{1,3}}){AnyBreak}(?<new>{Number}\\k<tail>){NotAfter}{NewClause}",
        // "the marketing team, sorry, the engineering team". The determiner is group 1.
        $"\\b(?<old>{Determiner}(?:[ \\t]+{Word}){{1,2}}?[ \\t]+(?<head>{Word})){AnyBreak}"
            + $"(?<new>\\1(?:[ \\t]+{Word}){{1,2}}?[ \\t]+\\k<head>){ClauseEnd}",
        .. Kinds.SelectMany(kind => new[]
        {
            // Said in one breath: the sentence may carry on after the correction.
            $"{NotBefore}(?<old>{kind}){Inline}{Whole(kind)}{NewClause}",
            // The engine put a full stop at the pause: only when the correction ends the sentence.
            $"{NotBefore}(?<old>{kind})\\.[ \\t]+{AnyWord}{CueTail}{Whole(kind)}{SentenceEnd}",
            // "no wait" is never an apology, so full stops on either side of it don't matter.
            $"{NotBefore}(?<old>{kind})[ \\t]*[,.]?[ \\t]*{NoWait}\\b[ \\t]*[,.:]?[ \\t]*{Whole(kind)}",
        }),
    ]);

    private static readonly Regex[] ArabicPatterns = Compile(
    [
        .. new[] { ArabicNumber, ArabicDay }.SelectMany(kind =>
            new[] { (Cue: ArabicMeaningCue, Guard: ""), (Cue: ArabicNoCue, Guard: ArabicNewClause) }.SelectMany(c => new[]
            {
                $"(?<![\\p{{L}}\\p{{N}}]){ArabicHead}[ \\t]+(?<old>{kind}){c.Cue}\\1[ \\t]+{Whole(kind)}{c.Guard}",
                $"(?<![\\p{{L}}\\p{{N}}.:,])(?<old>{kind}){c.Cue}{Whole(kind)}{c.Guard}",
            })),
    ]);

    private static readonly Regex TimeSuffix = new(
        $"(?:[ \\t]*(?:a\\.m\\.|p\\.m\\.|am|pm|o'clock)|[ \\t]+{ArabicDayPart})$", RegexOptions.IgnoreCase);

    /// <summary>
    /// "Ahmed, sorry, Ali" for names from the dictionary. Without a comma between them, a word
    /// like "to" or "ask" has to show the first name was part of the sentence, not thanked.
    /// </summary>
    private static Regex[] NamePatterns(IReadOnlyList<string> names)
    {
        var known = names.Where(n => n.Length > 0 && char.IsUpper(n[0])).ToList();
        if (known.Count < 2) return [];
        var name = "(?-i:" + string.Join('|', known.OrderByDescending(n => n.Length).Select(Regex.Escape)) + ")";
        var next = $"(?<new>{name}){NotAfter}{ClauseEnd}";
        return Compile(
        [
            $"{NotBefore}(?<old>{name}){Inline}{next}",
            $"\\b(?:to|with|for|from|and|ask|tell|cc|call|email|message|ping)[ \\t]+(?<old>{name}){AnyBreak}{next}",
        ]);
    }

    private static Regex[] Compile(string[] patterns) =>
        patterns.Select(p => new Regex(p, RegexOptions.IgnoreCase, TimeSpan.FromSeconds(1))).ToArray();

    public static (string Text, int Count) Apply(string text, IReadOnlyList<string>? names = null)
    {
        Regex[] all = [.. Patterns, .. ArabicPatterns, .. NamePatterns(names ?? [])];
        var result = text;
        var count = 0;
        // One replacement at a time, so "Monday, sorry, Tuesday, no wait, Friday" resolves fully.
        bool changed;
        do
        {
            changed = false;
            foreach (var pattern in all)
            {
                var match = pattern.Match(result);
                if (!match.Success) continue;
                var old = match.Groups["old"];
                var replacement = match.Groups["new"].Value;
                // "3 pm, sorry, 4" keeps the "pm", and "3 العصر، قصدي 4" the "العصر".
                var suffix = TimeSuffix.Match(old.Value);
                if (suffix.Success && !TimeSuffix.IsMatch(replacement)) replacement += suffix.Value;
                result = result[..old.Index] + replacement + result[(match.Index + match.Length)..];
                count++;
                changed = true;
                break;
            }
        } while (changed);
        return (result, count);
    }
}
