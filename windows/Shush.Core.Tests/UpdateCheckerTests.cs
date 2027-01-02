using Shush.Core.Support;

namespace Shush.Core.Tests;

public class UpdateCheckerTests
{
    private static string Feed(string platform, string version) =>
        "{\"app\":\"shush\",\"platforms\":{\"" + platform + "\":{\"version\":\"" + version + "\"}}}";

    [Fact]
    public void ReportsANewerWindowsVersion() =>
        Assert.Equal("1.0.1", UpdateChecker.NewerIn(Feed("windows", "1.0.1"), new Version(1, 0, 0, 0)));

    [Fact]
    public void IgnoresTheSameVersion() =>
        Assert.Null(UpdateChecker.NewerIn(Feed("windows", "1.0.0"), new Version(1, 0, 0, 0)));

    [Theory]
    [InlineData("<!doctype html>")]
    [InlineData("[]")]
    [InlineData("""{"app":"shush","platforms":{"mac":{"version":"9.0.0"}}}""")]
    [InlineData("""{"app":"shush","platforms":{"windows":{"version":9}}}""")]
    public void IgnoresAFeedWithoutAWindowsVersion(string json) =>
        Assert.Null(UpdateChecker.NewerIn(json, new Version(1, 0, 0)));
}
