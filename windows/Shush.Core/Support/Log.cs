using System.IO;
using System.Text;

namespace Shush.Core.Support;

/// <summary>
/// Plain-text diagnostic log, mirroring this port's "plain file, no server" philosophy
/// (same as <see cref="Settings"/>/<see cref="DictionaryStore"/>/<see cref="RunLog"/>) rather
/// than porting macOS's OSLog-based <c>Log.swift</c> — there's no Windows equivalent to
/// `log show --predicate` a user can casually run, so a file under
/// <c>%LOCALAPPDATA%\Shush\logs\shush.log</c> that opens in Notepad is the more useful
/// analog. Category names mirror the Swift original's (audio/speech/hotkey/inject/app/
/// correction) where a Windows equivalent exists.
/// </summary>
public static class Log
{
    public static readonly LogCategory App = new("App");
    public static readonly LogCategory Hotkey = new("Hotkey");
    public static readonly LogCategory Audio = new("Audio");
    public static readonly LogCategory Speech = new("Speech");
    public static readonly LogCategory Inject = new("Inject");
    public static readonly LogCategory Correction = new("Correction");

    /// <summary>Rotate once the log passes this size, rather than growing forever — this is a
    /// debugging aid, not an audit trail, so one rotation (shush.log -> shush.log.old) is
    /// enough; nothing reads shush.log.old programmatically.</summary>
    private const long MaxSizeBytes = 5 * 1024 * 1024;

    private static readonly object Gate = new();

    private static string LogDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "logs");

    private static string LogPath => Path.Combine(LogDirectory, "shush.log");

    internal static void Write(string level, string category, string message)
    {
        var line = $"{DateTime.Now:yyyy-MM-dd HH:mm:ss.fff} [{level}] [{category}] {message}";
        lock (Gate)
        {
            try
            {
                Directory.CreateDirectory(LogDirectory);
                RotateIfNeeded();
                File.AppendAllText(LogPath, line + Environment.NewLine, Encoding.UTF8);
            }
            catch
            {
                // A logging failure (disk full, locked file) must never take down the app it's
                // trying to help debug — silently drop the line rather than throw.
            }
        }
    }

    private static void RotateIfNeeded()
    {
        var info = new FileInfo(LogPath);
        if (!info.Exists || info.Length < MaxSizeBytes) return;

        var oldPath = LogPath + ".old";
        File.Delete(oldPath);
        File.Move(LogPath, oldPath);
    }
}

/// <summary>One named log source (e.g. <see cref="Log.Hotkey"/>) — mirrors OSLog's per-category
/// <c>Logger</c> instances closely enough that porting a macOS call site is a straight
/// find-and-replace (<c>Log.hotkey.info(...)</c> -&gt; <c>Log.Hotkey.Info(...)</c>).</summary>
public readonly struct LogCategory(string name)
{
    public void Info(string message) => Log.Write("INFO", name, message);
    public void Error(string message) => Log.Write("ERROR", name, message);

    /// <summary>Logs the exception's type, message, and stack trace — the detail actually
    /// needed to debug a failure after the fact, not just "something went wrong".</summary>
    public void Error(string message, Exception ex) =>
        Log.Write("ERROR", name, $"{message}: {ex.GetType().Name}: {ex.Message}\n{ex.StackTrace}");
}
