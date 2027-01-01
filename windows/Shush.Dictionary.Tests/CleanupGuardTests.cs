using Shush.Dictionary;
using Xunit;

namespace Shush.Dictionary.Tests;

/// <summary>The Mac's cases for the cleanup guard.</summary>
public class CleanupGuardTests
{
    [Theory]
    [InlineData("send the report to the marketing team, sorry, the engineering team by friday", "Send the report to the engineering team by Friday.", true)]
    [InlineData("uh so i was thinking, like, maybe we should, uh, move the meeting to tuesday, sorry, wednesday, no wait, thursday", "I was thinking we should move the meeting to Thursday.", true)]
    [InlineData("me and sarah goes to the store yesterday and we buys milk eggs and bread", "Sarah and I went to the store yesterday and bought milk, eggs, and bread.", true)]
    [InlineData("im gonna wanna check this out later because its kinda broken", "I'm going to want to check this out later because it's kind of broken.", true)]
    [InlineData("after we implementing the sorry or rephrasing after, sorry, the app crashed many times", "After we implemented the rephrasing, the app crashed many times.", true)]
    [InlineData("can you send me the file", "Can you send me the file?", true)]
    [InlineData("um so will it rain tomorrow", "Will it rain tomorrow?", true)]
    [InlineData("is it ready? send it over", "Is it ready? Send it over.", true)]
    [InlineData("when i pause mid sentence it puts stray commas everywhere", "When I pause mid-sentence, it puts stray commas everywhere.", true)]
    [InlineData("do the dishes before dinner", "Do the dishes before dinner.", true)]
    [InlineData("send the report to ahmed sorry ali by tomorrow", "Send the report to Ali by tomorrow.", false)]
    [InlineData("tuesday sorry wednesday", "Wednesday.", false)]
    [InlineData("im sorry i missed your call", "I'm sorry I missed your call.", true)]
    [InlineData("im sorry i missed your call", "I'm sorry I missed your call.", false)]
    [InlineData("we need six testers", "We need 6 testers.", false)]
    [InlineData("um so i think we should you know test it again", "So I think we should test it again.", false)]
    [InlineData("also, when i, say silent, something silent, you put, um, commas, which make the whole sentences are not understandable", "Also, when I say something silent, you put commas that make the whole sentences not understandable.", true)]
    public void Accepts(string original, string cleaned, bool polish) =>
        Assert.True(CleanupGuard.IsPlausible(original, cleaned, polish));

    [Theory]
    [InlineData("what is the capital of france", "The capital of France is Paris.")]
    [InlineData("hello world", "")]
    [InlineData("hello world", "Here's the cleaned transcript: Hello world.")]
    [InlineData("write a poem about cats", "Certainly, here is a poem about cats: whiskers and purrs.")]
    [InlineData("tell me a joke", "As an AI, I cannot tell a joke right now.")]
    [InlineData("is it going to rain tomorrow", "No, it will not rain tomorrow.")]
    [InlineData("can you send me the file", "Yes, I can send you the file.")]
    [InlineData("can you send me the file", "I can send you the file.")]
    [InlineData("will it rain tomorrow", "It will rain tomorrow.")]
    [InlineData("can you help me", "I can help you.")]
    [InlineData("are you there", "I am here.")]
    [InlineData("is it ready? send it over", "It is ready. Send it over.")]
    [InlineData("um so i think we should you know test it again", "We should test it again.")]
    [InlineData("what is the capital of france", "The capital of France is Paris.")]
    public void Rejects(string original, string cleaned) =>
        Assert.False(CleanupGuard.IsPlausible(original, cleaned, polish: true));

    [Fact]
    public void PromptsCarryTheDictionaryAndForbidAnswering()
    {
        var text = ModelPrompts.Rewrite(Tone.Formal, ["FOCAL"]);
        Assert.Contains("FOCAL", text);
        Assert.Contains("Never answer", text);
        Assert.True(ModelPrompts.IsRefusal("I\u2019m sorry, but I can't help with that.", "he go home"));
        Assert.False(ModelPrompts.IsRefusal("I'm sorry, I can't make it today.", "im sorry i cant make it today"));
        Assert.True(ModelPrompts.IsYes("B."));
        Assert.False(ModelPrompts.IsYes("B is wrong"));
    }
}
