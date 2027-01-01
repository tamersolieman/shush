using NAudio.CoreAudioApi;

namespace Shush.Core.Core;

/// <summary>
/// Mutes the default output device for the duration of a recording, so the mic doesn't pick
/// up whatever's playing. Mirrors <c>SystemAudio.swift</c>.
/// </summary>
public static class SystemAudio
{
    /// <returns>Whether the mute call succeeded — callers should only unmute later if this was true.</returns>
    public static bool SetOutputMuted(bool muted)
    {
        try
        {
            using var enumerator = new MMDeviceEnumerator();
            using var device = enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            device.AudioEndpointVolume.Mute = muted;
            return true;
        }
        catch
        {
            return false;
        }
    }
}
