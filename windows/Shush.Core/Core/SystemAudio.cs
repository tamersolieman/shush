using NAudio.CoreAudioApi;

namespace Shush.Core.Core;

/// <summary>
/// Mutes the default output device for the duration of a recording, so the mic doesn't pick
/// up whatever's playing. Mirrors <c>SystemAudio.swift</c>.
/// </summary>
public static class SystemAudio
{
    private static string? _muted;

    /// <summary>Mutes the default output, unless the user already has.</summary>
    /// <returns>Whether Shush muted it, and so should unmute it later.</returns>
    public static bool Mute()
    {
        try
        {
            using var enumerator = new MMDeviceEnumerator();
            using var device = enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            if (device.AudioEndpointVolume.Mute) return false;
            device.AudioEndpointVolume.Mute = true;
            _muted = device.ID;
            return true;
        }
        catch
        {
            return false;
        }
    }

    /// <summary>Unmutes the output that was muted, even if another has become the default since.</summary>
    public static void Unmute()
    {
        try
        {
            if (_muted is null) return;
            using var enumerator = new MMDeviceEnumerator();
            using var device = enumerator.GetDevice(_muted);
            device.AudioEndpointVolume.Mute = false;
            _muted = null;
        }
        catch
        {
            // The device is gone; there is nothing to unmute.
        }
    }
}
