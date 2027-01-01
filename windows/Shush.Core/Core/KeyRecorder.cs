using System.Runtime.InteropServices;

namespace Shush.Core.Core;

/// <summary>
/// Captures the next key the user presses and turns it into a <see cref="PushToTalkKey"/> —
/// the Settings page's "click to rebind" flow. Mirrors <c>KeyRecorder.swift</c>'s role.
///
/// Windows has no equivalent of Apple's dedicated Fn key code/event — on virtually all
/// non-Apple keyboards, Fn is intercepted by the keyboard's own embedded controller before it
/// ever reaches the OS as a keystroke (it exists purely to select an alternate hardware
/// function, e.g. F1 becomes "mute"), so it can never arrive here as a <c>WM_KEYDOWN</c>. This
/// recorder can only ever capture keys Windows actually delivers — the same set
/// <see cref="HotkeyMonitor"/> can later match against, which is exactly what makes capture and
/// matching consistent: this uses the identical <c>WH_KEYBOARD_LL</c> low-level-hook technique
/// (rather than a WinUI <c>KeyDown</c> event, which doesn't reliably disambiguate left/right
/// modifier variants) so whatever gets captured here is guaranteed playback-compatible.
/// </summary>
public sealed class KeyRecorder : IDisposable
{
    private const int WH_KEYBOARD_LL = 13;
    private const int WM_KEYDOWN = 0x0100;
    private const int WM_SYSKEYDOWN = 0x0104;

    private delegate nint LowLevelKeyboardProc(int nCode, nint wParam, nint lParam);

    [StructLayout(LayoutKind.Sequential)]
    private struct KBDLLHOOKSTRUCT
    {
        public uint vkCode;
        public uint scanCode;
        public uint flags;
        public uint time;
        public nint dwExtraInfo;
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern nint SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, nint hMod, uint dwThreadId);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool UnhookWindowsHookEx(nint hhk);

    [DllImport("user32.dll")]
    private static extern nint CallNextHookEx(nint hhk, int nCode, nint wParam, nint lParam);

    [DllImport("kernel32.dll")]
    private static extern nint GetModuleHandle(string? lpModuleName);

    private nint _hookHandle;
    // Pinned so the GC never collects it while the hook is installed, same reasoning as
    // HotkeyMonitor's identical field.
    private readonly LowLevelKeyboardProc _proc;
    private Action<PushToTalkKey>? _onCapture;

    public bool IsRecording => _hookHandle != nint.Zero;

    public KeyRecorder()
    {
        _proc = HookCallback;
    }

    /// <returns><c>false</c> if the hook couldn't be installed (recording never starts).</returns>
    public bool Start(Action<PushToTalkKey> onCapture)
    {
        Stop();
        _onCapture = onCapture;
        _hookHandle = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(null), 0);
        return _hookHandle != nint.Zero;
    }

    public void Stop()
    {
        if (_hookHandle != nint.Zero)
        {
            UnhookWindowsHookEx(_hookHandle);
            _hookHandle = nint.Zero;
        }
        _onCapture = null;
    }

    private nint HookCallback(int nCode, nint wParam, nint lParam)
    {
        if (nCode < 0) return CallNextHookEx(_hookHandle, nCode, wParam, lParam);

        var msg = (int)wParam;
        if (msg is WM_KEYDOWN or WM_SYSKEYDOWN)
        {
            var info = Marshal.PtrToStructure<KBDLLHOOKSTRUCT>(lParam);
            // On layouts with AltGr, Right Alt arrives with a made-up Left Ctrl in front of it.
            if (info.scanCode == 0x21D) return CallNextHookEx(_hookHandle, nCode, wParam, lParam);
            var vk = (int)info.vkCode;
            var callback = _onCapture;

            // One-shot: unhook before invoking the callback so (a) this key doesn't leak
            // through to whatever control had focus, matching KeyRecorder.swift returning nil
            // to swallow the defining keystroke, and (b) a second key pressed while the
            // callback is still running (e.g. slow UI update) is never captured.
            Stop();
            callback?.Invoke(new PushToTalkKey(vk, KeyNames.Describe(vk)));
            return 1;
        }

        return CallNextHookEx(_hookHandle, nCode, wParam, lParam);
    }

    public void Dispose() => Stop();
}

/// <summary>Human-readable names for virtual-key codes, for the rebinding UI. Uses
/// <c>GetKeyNameText</c> — the same Win32 API Windows itself uses for keyboard-layout display
/// text — rather than a hand-maintained name table, so it's correct for any physical key,
/// including ones with no fixed name (localized layouts, uncommon keys).</summary>
internal static class KeyNames
{
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetKeyNameText(int lParam, char[] lpString, int cchSize);

    [DllImport("user32.dll")]
    private static extern uint MapVirtualKey(uint uCode, uint uMapType);

    private const uint MAPVK_VK_TO_VSC_EX = 4;

    public static string Describe(int virtualKeyCode)
    {
        var scanCode = MapVirtualKey((uint)virtualKeyCode, MAPVK_VK_TO_VSC_EX);
        if (scanCode == 0) return $"Key 0x{virtualKeyCode:X2}";

        // MapVirtualKey encodes the 0xE0/0xE1 "extended key" prefix in the high byte for keys
        // like Right Ctrl/Right Alt/arrows — GetKeyNameText needs that as a separate flag bit
        // (24) rather than as part of the scan code itself (bits 16-23), or it can't tell
        // Right Ctrl from Left Ctrl.
        var isExtended = (scanCode & 0xFF00) == 0xE000 || (scanCode & 0xFF00) == 0xE100;
        var lParam = (int)((scanCode & 0xFF) << 16);
        if (isExtended) lParam |= 1 << 24;

        var buffer = new char[64];
        var length = GetKeyNameText(lParam, buffer, buffer.Length);
        return length > 0 ? new string(buffer, 0, length) : $"Key 0x{virtualKeyCode:X2}";
    }
}
