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
        // From the test recordings.
        ("The demo for Mozn is on March twenty fifth, sorry, March twenty sixth.",
         "The demo for Mozn is on March twenty sixth."),
        ("The demo Formosan is on March 25th. Sorry, March 26.", "The demo Formosan is on March 26."),
        ("The meeting is at three. Sorry, at 430.", "The meeting is at 430."),
        ("The meeting is at three, sorry, at four thirty.", "The meeting is at four thirty."),
        ("We have 12 open tickets. Sorry, 15 open tickets and this is sprint.",
         "We have 15 open tickets and this is sprint."),
        ("Review it on Sunday, sorry, on Monday morning.", "Review it on Monday morning."),
        ("Move it to Tuesday. Sorry, Wednesday.", "Move it to Wednesday."),
        // Same opening or ending.
        ("Send it to Ahmed, sorry, to Ali.", "Send it to Ali."),
        ("Send it to the marketing team, sorry, the engineering team by Friday.",
         "Send it to the engineering team by Friday."),
        ("It costs two hundred, actually three hundred.", "It costs three hundred."),
        ("Meet next Monday, sorry, next Tuesday.", "Meet next Tuesday."),
        ("Let's meet on Monday, sorry, uh, Tuesday.", "Let's meet on Tuesday."),
        ("Ship it in March, sorry, I mean April.", "Ship it in April."),
    ])
    func corrects(input: String, expected: String) {
        #expect(SelfCorrector.apply(to: input).text == expected)
    }

    @Test(arguments: [
        "I'm sorry I missed your call.",
        "Sorry, Tuesday does not work.",
        "See you Monday, sorry, Tuesday is booked.",
        "See you at three, sorry, at four thirty is booked.",
        "See you Monday. Sorry, Tuesday I am away.",
        "Send the report to Ahmed, sorry, Ali.",
        "I finished it on Monday, sorry for the delay.",
        "There were five. I mean it.",
        "You may sorry march in.",
        "It has no weight.",
        "I'm sorry I missed your call, can we talk tomorrow morning?",
        "I can't make it to London, sorry, Ali.",
        "I was late on Monday. Sorry, on Tuesday I was away.",
        "I have two and actually four would be better.",
        "I love the new design. Sorry, the old one was better.",
        "We talked for an hour. Sorry for the long message.",
        "Thank you for your time today, sorry again.",
    ])
    func leavesAlone(input: String) {
        #expect(SelfCorrector.apply(to: input).text == input)
    }

    @Test(arguments: [
        ("Send the report to Ahmed, sorry, Ali.", "Send the report to Ali."),
        ("Send the report to Ahmed. Sorry, Ali by tomorrow.", "Send the report to Ali by tomorrow."),
        ("Ahmed, sorry, Ali will present.", "Ahmed, sorry, Ali will present."),
        ("Thanks, Ahmed. Sorry, Ali.", "Thanks, Ahmed. Sorry, Ali."),
        ("Send it to Ahmed, sorry, Ali is away.", "Send it to Ahmed, sorry, Ali is away."),
    ])
    func dictionaryNames(input: String, expected: String) {
        #expect(SelfCorrector.apply(to: input, names: ["Ahmed", "Ali", "Jira"]).text == expected)
    }
}
