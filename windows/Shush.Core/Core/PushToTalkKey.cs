namespace Shush.Core.Core;

/// <summary>
/// Which key holds the mic open — any key, not just a fixed preset list.
///
/// Windows reports left/right modifiers as distinct virtual-key codes
/// (VK_LSHIFT/VK_RSHIFT/VK_LCONTROL/VK_RCONTROL/VK_LMENU/VK_RMENU) through the same
/// WM_KEYDOWN/WM_KEYUP messages as ordinary keys — unlike macOS, which needs a separate
/// device-flag bit to tell left from right on a modifier. So unlike the Swift
/// <c>PushToTalkKey</c>, there is no separate "flags changed" shape here: every key, modifier
/// or not, is watched the same way, as an ordinary keyDown/keyUp pair.
/// </summary>
public sealed record PushToTalkKey(int VirtualKeyCode, string DisplayName)
{
    public static readonly PushToTalkKey RightAlt = new(0xA5 /* VK_RMENU */, "Right Alt");
    public static readonly PushToTalkKey RightControl = new(0xA3 /* VK_RCONTROL */, "Right Ctrl");
    public static readonly PushToTalkKey Default = RightAlt;
}
