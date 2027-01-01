using Shush.Dictionary;
using Xunit;

namespace Shush.Dictionary.Tests;

/// <summary>The Mac's cases, from its Swift tests.</summary>
public class SelfCorrectorTests
{
    [Theory]
    [InlineData("Let's meet on Monday, sorry, Tuesday.", "Let's meet on Tuesday.")]
    [InlineData("The call is at three, sorry, four.", "The call is at four.")]
    [InlineData("We need five, no wait, six testers.", "We need six testers.")]
    [InlineData("The release is in March, I mean April.", "The release is in April.")]
    [InlineData("let's meet monday sorry tuesday at noon", "let's meet tuesday at noon")]
    [InlineData("Meet on Monday. Sorry, Tuesday.", "Meet on Tuesday.")]
    [InlineData("Monday, sorry, Tuesday, no wait, Friday", "Friday")]
    [InlineData("Call me at 3 pm, sorry, 4.", "Call me at 4 pm.")]
    [InlineData("We have twenty five, sorry, twenty six seats.", "We have twenty six seats.")]
    [InlineData("We need the five. No weight. 6 Testers.", "We need the 6 Testers.")]
    [InlineData("The call is at three. Sorry, sorry, four.", "The call is at four.")]
    [InlineData("We need five. No, wait. Six testers.", "We need Six testers.")]
    [InlineData("The demo for Mozn is on March twenty fifth, sorry, March twenty sixth.", "The demo for Mozn is on March twenty sixth.")]
    [InlineData("The demo Formosan is on March 25th. Sorry, March 26.", "The demo Formosan is on March 26.")]
    [InlineData("The meeting is at three. Sorry, at 430.", "The meeting is at 430.")]
    [InlineData("The meeting is at three, sorry, at four thirty.", "The meeting is at four thirty.")]
    [InlineData("We have 12 open tickets. Sorry, 15 open tickets and this is sprint.", "We have 15 open tickets and this is sprint.")]
    [InlineData("Review it on Sunday, sorry, on Monday morning.", "Review it on Monday morning.")]
    [InlineData("Move it to Tuesday. Sorry, Wednesday.", "Move it to Wednesday.")]
    [InlineData("Send it to Ahmed, sorry, to Ali.", "Send it to Ali.")]
    [InlineData("Send it to the marketing team, sorry, the engineering team by Friday.", "Send it to the engineering team by Friday.")]
    [InlineData("It costs two hundred, actually three hundred.", "It costs three hundred.")]
    [InlineData("Meet next Monday, sorry, next Tuesday.", "Meet next Tuesday.")]
    [InlineData("Let's meet on Monday, sorry, uh, Tuesday.", "Let's meet on Tuesday.")]
    [InlineData("Ship it in March, sorry, I mean April.", "Ship it in April.")]
    public void Corrects(string input, string expected) =>
        Assert.Equal(expected, SelfCorrector.Apply(input).Text);

    [Theory]
    [InlineData("I'm sorry I missed your call.")]
    [InlineData("Sorry, Tuesday does not work.")]
    [InlineData("See you Monday, sorry, Tuesday is booked.")]
    [InlineData("See you at three, sorry, at four thirty is booked.")]
    [InlineData("See you Monday. Sorry, Tuesday I am away.")]
    [InlineData("Send the report to Ahmed, sorry, Ali.")]
    [InlineData("I finished it on Monday, sorry for the delay.")]
    [InlineData("There were five. I mean it.")]
    [InlineData("You may sorry march in.")]
    [InlineData("It has no weight.")]
    [InlineData("I'm sorry I missed your call, can we talk tomorrow morning?")]
    [InlineData("I can't make it to London, sorry, Ali.")]
    [InlineData("I was late on Monday. Sorry, on Tuesday I was away.")]
    [InlineData("I have two and actually four would be better.")]
    [InlineData("I love the new design. Sorry, the old one was better.")]
    [InlineData("We talked for an hour. Sorry for the long message.")]
    [InlineData("Thank you for your time today, sorry again.")]
    public void LeavesAlone(string input) =>
        Assert.Equal(input, SelfCorrector.Apply(input).Text);

