import CoreAudio
import Foundation

/// Mutes and restores the default output device — used to keep a recording from picking up
/// whatever's currently playing.
enum SystemAudio {
    /// Mutes the default output.
    ///
    /// - Returns: the device to unmute afterwards, or nil when there is nothing to restore:
    ///   no mute control, or the user had muted it already.
    static func muteOutput() -> AudioDeviceID? {
        guard let device = defaultOutputDevice() else { return nil }
        var address = muteAddress
        guard AudioObjectHasProperty(device, &address) else {
            Log.audio.info("default output device has no mute control — skipping")
            return nil
        }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr, value == 0
        else { return nil }
        return set(muted: true, on: device) ? device : nil
    }

    /// Takes the device that was muted, since the default may have changed meanwhile.
    static func unmute(_ device: AudioDeviceID) {
        _ = set(muted: false, on: device)
    }

    private static var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func set(muted: Bool, on device: AudioDeviceID) -> Bool {
        var address = muteAddress
        var value: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(device, &address, 0, nil, size, &value) == noErr
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(0)
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceID
        )
        return status == noErr ? deviceID : nil
    }
}
