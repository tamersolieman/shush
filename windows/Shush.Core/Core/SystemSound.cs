using System.Media;

namespace Shush.Core.Core;

/// <summary>Short tick/pop feedback on record start/stop. Mirrors the Mac's <c>NSSound(named:)</c> calls.</summary>
public static class SystemSound
{
    public static void Tick() => SystemSounds.Asterisk.Play();
    public static void Pop() => SystemSounds.Beep.Play();
}
