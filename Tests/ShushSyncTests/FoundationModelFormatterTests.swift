import Testing
@testable import Shush

@Suite("FoundationModelFormatter cleanup guard")
struct FoundationModelFormatterTests {
    @Test("accepts mid-sentence sorry self-correction")
    func acceptsMidSentenceSorryCorrection() {
        #expect(FoundationModelFormatter.isPlausibleCleanup(
            original: "send the report to ahmed sorry ali by tomorrow",
            cleaned: "Send the report to Ali by tomorrow."
        ))
    }

    @Test("accepts short sorry self-correction without failing length ratio")
    func acceptsShortSorryCorrection() {
        #expect(FoundationModelFormatter.isPlausibleCleanup(
            original: "tuesday sorry wednesday",
            cleaned: "Wednesday."
        ))
    }

    @Test("accepts genuine apology with sorry preserved")
    func acceptsGenuineApology() {
        #expect(FoundationModelFormatter.isPlausibleCleanup(
            original: "im sorry i missed your call",
            cleaned: "I'm sorry I missed your call.",
            polish: true
        ))
    }

    @Test("accepts a short apology without failing length ratio")
    func acceptsShortApology() {
        #expect(FoundationModelFormatter.isPlausibleCleanup(
            original: "im sorry i missed your call",
            cleaned: "I'm sorry I missed your call."
        ))
    }

    @Test("treats a number word and its digit as the same word")
    func acceptsDigitForNumberWord() {
        #expect(FoundationModelFormatter.isPlausibleCleanup(
            original: "we need six testers",
            cleaned: "We need 6 testers."
        ))
    }

    @Test("rejects a cleanup that drops 'I think'")
    func rejectsDroppedHedge() {
        #expect(!FoundationModelFormatter.isPlausibleCleanup(
            original: "um so i think we should you know test it again",
            cleaned: "We should test it again."
        ))
        #expect(FoundationModelFormatter.isPlausibleCleanup(
            original: "um so i think we should you know test it again",
            cleaned: "So I think we should test it again."
        ))
    }

    @Test("rejects invented content words")
    func rejectsInventedWords() {
        #expect(!FoundationModelFormatter.isPlausibleCleanup(
            original: "what is the capital of france",
            cleaned: "The capital of France is Paris."
        ))
    }

    @Test("accepts heavy filler and pause-comma cleanup with polish")
    func acceptsPauseCommaAndFluffRephrasing() {
        #expect(FoundationModelFormatter.isPlausibleCleanup(
            original: "also, when i, say silent, something silent, you put, um, commas, which make the whole sentences are not understandable",
            cleaned: "Also, when I say something silent, you put commas that make the whole sentences not understandable.",
            polish: true
        ))
    }
}

@Suite("RuleBasedFormatter fallback cleanup")
struct RuleBasedFormatterTests {
    @Test("strips fillers and orphan commas")
    func stripsFillersAndOrphanCommas() async {
        let formatter = RuleBasedFormatter(removeFillerWords: true)
        let result = await formatter.format("um, so, uh, when i pause, , you put commas , .")
        #expect(result == "So, when i pause, you put commas.")
    }

    @Test("preserves sorry phrases without rewriting")
    func preservesSorryPhrases() async {
        let formatter = RuleBasedFormatter(removeFillerWords: true)
        let result = await formatter.format("he said sorry again")
        #expect(result == "He said sorry again.")
    }

    @Test("preserves genuine sorry apology")
    func preservesGenuineApology() async {
        let formatter = RuleBasedFormatter(removeFillerWords: true)
        let result = await formatter.format("i'm sorry i missed your call")
        #expect(result == "I'm sorry i missed your call.")
    }
}
