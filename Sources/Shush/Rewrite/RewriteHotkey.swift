import AppKit
import Carbon.HIToolbox

/// Control + Command + R opens the rewrite preview for whatever is selected, for the apps that
/// don't offer Services.
///
/// A registered hot key, so Shush is only told about this one combination.
@MainActor
final class RewriteHotkey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var opening = false

    func start() {
        guard hotKey == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, context in
                guard let context else { return noErr }
                let owner = Unmanaged<RewriteHotkey>.fromOpaque(context).takeUnretainedValue()
                // Carbon delivers these on the main thread. Not `MainActor.assumeIsolated`, which has
                // crashed from a callback like this one (see `HotkeyMonitor`).
                dispatchPrecondition(condition: .onQueue(.main))
                let openOnMain: @MainActor () -> Void = { owner.open() }
                unsafeBitCast(openOnMain, to: (() -> Void).self)()
                return noErr
            },
            1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)

        let id = EventHotKeyID(signature: OSType(0x5348_5553) /* SHUS */, id: 1)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_R), UInt32(controlKey | cmdKey), id, GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { Log.app.error("rewrite shortcut not registered (\(status, privacy: .public))") }
    }

    private func open() {
        guard !opening else { return }
        opening = true
        let app = NSWorkspace.shared.frontmostApplication
        Task { @MainActor in
            defer { opening = false }
            // The keys are usually still down; wait so they don't mix into the ⌘C.
            for _ in 0..<50 where !NSEvent.modifierFlags.intersection([.control, .command]).isEmpty {
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard let text = await SelectionReplacer.copiedSelection(),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                NSSound.beep()
                return
            }
            RewritePanel.show(text, from: app)
        }
    }
}