    [Theory]
    [InlineData("Send the report to Ahmed, sorry, Ali.", "Send the report to Ali.")]
    [InlineData("Send the report to Ahmed. Sorry, Ali by tomorrow.", "Send the report to Ali by tomorrow.")]
    [InlineData("Ahmed, sorry, Ali will present.", "Ahmed, sorry, Ali will present.")]
    [InlineData("Thanks, Ahmed. Sorry, Ali.", "Thanks, Ahmed. Sorry, Ali.")]
    [InlineData("Send it to Ahmed, sorry, Ali is away.", "Send it to Ahmed, sorry, Ali is away.")]
    public void DictionaryNames(string input, string expected) =>
        Assert.Equal(expected, SelfCorrector.Apply(input, ["Ahmed", "Ali", "Jira"]).Text);

    [Theory]
    [InlineData("الاجتماع الساعة 3، قصدي الساعة 4 ونص.", "الاجتماع الساعة 4 ونص.")]
    [InlineData("الاجتماع الساعة تلاتة، قصدي أربعة", "الاجتماع الساعة أربعة")]
    [InlineData("عندنا 12، لأ 15 تذكرة", "عندنا 15 تذكرة")]
    [InlineData("هنتقابل يوم الاتنين، آسف، يوم التلات", "هنتقابل يوم التلات")]
    [InlineData("ابعته بكرة قصدي النهاردة", "ابعته النهاردة")]
    [InlineData("خمسة وعشرين، لأ قصدي تلاتين", "تلاتين")]
    [InlineData("خمسين ألف، قصدي أربعين ألف", "أربعين ألف")]
    [InlineData("السعر 3 ألف، لأ 4 ألف جنيه", "السعر 4 ألف جنيه")]
    [InlineData("خمسة وعشرين ألف، قصدي سبعة", "سبعة")]
    [InlineData("تلتمية ألف، قصدي ربعمية ألف", "ربعمية ألف")]
    [InlineData("تلات آلاف، قصدي خمس تلاف", "خمس تلاف")]
    [InlineData("ألف ومية، قصدي ألف وخمسين", "ألف وخمسين")]
    [InlineData("ثلاث آلاف، أقصد ثماني آلاف", "ثماني آلاف")]
    [InlineData("خمسة وستين، قصدي خمسين", "خمسين")]
    [InlineData("سبعين، قصدي تسعين", "تسعين")]
    [InlineData("الساعة واحدة، قصدي اتنين", "الساعة اتنين")]
    [InlineData("الساعة تلاتة، قصدي الساعة واحدة", "الساعة واحدة")]
    [InlineData("الساعة 3 العصر، قصدي 4", "الساعة 4 العصر")]
    [InlineData("الساعة 3 ونص العصر، قصدي الساعة 9 الصبح", "الساعة 9 الصبح")]
    [InlineData("الساعة 3، قصدي الساعة 4 مش 5", "الساعة 4 مش 5")]
    public void Arabic(string input, string expected) =>
        Assert.Equal(expected, SelfCorrector.Apply(input).Text);

    [Theory]
    [InlineData("هتيجي الساعة 3 ولا لأ")]
    [InlineData("مش عارف 3 ولا 4، لأ مش متأكد")]
    [InlineData("آسف على التأخير")]
    [InlineData("قصدي إن الاجتماع مهم")]
    [InlineData("أنا عندي 3 لا 4")]
    [InlineData("جاي يوم الخميس، لا تنسى")]
    [InlineData("هنتقابل الاتنين، آسف التلات عندي دكتور")]
    [InlineData("هنتقابل الاتنين، معلش التلات الصبح محجوز")]
    [InlineData("الاجتماع الساعة 3، لا الساعة 4 مش هينفع")]
    [InlineData("الاجتماع الساعة 3، لا الساعة 4 ونص مش هينفع")]
    [InlineData("الاجتماع الساعة 3، لأ 4 مينفعش")]
    public void ArabicLeftAlone(string input) =>
        Assert.Equal(input, SelfCorrector.Apply(input).Text);

}
