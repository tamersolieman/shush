using System.Text.Json;
using Shush.Dictionary;
using Xunit;

namespace Shush.Dictionary.Tests;

public class SyncFormatTests
{
    [Fact]
    public void Reads_what_the_Mac_writes()
    {
        const string json = """
            {"deviceID":"A","updatedAt":"2026-01-02T03:04:05Z","runs":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF",
            "date":"2026-01-02T03:04:00Z","engine":"Apple","audioSeconds":2.5,"processSeconds":0.4,"text":"مرحبا",
            "corrections":[{"from":"cloud","to":"Claude","count":1}],"appName":"Slack","appBundleID":"com.slack"}]}
            """;
        var payload = JsonSerializer.Deserialize<RunsPayload>(json, SyncJson.Options)!;
        Assert.Equal("A", payload.DeviceId);
        Assert.Equal("com.slack", payload.Runs[0].AppBundleId);
        Assert.Equal("Claude", payload.Runs[0].Corrections![0].To);
        Assert.Equal(5, payload.UpdatedAt.Second);
    }

    [Fact]
    public void Writes_the_Macs_keys_and_whole_seconds()
    {
        var payload = new DictionaryPayload(new DateTime(2026, 1, 2, 3, 4, 5, 678, DateTimeKind.Utc), "B", "Jira");
        var json = JsonSerializer.Serialize(payload, SyncJson.Options);
        Assert.Equal("""{"updatedAt":"2026-01-02T03:04:05Z","deviceID":"B","fileText":"Jira"}""", json);
    }

    [Theory]
    [InlineData(null, null, false, false, SyncAction.None)]
    [InlineData(null, null, false, true, SyncAction.Push)]
    [InlineData(10, null, false, false, SyncAction.Pull)]
    [InlineData(10, null, false, true, SyncAction.Merge)]
    [InlineData(10, 10, true, true, SyncAction.Push)]
    [InlineData(11, 10, false, true, SyncAction.Pull)]
    [InlineData(10, 10, false, true, SyncAction.None)]
    public void Decides_which_way(int? remote, int? seen, bool dirty, bool hasLocal, SyncAction expected)
    {
        DateTime? At(int? second) => second is { } s ? new DateTime(2026, 1, 1, 0, 0, s, DateTimeKind.Utc) : null;
        Assert.Equal(expected, SyncDecision.Decide(At(remote), At(seen), dirty, hasLocal));
    }
}
