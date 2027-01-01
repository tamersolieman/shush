import AppKit
import ShushDictionary
import SwiftUI

@main
struct ShushApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Scene {
        // The main window. A `Window` rather than a `WindowGroup`: this app has one front
        // panel, and letting ⌘N spawn a second copy of a tape deck makes no sense.
        Window("Shush", id: "main") {
            MainWindow(controller: delegate.controller)
                // Hands the delegate a way to reopen this window/settings from the status
                // item — `openWindow`/`openSettings` only exist in SwiftUI's environment,
                // not in AppKit code.
                .onAppear {
                    delegate.openMainWindow = { openWindow(id: "main") }
                    delegate.openSettingsWindow = { openSettings() }
                }
        }
        .defaultSize(width: 860, height: 620)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button(L.t("Reveal Dictionary File", "إظهار ملف القاموس")) {
                    NSWorkspace.shared.activateFileViewerSelecting([DictionaryStore.fileURL])
                }
            }
        }

        // Fully qualified: this app has its own `Settings` type, which otherwise shadows
        // SwiftUI's settings scene.
        SwiftUI.Settings {
            SettingsWindow(controller: delegate.controller)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let controller = DictationController()
    private var hud: HUDPanel?
    private var stateObservation: NSObjectProtocol?
    /// Owns the live toast so it isn't deallocated out from under itself — `CorrectionWatcher`
    /// only hands back a detected correction, it doesn't own any UI.
    private var correctionToast: CorrectionToastPanel?
    private let rewriteService = RewriteService()
    private let rewriteHotkey = RewriteHotkey()
    private var statusItem: NSStatusItem?
    /// Hidden until there is a newer version to download.
    private let updateMenuItem = NSMenuItem(title: "", action: #selector(downloadUpdate), keyEquivalent: "")
    private let openMenuItem = NSMenuItem(title: "", action: #selector(openShush), keyEquivalent: "")
    private let settingsMenuItem = NSMenuItem(title: "", action: #selector(openSettings), keyEquivalent: ",")
    private let quitMenuItem = NSMenuItem(title: "", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    /// Set by `ShushApp` once the main window's `onAppear` has fired — AppKit code has no
    /// direct access to SwiftUI's `openWindow`/`openSettings` environment actions.
    var openMainWindow: (() -> Void)?
    var openSettingsWindow: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A regular app now: dock icon, app menu, standard windows. The HUD is still a
        // non-activating panel, so dictating into another app never steals its focus — that
        // property belongs to the panel, not to the activation policy.
        NSApp.setActivationPolicy(.regular)
        Settings.shared.applyAppAppearance()
        NSApp.servicesProvider = rewriteService
        NSUpdateDynamicServices()
        rewriteHotkey.start()
        SelectionIcon.shared.setEnabled(Settings.shared.selectionIcon)

        hud = HUDPanel(controller: controller)
        setUpStatusItem()

        if !controller.activate() {
            Permissions.promptForAccessibility()
            // The tap can only be created once the user grants Accessibility, and there's
            // no notification for that — poll until it takes.
            retryActivation()
        }

        // Write the dashboard up front so the menu item always opens something, even
        // before the first dictation.
        RunLog.regenerate()

        // No-ops until the user has signed in and turned sync on.
        SyncEngine.shared.start()

        UpdateChecker.shared.start()

        CorrectionWatcher.shared.onCorrectionDetected = { [weak self] correction, element in
            guard let self else { return }
            self.correctionToast?.dismiss()
            let toast = CorrectionToastPanel(
                correction: correction,
                onSave: {
                    var entry = DictionaryEntry.correction(hear: correction.hear, write: correction.write)
                    entry.onlyWhenFits = EverydayWord.matches(correction.hear)
                    DictionaryStore.shared.add(entry)
                },
                onDismiss: {}
            )
            self.correctionToast = toast
            toast.present(near: element)
        }

        controller.onFitChanges = { [weak self] notice in
            guard let self else { return }
            self.correctionToast?.dismiss()
            let toast = CorrectionToastPanel(fit: notice)
            self.correctionToast = toast
            toast.presentNearFocus()
        }

        // Cohere's model is slow to load, so warm it now rather than on the first dictation.
        if Settings.shared.engine == .cohere, CohereModels.isDownloaded {
            Task.detached(priority: .utility) {
                _ = try? await CohereModels.shared.loaded()
            }
        }

        observeState()
        Log.app.info("Shush ready — hold \(Settings.shared.pushToTalkKey.displayName) to dictate")
    }

    /// `shush://clear`, used by the legacy HTML dashboard.  Google sign-in's redirect doesn't
    /// come through here — it's a local loopback HTTP listener, not this URL scheme (see
    /// `LoopbackRedirectServer`).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "shush" {
            switch url.host {
            case "clear":
                confirmClearHistory()
            default:
                break
            }
        }
    }

    /// Any web page can open a `shush://` link, so history is never deleted without asking.
    private func confirmClearHistory() {
        let alert = NSAlert()
        alert.messageText = L.t("Delete all transcripts?", "حذف كل النصوص؟")
        alert.informativeText = L.t("A link asked Shush to clear its history. This can't be undone.",
                                    "طلب رابط من شُوش مسح السجل. لا يمكن التراجع عن ذلك.")
        alert.addButton(withTitle: L.t("Cancel", "إلغاء"))
        alert.addButton(withTitle: L.t("Delete", "حذف")).hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { RunLog.clear() }
    }

    /// This is a menu-bar-first app — closing the main window should leave the hotkey and
    /// status item running, not quit. Only `Quit Shush` (menu or ⌘Q) actually terminates.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Dock icon click with no visible windows — reopens the main window the same way the
    /// status item's "Open Shush" does.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            openMainWindow?()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.deactivate()
    }

    /// Shows and hides the HUD, and dims the status item icon, in step with the
    /// controller's state.
    private func observeState() {
        withObservationTracking {
            _ = controller.state
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.controller.state.showsHUD {
                    self.hud?.present()
                } else {
                    self.hud?.dismiss()
                }
                self.statusItem?.button?.alphaValue = self.controller.state.isActive ? 1 : 0.55
                self.observeState()
            }
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = StatusBarIcon.image ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
            image?.isTemplate = true
            button.image = image
            button.alphaValue = controller.state.isActive ? 1 : 0.55
        }
        item.menu = buildStatusMenu()
        statusItem = item
    }

    /// Just "Open Shush" / "Settings" / "Quit" for now — room to grow, but the app's real
    /// controls live in the main window, not buried in a menu-bar dropdown.
    private func buildStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.font = DS.Font.menu()

        updateMenuItem.target = self
        updateMenuItem.isHidden = true
        menu.addItem(updateMenuItem)

        openMenuItem.target = self
        menu.addItem(openMenuItem)

        settingsMenuItem.target = self
        menu.addItem(settingsMenuItem)

        menu.addItem(.separator())
        menu.addItem(quitMenuItem)

        refreshStatusMenuTitles()
        return menu
    }

    private func refreshStatusMenuTitles() {
        let openTitle = L.t("Open Shush", "فتح شُوش")
        openMenuItem.title = openTitle
        openMenuItem.attributedTitle = NSAttributedString(
            string: openTitle, attributes: [.font: DS.Font.menu(bold: true)])
        settingsMenuItem.title = L.t("Settings…", "الإعدادات…")
        quitMenuItem.title = L.t("Quit Shush", "إنهاء شُوش")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshStatusMenuTitles()
        let version = UpdateChecker.shared.availableVersion
        updateMenuItem.title = version.map { L.t("Download Shush \($0)…", "تنزيل شُوش \($0)…") } ?? ""
        updateMenuItem.isHidden = version == nil
    }

    @objc private func downloadUpdate() {
        UpdateChecker.shared.download()
    }

    @objc private func openShush() {
        NSApp.activate(ignoringOtherApps: true)
        openMainWindow?()
    }

    @objc private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        openSettingsWindow?()
    }

    private func retryActivation() {
        Task { @MainActor in
            while !Permissions.hasAccessibility {
                try? await Task.sleep(for: .seconds(1))
            }
            controller.activate()
            Log.app.info("Accessibility granted — hotkey armed")
        }
    }
}
