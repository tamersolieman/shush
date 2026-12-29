import Testing

@testable import ShushDictionary

struct SelfCorrectorTests {
    @Test(arguments: [
        ("Let's meet on Monday, sorry, Tuesday.", "Let's meet on Tuesday."),
        ("The call is at three, sorry, four.", "The call is at four."),
        ("We need five, no wait, six testers.", "We need six testers."),
        ("The release is in March, I mean April.", "The release is in April."),
        ("let's meet monday sorry tuesday at noon", "let's meet tuesday at noon"),
        ("Meet on Monday. Sorry, Tuesday.", "Meet on Tuesday."),
        ("Monday, sorry, Tuesday, no wait, Friday", "Friday"),
        ("Call me at 3 pm, sorry, 4.", "Call me at 4 pm."),
        ("We have twenty five, sorry, twenty six seats.", "We have twenty six seats."),
        // As the speech engine actually wrote them.
        ("We need the five. No weight. 6 Testers.", "We need the 6 Testers."),
        ("The call is at three. Sorry, sorry, four.", "The call is at four."),
        ("We need five. No, wait. Six testers.", "We need Six testers."),
    ])
    func corrects(input: String, expected: String) {
        #expect(SelfCorrector.apply(to: input).text == expected)
    }

    @Test(arguments: [
        "I'm sorry I missed your call.",
        "Sorry, Tuesday does not work.",
        "See you Monday, sorry, Tuesday is booked.",
        "See you Monday. Sorry, Tuesday I am away.",
        "Send the report to Ahmed, sorry, Ali.",
        "I finished it on Monday, sorry for the delay.",
        "There were five. I mean it.",
        "You may sorry march in.",
        "It has no weight.",
    ])
    func leavesAlone(input: String) {
        #expect(SelfCorrector.apply(to: input).text == input)
    }
}
