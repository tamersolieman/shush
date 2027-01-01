using System.Runtime.InteropServices;

namespace Shush.Core.Core;

/// <summary>
/// Watches for a held key — modifier or otherwise — using a low-level keyboard hook.
///
/// A hook is required rather than <c>RegisterHotKey</c> because that API fires only on
/// press, has no release notification, and can't distinguish held-vs-repeat. Doesn't need any
/// special permission on Windows (no Accessibility-style grant, unlike macOS) — only that no
/// other process's hook swallows the event first.
///
/// Mirrors <c>HotkeyMonitor.swift</c>'s press/hold/release/key-repeat state machine.
/// </summary>
public sealed class HotkeyMonitor : IDisposable
{
    private const int WH_KEYBOARD_LL = 13;
    private const int WM_KEYDOWN = 0x0100;
    private const int WM_KEYUP = 0x0101;
    private const int WM_SYSKEYDOWN = 0x0104;
    private const int WM_SYSKEYUP = 0x0105;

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
    // Pinned so the GC never collects it while the hook is installed — the unmanaged hook
    // chain holds a raw function pointer into it.
    private readonly LowLevelKeyboardProc _proc;
    private bool _isPressed;
    private SynchronizationContext? _context;
    private bool _swallowedSpace;

    /// <summary>Whether a Space tapped while the key is held belongs to Shush; asked in the hook.</summary>
    public Func<bool>? TakesSpace { get; set; }
    public Action? OnSpace { get; set; }
    /// <summary>Escape was pressed. It is not swallowed: the app in front gets it too.</summary>
    public Action? OnEscape { get; set; }

    /// <summary>Whether Ctrl + Alt + R belongs to Shush right now; asked in the hook.</summary>
    public Func<bool>? TakesRewrite { get; set; }
    public Action? OnRewrite { get; set; }
    private bool _swallowedRewrite;

    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int vKey);

    private static bool Held(int key) => (GetAsyncKeyState(key) & 0x8000) != 0;

    public PushToTalkKey Key { get; set; } = PushToTalkKey.Default;
    public Action? OnPress { get; set; }
    public Action? OnRelease { get; set; }

    public HotkeyMonitor()
    {
        _proc = HookCallback;
    }

    /// <returns><c>false</c> if the hook couldn't be installed.</returns>
    public bool Start()
    {
        Stop();
        _context = SynchronizationContext.Current;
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
        _isPressed = false;
        _swallowedSpace = false;
        _swallowedRewrite = false;
    }

    private nint HookCallback(int nCode, nint wParam, nint lParam)
    {
        if (nCode < 0)
        {
            return CallNextHookEx(_hookHandle, nCode, wParam, lParam);
        }

        var info = Marshal.PtrToStructure<KBDLLHOOKSTRUCT>(lParam);
        var msg = (int)wParam;
        var isDown = msg is WM_KEYDOWN or WM_SYSKEYDOWN;
        var isUp = msg is WM_KEYUP or WM_SYSKEYUP;

        const int escape = 0x1B;
        if ((int)info.vkCode == escape && isDown && Key.VirtualKeyCode != escape) Raise(OnEscape);

        // Ctrl (0x11) + Alt (0x12) + R.
        if ((int)info.vkCode == 'R')
        {
            if (isDown && (_swallowedRewrite || (Held(0x11) && Held(0x12) && TakesRewrite?.Invoke() == true)))
            {
                if (!_swallowedRewrite) Raise(OnRewrite);
                _swallowedRewrite = true;
                return 1;
            }
            if (isUp && _swallowedRewrite)
            {
                _swallowedRewrite = false;
                return 1;
            }
        }

        const int space = 0x20;
        if ((int)info.vkCode == space && Key.VirtualKeyCode != space)
        {
            if (isDown && _swallowedSpace) return 1;
            if (isDown && _isPressed && TakesSpace?.Invoke() == true)
            {
                _swallowedSpace = true;
                Raise(OnSpace);
                return 1;
            }
            if (isUp && _swallowedSpace)
            {
                _swallowedSpace = false;
                return 1;
            }
        }

        if ((isDown || isUp) && (int)info.vkCode == Key.VirtualKeyCode)
        {
            // bit 30 (LLKHF_UP is bit 7, but repeat detection here just tracks our own
            // _isPressed — Windows doesn't resend WM_KEYDOWN with an explicit "repeat" flag
            // the way macOS does; it resends the same WM_KEYDOWN message repeatedly while
            // held, which this state check collapses the same way the Mac version collapses
            // CGEvent's `keyboardEventAutorepeat`.
            if (isDown && !_isPressed)
            {
                _isPressed = true;
                Raise(OnPress);
                return 1; // swallow
            }
            if (isUp && _isPressed)
            {
                _isPressed = false;
                Raise(OnRelease);
                return 1;
            }
            if (isDown) return 1; // repeat while held — swallow, don't restart the hold
        }

        return CallNextHookEx(_hookHandle, nCode, wParam, lParam);
    }

    /// <summary>
    /// Runs the handler after the hook has returned, on the same thread. Windows expects a
    /// low-level hook to answer at once: one that opens the microphone or loads a model inside
    /// the callback can have those calls refused, or be removed without any notice.
    /// </summary>
    private void Raise(Action? handler)
    {
        if (handler is null) return;
        if (_context is null) handler();
        else _context.Post(_ => handler(), null);
    }

    public void Dispose() => Stop();
}
