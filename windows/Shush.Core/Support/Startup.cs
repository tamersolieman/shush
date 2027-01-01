using Microsoft.Win32;

namespace Shush.Core.Support;

/// <summary>Starting Shush when the user signs in to Windows.</summary>
public static class Startup
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    public static bool IsEnabled
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunKey);
            return key?.GetValue("Shush") is not null;
        }
        set
        {
            using var key = Registry.CurrentUser.CreateSubKey(RunKey);
            if (value) key.SetValue("Shush", $"\"{Environment.ProcessPath}\" --background");
            else key.DeleteValue("Shush", throwOnMissingValue: false);
        }
    }
}
