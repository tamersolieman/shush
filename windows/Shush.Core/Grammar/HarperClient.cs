using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.Json.Nodes;

namespace Shush.Core.Grammar;

/// <summary>The flagged text, why, and the replacements Harper offers.</summary>
public sealed record GrammarFlag(int Start, int Length, string Text, string Message, IReadOnlyList<GrammarFix> Fixes)
{
    /// <summary><paramref name="source"/>, which must be the text that was checked, with the fix made.</summary>
    public static string Applying(GrammarFix fix, string source) =>
        fix.Start + fix.Length > source.Length
            ? source
            : source[..fix.Start] + fix.Text + source[(fix.Start + fix.Length)..];
}

/// <summary>The range to replace; it can differ from the flagged range.</summary>
public sealed record GrammarFix(int Start, int Length, string Text);

/// <summary>
/// Talks to the bundled <c>harper-ls</c> over its standard input and output (no network). Text is
/// sent as unsaved <c>untitled:</c> documents, and every file Harper is told about is inside
/// its own folder. Mirrors <c>HarperClient.swift</c>.
/// </summary>
public sealed class HarperClient : IDisposable
{
    private readonly string _executable;
    private readonly string _home;
    private readonly SemaphoreSlim _lock = new(1, 1);
    private Process? _process;
    private int _nextId;
    private int _documents;
    private volatile string _lastError = "";

    private HarperClient(string executable, string home) => (_executable, _home) = (executable, home);

    /// <summary>The copy installed with Shush, or null in a build without it.</summary>
    public static HarperClient? Shared { get; } = Create();

