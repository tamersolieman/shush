using System.IO;
using System.Security.Cryptography;
using System.Text;

namespace Shush.Core.Support;

/// <summary>
/// Keys and tokens, encrypted by Windows for this user account (DPAPI), one file each. The
/// counterpart of the Mac's Keychain.
/// </summary>
public static class SecretStore
{
    private static string PathFor(string name)
    {
        var dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shush", "secrets");
        Directory.CreateDirectory(dir);
        return Path.Combine(dir, name);
    }

    public static string? Read(string name)
    {
        try
        {
            var sealedBytes = File.ReadAllBytes(PathFor(name));
            return Encoding.UTF8.GetString(ProtectedData.Unprotect(sealedBytes, null, DataProtectionScope.CurrentUser));
        }
        catch (Exception ex) when (ex is IOException or CryptographicException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    public static void Write(string name, string? value)
    {
        var path = PathFor(name);
        if (string.IsNullOrEmpty(value))
        {
            File.Delete(path);
            return;
        }
        File.WriteAllBytes(path,
            ProtectedData.Protect(Encoding.UTF8.GetBytes(value), null, DataProtectionScope.CurrentUser));
    }
}
