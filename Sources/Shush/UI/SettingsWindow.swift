import AppKit
import Carbon.HIToolbox
import FluidAudio
import ShushDictionary
import Speech
import SwiftUI

/// One settings page, as a destination under the sidebar's "Settings" group: the simple page,
/// then the three under "Advanced".
enum SettingsSection: String, CaseIterable, Identifiable {
    case simple, general, dictation, writing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .simple: "Simple"
        case .general: "General"
        case .dictation: "Dictation"
        case .writing: "Writing"
        }
    }

    var icon: String {
        switch self {
        case .simple: "bolt"
        case .general: "switch.2"
        case .dictation: "keyboard"
        case .writing: "sparkles"
        }
    }

    var isAdvanced: Bool { self != .simple }
}

/// The cards on one settings page.
private struct SettingsSectionContent: View {
    @Bindable var controller: DictationController
    let section: SettingsSection
    let openDictionary: () -> Void
    @State private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            switch section {
            case .simple:
                SimpleSection(settings: settings, openDictionary: openDictionary)
            case .general:
                SettingsCard(title: "App") { AppSection(settings: settings) }
                SettingsCard(title: "Account") { AccountSection(settings: settings) }
                SettingsCard(title: "History") { HistorySection(settings: settings) }
                SettingsCard(title: "About") { AboutSection() }
            case .dictation:
                SettingsCard(title: "How you dictate") {
                    DictationSection(controller: controller, settings: settings)
                }
                SettingsCard(title: "Speed and accuracy") { SpeedSection(settings: settings) }
                SettingsCard(title: "Sound") { AudioSection(settings: settings) }
                SettingsCard(title: "Language") { LanguageSection(settings: settings) }
            case .writing:
                SettingsCard(title: "While dictating") { WritingSection(settings: settings) }
                SettingsCard(title: "In other apps") { OtherAppsSection(settings: settings) }
                SettingsCard(title: "Your words") { DictionaryLinkRow(open: openDictionary) }
            }
        }
    }
}

struct SettingsSectionPage: View {
    @Bindable var controller: DictationController
    let section: SettingsSection
    let openDictionary: () -> Void

    var body: some View {
        ScrollView {
            SettingsSectionContent(controller: controller, section: section, openDictionary: openDictionary)
                .padding(DS.Space.panel)
        }
    }
}

/// The separate ⌘, window: the same four pages, one under the other.
struct SettingsPageView: View {
    @Bindable var controller: DictationController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.section) {
                ForEach(SettingsSection.allCases) { section in
                    VStack(alignment: .leading, spacing: DS.Space.base) {
                        Text(section.title)
                            .font(DS.Font.pageTitle)
                            .foregroundStyle(DS.Color.textPrimary)
                        SettingsSectionContent(controller: controller, section: section) {
                            AppRouter.shared.showDictionary = true
                            openWindow(id: "main")
                        }
                    }
                }
            }
            .padding(DS.Space.panel)
        }
    }
}

/// The standalone ⌘, window — a thin wrapper around `SettingsPageView` so both entry points
/// share one implementation.
struct SettingsWindow: View {
    @Bindable var controller: DictationController

    @State private var settings = Settings.shared

    var body: some View {
        SettingsPageView(controller: controller)
            .background(DS.Color.background)
            .frame(width: 640, height: 720)
            .preferredColorScheme(settings.appearance.colorScheme)
    }
}

// MARK: - Shared row scaffolding

/// A titled, bordered card holding a few related rows.
private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased())
                .font(DS.Font.sectionHeader)
                .foregroundStyle(DS.Color.textPrimary)
                .padding(.horizontal, DS.Space.base)
                .frame(height: 44, alignment: .leading)
            CardDivider()
            VStack(alignment: .leading, spacing: 0) {
                content
            }
        }
        .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.card)
                .strokeBorder(DS.Color.border, lineWidth: DS.Border.hairline)
        )
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var value: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: DS.Space.roomy) {
            Text(title)
                .font(DS.Font.label)
                .foregroundStyle(DS.Color.textPrimary)
            Spacer(minLength: DS.Space.roomy)
            control
        }
        .padding(.horizontal, DS.Space.base)
        .frame(height: 52)
    }
}