    private static HarperClient? Create()
    {
        var executable = Path.Combine(AppContext.BaseDirectory, "harper", "harper-ls.exe");
        if (!File.Exists(executable)) return null;
        var home = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "harper");
        return new HarperClient(executable, home);
    }

    private string UserDictionary => Path.Combine(_home, "user-dictionary.txt");

    /// <summary>Spelling and grammar errors, with suggested fixes. <paramref name="words"/> are
    /// spellings to accept, such as the names in the Shush dictionary.</summary>
    public async Task<IReadOnlyList<GrammarFlag>> CheckAsync(string text, IReadOnlyList<string> words)
    {
        await _lock.WaitAsync();
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(20));
        try
        {
            Directory.CreateDirectory(_home);
            // Harper's dictionary holds single words.
            await File.WriteAllLinesAsync(UserDictionary,
                words.SelectMany(w => w.Split(' ', StringSplitOptions.RemoveEmptyEntries)), deadline.Token);
            await EnsureRunningAsync(deadline.Token);

            var uri = $"untitled:shush-{++_documents}";
            await SendAsync(new JsonObject
            {
                ["method"] = "textDocument/didOpen",
                ["params"] = new JsonObject
                {
                    ["textDocument"] = new JsonObject
                    {
                        ["uri"] = uri, ["languageId"] = "plaintext", ["version"] = 1, ["text"] = text,
                    },
                },
            }, deadline.Token);

            var published = await WaitAsync(m => (string?)m["method"] == "textDocument/publishDiagnostics"
                && (string?)m["params"]?["uri"] == uri, deadline.Token);
            var flags = new List<GrammarFlag>();
            foreach (var diagnostic in published["params"]!["diagnostics"]!.AsArray())
            {
                flags.Add(await FlagAsync(diagnostic!, uri, text, deadline.Token));
            }
            await SendAsync(new JsonObject
            {
                ["method"] = "textDocument/didClose",
                ["params"] = new JsonObject { ["textDocument"] = new JsonObject { ["uri"] = uri } },
            }, deadline.Token);
            return flags;
        }
        catch
        {
            ShutDown();
            throw;
        }
        finally
        {
            _lock.Release();
        }
    }

    private async Task<GrammarFlag> FlagAsync(JsonNode diagnostic, string uri, string text, CancellationToken token)
    {
        var range = diagnostic["range"]!;
        var (start, length) = Range(range, text);
        var id = ++_nextId;
        await SendAsync(new JsonObject
        {
            ["id"] = id,
            ["method"] = "textDocument/codeAction",
            ["params"] = new JsonObject
            {
                ["textDocument"] = new JsonObject { ["uri"] = uri },
                ["range"] = range.DeepClone(),
                ["context"] = new JsonObject { ["diagnostics"] = new JsonArray(diagnostic.DeepClone()) },
            },
        }, token);
        var reply = await WaitAsync(m => m["method"] is null && (int?)m["id"] == id, token);

        // Only text edits count. "Add to dictionary" and "ignore" actions are commands.
        var fixes = new List<GrammarFix>();
        foreach (var action in reply["result"] as JsonArray ?? [])
        {
            if (action?["edit"]?["changes"]?[uri] is not JsonArray { Count: > 0 } changes) continue;
            var edit = changes[0]!;
            var (from, count) = Range(edit["range"]!, text);
            var fix = new GrammarFix(from, count, (string)edit["newText"]!);
            if (!fixes.Contains(fix)) fixes.Add(fix);
        }
        return new GrammarFlag(
            start, length, text.Substring(start, length), (string?)diagnostic["message"] ?? "", fixes);
    }

    /// <summary>An LSP range (line, UTF-16 column) as an offset and length in the text.</summary>
    private static (int Start, int Length) Range(JsonNode range, string text)
    {
        int Offset(JsonNode position)
        {
            var offset = 0;
            for (var line = (int)position["line"]!; line > 0 && offset < text.Length; offset++)
            {
                if (text[offset] == '\n') line--;
            }
            return Math.Min(offset + (int)position["character"]!, text.Length);
        }
        var start = Offset(range["start"]!);
        return (start, Math.Max(Offset(range["end"]!) - start, 0));
    }

    private async Task EnsureRunningAsync(CancellationToken token)
    {
        if (_process is { HasExited: false }) return;
        ShutDown();
        var info = new ProcessStartInfo(_executable, "--stdio")
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };
        // Unlike on the Mac, the home folders are left alone: Windows can't answer "where is
        // the user's data" when they point at an empty folder, and Harper stops there. The
        // files it writes are all named in Settings(), inside _home.
        _process = Process.Start(info) ?? throw new InvalidOperationException("Harper did not start.");
        // Read or it blocks once the pipe fills; the last line says why it stopped.
        _lastError = "";
        _process.ErrorDataReceived += (_, e) =>
        {
            if (!string.IsNullOrWhiteSpace(e.Data) && _lastError.Length < 1000) _lastError += e.Data + " ";
        };
        _process.BeginErrorReadLine();

        var id = ++_nextId;
        await SendAsync(new JsonObject
        {
            ["id"] = id,
            ["method"] = "initialize",
            ["params"] = new JsonObject
            {
                ["processId"] = Environment.ProcessId,
                ["capabilities"] = new JsonObject { ["workspace"] = new JsonObject { ["configuration"] = true } },
            },
        }, token);
        await WaitAsync(m => m["method"] is null && (int?)m["id"] == id, token);
        await SendAsync(new JsonObject { ["method"] = "initialized", ["params"] = new JsonObject() }, token);
    }

    private JsonObject Settings() => new()
    {
        ["harper-ls"] = new JsonObject
        {
            ["userDictPath"] = UserDictionary,
            ["workspaceDictPath"] = Path.Combine(_home, "workspace-dictionary.txt"),
            ["fileDictPath"] = Path.Combine(_home, "file-dictionaries"),
            ["ignoredLintsPath"] = Path.Combine(_home, "ignored-lints"),
            ["statsPath"] = Path.Combine(_home, "stats.txt"),
        },
    };

    private async Task SendAsync(JsonObject message, CancellationToken token)
    {
        message["jsonrpc"] = "2.0";
        var body = Encoding.UTF8.GetBytes(message.ToJsonString());
        var stream = _process!.StandardInput.BaseStream;
        await stream.WriteAsync(Encoding.ASCII.GetBytes($"Content-Length: {body.Length}\r\n\r\n"), token);
        await stream.WriteAsync(body, token);
        await stream.FlushAsync(token);
    }

    /// <summary>Reads messages until one matches, answering Harper's own requests on the way.</summary>
    private async Task<JsonNode> WaitAsync(Func<JsonNode, bool> accept, CancellationToken token)
    {
        while (true)
        {
            var message = await ReceiveAsync(token);
            if ((string?)message["method"] is { } method && message["id"] is { } id)
            {
                JsonNode? result = null;
                if (method == "workspace/configuration")
                {
                    var items = message["params"]?["items"] as JsonArray ?? [];
                    result = new JsonArray(items.Select(_ => (JsonNode?)Settings()).ToArray());
                }
                await SendAsync(new JsonObject { ["id"] = id.DeepClone(), ["result"] = result }, token);
            }
            if (accept(message)) return message;
        }
    }

    private async Task<JsonNode> ReceiveAsync(CancellationToken token)
    {
        var stream = _process!.StandardOutput.BaseStream;
        var header = new StringBuilder();
        var one = new byte[1];
        while (!header.ToString().EndsWith("\r\n\r\n", StringComparison.Ordinal))
        {
            // A pipe read does not honour cancellation by itself.
            if (await stream.ReadAsync(one, token).AsTask().WaitAsync(token) == 0) {
                _process.WaitForExit(2000);
                var code = _process.HasExited ? _process.ExitCode.ToString() : "running";
                throw new IOException($"Harper stopped (exit {code}). {_lastError}");
            }
            header.Append((char)one[0]);
        }
        var length = header.ToString().Split("\r\n")
            .Where(l => l.StartsWith("Content-Length:", StringComparison.OrdinalIgnoreCase))
            .Select(l => int.Parse(l["Content-Length:".Length..].Trim()))
            .First();
        var body = new byte[length];
        await stream.ReadExactlyAsync(body, token).AsTask().WaitAsync(token);
        return JsonNode.Parse(body)!;
    }

    private void ShutDown()
    {
        try
        {
            _process?.Kill();
        }
        catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception)
        {
        }
        _process?.Dispose();
        _process = null;
    }

    public void Dispose() => ShutDown();
}