/// A settings row whose control is "value text + chevron" — the whole row opens a menu.
private struct MenuRow<MenuItems: View>: View {
    let title: String
    let value: String
    @ViewBuilder var menuItems: MenuItems

    var body: some View {
        SettingsRow(title: title) {
            Menu {
                menuItems
            } label: {
                HStack(spacing: DS.Space.tight) {
                    Text(value)
                        .font(DS.Font.value)
                        .foregroundStyle(DS.Color.textTertiary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DS.Color.textSecondary)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}

private struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(DS.Color.primary)
        }
    }
}

// MARK: - Simple

private struct SimpleSection: View {
    @Bindable var settings: Settings
    let openDictionary: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: DS.Space.roomy) {
            ForEach(SpeechPreset.allCases, id: \.self) { preset in
                PresetButton(preset: preset, isSelected: settings.preset == preset) {
                    settings.apply(preset)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            if let preset = settings.preset { settings.lastPreset = preset }
        }

        if settings.preset == nil {
            customNotice
        }

        SettingsCard(title: "Your words") { DictionaryLinkRow(open: openDictionary) }
    }

    private var customNotice: some View {
        HStack(spacing: DS.Space.roomy) {
            Text(customMessage)
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let last = settings.lastPreset {
                Button("Back to \(last.title)") { settings.apply(last) }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
            }
        }
        .padding(DS.Space.roomy)
        .background(DS.Color.warning.opacity(0.15), in: .rect(cornerRadius: DS.Radius.card))
    }

    private var customMessage: String {
        guard let last = settings.lastPreset else {
            return "Custom. Your current settings match neither Fast nor Accurate."
        }
        let changed = settings.presetValues.differences(from: last.values).joined(separator: ", ")
        return "Custom. You changed \(changed) in Advanced."
    }
}

private struct PresetButton: View {
    let preset: SpeechPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Space.snug) {
                HStack {
                    Text(preset.title)
                        .font(DS.Font.semibold(15))
                        .foregroundStyle(DS.Color.textPrimary)
                    Spacer()
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? DS.Color.primary : DS.Color.textTertiary)
                }
                Text(preset.summary)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(preset.typicalWait)
                    .font(DS.Font.bold(24))
                    .foregroundStyle(DS.Color.textPrimary)
                Text("typical wait after you release the key")
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            .padding(DS.Space.roomy)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.card)
                    .strokeBorder(isSelected ? DS.Color.primary : DS.Color.border, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DictionaryLinkRow: View {
    let open: () -> Void

    var body: some View {
        SettingsRow(title: "Dictionary") {
            Button(action: open) {
                HStack(spacing: DS.Space.tight) {
                    Text("Open")
                        .font(DS.Font.value)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(DS.Color.textSecondary)
            }
            .buttonStyle(.plain)
        }
        RowSubtitle("Words and replacements. The same list in Fast and Accurate.")
    }
}

// MARK: - App

private struct AppSection: View {
    @Bindable var settings: Settings

    var body: some View {
        ToggleRow(title: "Launch at Login", isOn: $settings.launchAtLogin)
        CardDivider()

        MenuRow(title: "Theme", value: settings.appearance.displayName) {
            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                Button(mode.displayName) { settings.appearance = mode }
            }
        }
    }
}

// MARK: - Dictation

private struct DictationSection: View {
    @Bindable var controller: DictationController
    @Bindable var settings: Settings

    @State private var recorder = KeyRecorder()
    @State private var isRecording = false

    var body: some View {
        SettingsRow(title: "Dictation Key") {
            HStack(spacing: DS.Space.snug) {
                Button {
                    beginRecording()
                } label: {
                    Text(isRecording ? "Press any key…" : settings.pushToTalkKey.displayName)
                        .font(DS.Font.value)
                        .foregroundStyle(isRecording ? DS.Color.primary : DS.Color.textTertiary)
                }
                .buttonStyle(.plain)
                if !isRecording, settings.pushToTalkKey != .default {
                    ResetButton {
                        settings.pushToTalkKey = .default
                        controller.reloadHotkey()
                    }
                }
            }
        }
        RowSubtitle("Escape cancels a recording.")
        CardDivider()

        MenuRow(title: "Recording", value: settings.pushToTalkEnabled ? "Hold the key" : "Press to start and stop") {
            Button("Hold the key") { settings.pushToTalkEnabled = true }
            Button("Press to start and stop") { settings.pushToTalkEnabled = false }
        }
    }

    private func beginRecording() {
        isRecording = true
        recorder.start { captured in
            isRecording = false
            guard captured.keyCode != Int64(kVK_Escape) else { return }
            settings.pushToTalkKey = captured
            controller.reloadHotkey()
        }
    }
}

// MARK: - Language

private struct LanguageSection: View {
    @Bindable var settings: Settings
    @State private var availableLocales: [Locale] = []

    private var cohereLanguages: [CohereAsrConfig.Language] {
        CohereAsrConfig.Language.allCases.sorted { $0.englishName < $1.englishName }
    }

    private var currentLabel: String {
        if settings.engine == .cohere {
            let code = String(settings.speechLanguage.prefix(2)).lowercased()
            return (CohereAsrConfig.Language(rawValue: code) ?? .english).englishName
        }
        return settings.speechLanguage == "auto" ? "Auto Detect" : displayName(for: settings.speechLanguage)
    }

    var body: some View {
        SettingsRow(title: "Language") {
            HStack(spacing: DS.Space.snug) {
                if settings.engine == .cohere {
                    MenuRow(title: "", value: currentLabel) {
                        ForEach(cohereLanguages, id: \.rawValue) { language in
                            Button(language.englishName) { settings.speechLanguage = language.rawValue }
                        }
                    }
                } else {
                    Menu {
                        Button("Auto Detect") { settings.speechLanguage = "auto" }
                        if !availableLocales.isEmpty { Divider() }
                        ForEach(availableLocales, id: \.identifier) { locale in
                            Button(displayName(for: locale.identifier)) {
                                settings.speechLanguage = locale.identifier
                            }
                        }
                    } label: {
                        HStack(spacing: DS.Space.tight) {
                            Text(currentLabel).font(DS.Font.value).foregroundStyle(DS.Color.textTertiary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(DS.Color.textSecondary)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                if settings.speechLanguage != "auto" {
                    ResetButton { settings.speechLanguage = "auto" }
                }
            }
        }
        CardDivider()

        ToggleRow(title: "Translate to English", isOn: $settings.translateToEnglish)
            .disabled(settings.speechLanguage == "auto")
            .opacity(settings.speechLanguage == "auto" ? 0.5 : 1)
        .task(id: settings.engine) {
            let locales = settings.engine == .appleDictionary
                ? await DictationTranscriber.supportedLocales
                : await SpeechTranscriber.supportedLocales
            availableLocales = locales.sorted { displayName(for: $0.identifier) < displayName(for: $1.identifier) }
        }
    }

    private func displayName(for identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier)?.capitalized ?? identifier
    }
}

// MARK: - Audio

private struct AudioSection: View {
    @Bindable var settings: Settings
    @State private var availableMicrophones: [MicrophoneDevice] = []

    private var currentMicName: String {
        guard let id = settings.microphoneDeviceID,
              let device = availableMicrophones.first(where: { $0.id == id })
        else { return "Default" }
        return device.name
    }

    var body: some View {
        SettingsRow(title: "Microphone") {
            HStack(spacing: DS.Space.snug) {
                Menu {
                    Button("Default") { settings.microphoneDeviceID = nil }
                    if !availableMicrophones.isEmpty { Divider() }
                    ForEach(availableMicrophones) { device in
                        Button(device.name) { settings.microphoneDeviceID = device.id }
                    }
                } label: {
                    HStack(spacing: DS.Space.tight) {
                        Text(currentMicName).font(DS.Font.value).foregroundStyle(DS.Color.textTertiary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DS.Color.textSecondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                if settings.microphoneDeviceID != nil {
                    ResetButton { settings.microphoneDeviceID = nil }
                }
            }
        }
        CardDivider()

        ToggleRow(title: "Mute While Recording", isOn: $settings.muteWhileRecording)
        CardDivider()

        ToggleRow(title: "Audio Feedback", isOn: $settings.soundEnabled)
            .task { availableMicrophones = MicrophoneDevices.available() }
    }
}

// MARK: - Speed and accuracy

private struct SpeedSection: View {
    @Bindable var settings: Settings

    private var cleanupName: String {
        if !settings.cleanupEnabled { return "Off" }
        return settings.smartCleanup ? "Smart (AI)" : "Basic"
    }

    var body: some View {
        MenuRow(title: "Speech Engine", value: settings.engine.displayName) {
            ForEach(SpeechEngineChoice.allCases, id: \.self) { choice in
                Button(choice.displayName) { settings.engine = choice }
            }
        }
        RowSubtitle(modelNote(settings.engine))
        CardDivider()

        MenuRow(title: "Cleanup", value: cleanupName) {
            Button("Smart (AI)") {
                settings.cleanupEnabled = true
                settings.smartCleanup = true
            }
            .disabled(!FoundationModelFormatter.isAvailable)
            Button("Basic") {
                settings.cleanupEnabled = true
                settings.smartCleanup = false
            }
            Button("Off") { settings.cleanupEnabled = false }
        }
        RowSubtitle(
            FoundationModelFormatter.unavailableReason
                ?? "Smart uses Apple Intelligence on this Mac. Basic uses fixed rules. The dictionary runs either way."
        )
        CardDivider()

        ToggleRow(title: "Remove Filler Words", isOn: $settings.removeFillerWords)
        CardDivider()

        ToggleRow(title: "Skip Silence", isOn: $settings.vadEnabled)
        RowSubtitle("Filters silence out of recordings.")
    }

    private func modelNote(_ choice: SpeechEngineChoice) -> String {
        switch choice {
        case .apple: "Apple's on-device transcriber. Streams text while you speak; no download."
        case .appleDictionary: "Apple's dictation engine. Listens for your dictionary words; no live text."
        case .cohere: "Cohere Transcribe. Covers Arabic and 13 other languages. Resolves on release."
        }
    }
}

// MARK: - Writing

private struct WritingSection: View {
    @Bindable var settings: Settings

    var body: some View {
        ToggleRow(title: "Polish Writing", isOn: $settings.polishWriting)
        RowSubtitle("Fixes grammar and tightens phrasing. It may reword you. Needs Smart cleanup.")
        CardDivider()

        ToggleRow(title: "Check Words in Context", isOn: $settings.checkWhenItFits)
        RowSubtitle("For dictionary words set to \u{201C}When it fits\u{201D}, reads the sentence before replacing. Off leaves them as heard.")
        CardDivider()

        ToggleRow(title: "Learn From Corrections", isOn: $settings.learnFromCorrectionsEnabled)
        RowSubtitle(
            "After Shush types something, watch briefly for you fixing a word by hand and "
                + "offer to save it. This reads text from the app you dictated into."
        )
    }
}

private struct OtherAppsSection: View {
    @Bindable var settings: Settings

    var body: some View {
        ToggleRow(title: "Icon on Selected Text", isOn: $settings.selectionIcon)
        RowSubtitle(
            "Shows a Shush button after you select text in another app, to rewrite it. "
                + "Control + Command + R works with this off."
        )
    }
}

// MARK: - History

private struct HistorySection: View {
    @Bindable var settings: Settings

    var body: some View {
        MenuRow(title: "Keep Transcripts For", value: settings.autoDeleteInterval.displayName) {
            ForEach(AutoDeleteInterval.allCases, id: \.self) { interval in
                Button(interval.displayName) { settings.autoDeleteInterval = interval }
            }
        }
        RowSubtitle("Only the text is saved, never the audio.")
        CardDivider()

        SettingsRow(title: "History Limit") {
            HStack(spacing: DS.Space.snug) {
                Stepper(value: $settings.historyLimit, in: 1...1000) {
                    Text("\(settings.historyLimit)")
                        .font(DS.Font.value)
                        .foregroundStyle(DS.Color.textPrimary)
                        .frame(width: 32, alignment: .trailing)
                }
                Text("entries")
                    .font(DS.Font.value)
                    .foregroundStyle(DS.Color.textTertiary)
            }
        }
    }
}

// MARK: - Account

private struct AccountSection: View {
    @Bindable var settings: Settings
    @State private var auth = GoogleAuthService.shared
    @State private var isConnecting = false
    @State private var connectError: String?

    var body: some View {
        if let email = settings.googleAccountEmail {
            SettingsRow(title: "Signed In") {
                Text(email)
                    .font(DS.Font.value)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            CardDivider()

            if auth.needsReconnect {
                SettingsRow(title: "Sign-in expired") {
                    Button(isConnecting ? "Connecting…" : "Reconnect") { connect() }
                        .buttonStyle(.plain)
                        .font(DS.Font.button)
                        .foregroundStyle(DS.Color.primary)
                        .disabled(isConnecting)
                }
                RowSubtitle("Google ended this sign-in, so nothing is syncing. Reconnect to resume — nothing on this Mac was lost.", isError: true)
                if let connectError { RowSubtitle(connectError, isError: true) }
                CardDivider()
            }

            ToggleRow(title: "Sync Settings, Dictionary, Snippets, Transcripts & Stats", isOn: $settings.syncEnabled)
            RowSubtitle("Synced via a private, app-only folder in your Google Drive.")
            CardDivider()

            SettingsRow(title: "Last Synced") {
                Button("Sync Now") { Task { await SyncEngine.shared.syncNow() } }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
            }
            RowSubtitle(lastSyncSubtitle, isError: settings.lastSyncError != nil)
            CardDivider()

            SettingsRow(title: "Disconnect") {
                Button("Disconnect") { Task { await auth.disconnect() } }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.danger)
            }
        } else {
            SettingsRow(title: "Google Account") {
                Button(isConnecting ? "Connecting…" : "Connect") { connect() }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(DS.Color.primary)
                    .disabled(isConnecting)
            }
            RowSubtitle("Sync Settings, Dictionary, Snippets, Transcripts and lifetime stats across your Macs via a private, app-only Drive folder.")
            if let connectError { RowSubtitle(connectError, isError: true) }
        }
    }

    private func connect() {
        Task {
            isConnecting = true
            defer { isConnecting = false }
            do {
                try await auth.signIn()
                connectError = nil
            } catch {
                connectError = error.localizedDescription
            }
        }
    }

    private var lastSyncSubtitle: String {
        if let error = settings.lastSyncError {
            return "Sync failed: \(error)"
        }
        if let date = settings.lastSyncDate {
            return "Synced \(date.formatted(.relative(presentation: .named)))"
        }
        return "Not synced yet"
    }
}

// MARK: - About

private struct AboutSection: View {
    @State private var showChangelog = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    var body: some View {
        SettingsRow(title: "Version") {
            Button("v\(appVersion) ›") { showChangelog = true }
                .buttonStyle(.plain)
                .font(DS.Font.button)
                .foregroundStyle(DS.Color.primary)
                .help("View the changelog")
                .sheet(isPresented: $showChangelog) {
                    ChangelogSheet(currentVersion: appVersion)
                }
        }
        CardDivider()

        SettingsRow(title: "Website") {
            Button("Visit website") {
                NSWorkspace.shared.open(URL(string: "https://www.tamersolieman.com")!)
            }
            .buttonStyle(.plain)
            .font(DS.Font.button)
            .foregroundStyle(DS.Color.primary)
        }
        CardDivider()

        SettingsRow(title: "App Data Folder") {
            Button("Open") { NSWorkspace.shared.activateFileViewerSelecting([RunLog.directory]) }
                .buttonStyle(.plain)
                .font(DS.Font.button)
                .foregroundStyle(DS.Color.primary)
                .help(RunLog.directory.path)
        }
        CardDivider()

        SettingsRow(title: "Grammar Checker") {
            Text("Harper (Apache 2.0)")
                .font(DS.Font.value)
                .foregroundStyle(DS.Color.textTertiary)
        }
        RowSubtitle("By Automattic. The licence is included in the app.")
    }
}

private struct ReleaseNote: Identifiable {
    let version: String
    let changes: [String]
    var id: String { version }

    static let all: [ReleaseNote] = [
        ReleaseNote(
            version: "0.12.1",
            changes: [
                "Arabic: dictionary words are matched with attached letters and any alef form.",
                "Arabic: spoken corrections of times, numbers and days are applied.",
            ]
        ),
        ReleaseNote(
            version: "0.12.0",
            changes: [
                "Arabic dictation with live text, on your Mac. The model (33 MB) downloads the first time.",
                "Switch language while dictating: click EN or ع in the floating bar, or tap Space while holding your key.",
            ]
        ),
        ReleaseNote(
            version: "0.11.10",
            changes: [
                "Shush now tells you when a newer version is out, with a Download button in the main window and the menu bar menu.",
            ]
        ),
        ReleaseNote(
            version: "0.11.9",
            changes: [
                "Simpler Settings: choose Fast or Accurate, with the rest on three Advanced pages.",
                "Accurate uses Apple's dictation engine, which listens for your dictionary words. It shows no live text.",
                "More spoken \"sorry\" corrections are applied without AI.",
                "The start of a recording is no longer cut off.",
                "Parakeet is removed. Smart cleanup and Polish are now off unless you turn them on.",
                "Fixed a false \"unsafe\" error when rewriting selected text.",
            ]
        ),
        ReleaseNote(
            version: "0.11.8",
            changes: [
                "Rewrite selected text in five tones, with a preview: from the Services menu or Control + Command + R.",
                "Optional \"Icon on Selected Text\" setting (off by default) shows a Shush button beside a selection.",
                "The rewrite window closes on a click outside it or Escape.",
            ]
        ),
        ReleaseNote(
            version: "0.11.7",
            changes: [
                "New \"Check grammar\" button on a transcript: spelling and grammar checked on your Mac by Harper, with suggested fixes.",
                "Harper is included in the app, so the download is larger.",
            ]
        ),
        ReleaseNote(
            version: "0.11.6",
            changes: [
                "Dictionary words can be \"When it fits\": Apple's on-device model reads the sentence before replacing, so an everyday word is left alone when you mean it.",
                "A notice after such a change offers \"Keep original\".",
            ]
        ),
        ReleaseNote(
            version: "0.11.5",
            changes: [
                "Dictionary words can have several \"Heard as\" spellings and a note, and they are now applied before cleanup.",
                "New \"Fix a word\" button on a transcript: pick one or more misheard words, type the right one, and Shush remembers it.",
                "Smart Cleanup is faster and catches clear self-corrections such as \"Monday, sorry, Tuesday\".",
            ]
        ),
        ReleaseNote(
            version: "0.11.4",
            changes: [
                "Smart Cleanup is stricter about replies: a question you dictate has to come back as a question, otherwise the basic cleanup is used instead of typing an answer.",
                "Basic cleanup no longer leaves a stray comma when a trailing \"um\" or \"uh\" is removed (\"I think so, um\" becomes \"I think so.\").",
                "Basic cleanup keeps a deliberate \"that that\" instead of collapsing it.",
            ]
        ),
        ReleaseNote(
            version: "0.11.3",
            changes: [
                "Smart Cleanup (on-device AI) is now enabled by default, removing pause-induced stray commas and conversational fluff while rephrasing broken sentences cleanly.",
                "Fixed crashes in Accessibility observation/injection and panel dismissal callbacks (`CFGetTypeID` guards and safe main-actor dispatch).",
                "Tightened cleanup guard and fallback rules to preserve genuine phrases and backwards-compatible settings sync.",
                "Increased VAD silence tail (1.5s streaming / 0.6s batch) to reduce mid-sentence comma breaks.",
            ]
        ),
        ReleaseNote(
            version: "0.11.2",
            changes: [
                "Self-correction with \"sorry\": saying \"sorry\" mid-dictation (e.g. \"meet at 3, sorry, 4\") discards the retracted phrase and keeps the correction, while preserving genuine apologies.",
                "More reliable \"Save correction?\" toast: detects 1–2 character edits in fields that already contain text, stays visible for 15 seconds, and pauses auto-dismiss while hovered.",
                "Added this changelog view when clicking the version badge in Settings → About.",
            ]
        ),
        ReleaseNote(
            version: "0.11.1",
            changes: [
                "Waits for a brief typing pause before reading a hand-correction so partial edits aren't misread.",
            ]
        ),
        ReleaseNote(
            version: "0.11.0",
            changes: [
                "Self-healing Google Drive sync and cross-Mac transcript syncing.",
            ]
        ),
        ReleaseNote(
            version: "0.10.0",
            changes: [
                "Added Snippets: spoken cues expand to saved text verbatim.",
            ]
        ),
    ]
}

private struct ChangelogSheet: View {
    let currentVersion: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.roomy) {
            HStack {
                VStack(alignment: .leading, spacing: DS.Space.hair) {
                    Text("Changelog")
                        .font(DS.Font.pageTitle)
                        .foregroundStyle(DS.Color.textPrimary)
                    Text("Shush v\(currentVersion)")
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.Color.textTertiary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.plain)
                    .font(DS.Font.button)
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Space.roomy)
                    .frame(height: 30)
                    .background(DS.Color.primary, in: .rect(cornerRadius: DS.Radius.control))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.base) {
                    ForEach(ReleaseNote.all) { note in
                        VStack(alignment: .leading, spacing: DS.Space.snug) {
                            HStack(spacing: DS.Space.snug) {
                                Text("v\(note.version)")
                                    .font(DS.Font.label)
                                    .foregroundStyle(DS.Color.textPrimary)
                                if note.version == currentVersion {
                                    Text("Current")
                                        .font(DS.Font.meta)
                                        .foregroundStyle(DS.Color.primary)
                                        .padding(.horizontal, DS.Space.snug)
                                        .padding(.vertical, DS.Space.hair)
                                        .background(DS.Color.primaryLight, in: .rect(cornerRadius: DS.Radius.pill))
                                }
                            }

                            VStack(alignment: .leading, spacing: DS.Space.tight) {
                                ForEach(note.changes, id: \.self) { change in
                                    HStack(alignment: .top, spacing: DS.Space.snug) {
                                        Text("•")
                                            .font(DS.Font.body)
                                            .foregroundStyle(DS.Color.textTertiary)
                                        Text(change)
                                            .font(DS.Font.body)
                                            .foregroundStyle(DS.Color.textSecondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                        .padding(DS.Space.roomy)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DS.Color.surface, in: .rect(cornerRadius: DS.Radius.card))
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.Radius.card)
                                .strokeBorder(DS.Color.border, lineWidth: DS.Border.hairline)
                        )
                    }
                }
            }
        }
        .padding(DS.Space.section)
        .frame(width: 480, height: 420)
        .background(DS.Color.background)
    }
}

private struct RowSubtitle: View {
    let text: String
    let isError: Bool
    init(_ text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }

    var body: some View {
        HStack {
            Text(text)
                .font(DS.Font.meta)
                .foregroundStyle(isError ? DS.Color.danger : DS.Color.textTertiary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Space.base)
        .padding(.bottom, DS.Space.base)
    }
}

// MARK: - Small shared pieces

private struct CardDivider: View {
    var body: some View {
        Rectangle().fill(DS.Color.divider).frame(height: DS.Border.hairline)
    }
}

private struct ResetButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.Color.textSecondary)
        }
        .buttonStyle(.plain)
        .help("Reset to default")
    }
}
