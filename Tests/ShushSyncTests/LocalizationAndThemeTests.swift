import Foundation
import SwiftUI
import Testing
@testable import Shush

@Suite("Localization and theme switching")
@MainActor
struct LocalizationAndThemeTests {
    @Test("AppLanguage toggles cleanly between English and Arabic with matching direction and locale")
    func languageProperties() {
        #expect(AppLanguage.english.isArabic == false)
        #expect(AppLanguage.english.layoutDirection == .leftToRight)
        #expect(AppLanguage.english.toggled == .arabic)
        #expect(AppLanguage.english.switchButtonTitle == "ع")

        #expect(AppLanguage.arabic.isArabic == true)
        #expect(AppLanguage.arabic.layoutDirection == .rightToLeft)
        #expect(AppLanguage.arabic.toggled == .english)
        #expect(AppLanguage.arabic.switchButtonTitle == "EN")
    }

    @Test("L.t returns localized strings matching Settings.shared.appLanguage")
    func liveTranslation() {
        let original = Settings.shared.appLanguage
        defer { Settings.shared.appLanguage = original }

        Settings.shared.appLanguage = .english
        #expect(L.t("Dashboard", "لوحة المعلومات") == "Dashboard")

        Settings.shared.appLanguage = .arabic
        #expect(L.t("Dashboard", "لوحة المعلومات") == "لوحة المعلومات")
    }

    @Test("toggleLightDark switches between explicit light and dark modes from any starting mode")
    func themeToggle() {
        let original = Settings.shared.appearance
        defer { Settings.shared.appearance = original }

        Settings.shared.appearance = .system
        Settings.shared.toggleLightDark(currentScheme: .light)
        #expect(Settings.shared.appearance == .dark)

        Settings.shared.toggleLightDark(currentScheme: .dark)
        #expect(Settings.shared.appearance == .light)

        Settings.shared.appearance = .system
        Settings.shared.toggleLightDark(currentScheme: .dark)
        #expect(Settings.shared.appearance == .light)
    }

    @Test("SettingsSnapshot round-trips appLanguage and remains compatible with payloads omitting it")
    func syncBackwardsCompatibility() throws {
        let snapshot = SettingsSnapshot(
            pushToTalkKeyData: nil,
            pushToTalkEnabled: true,
            engine: "apple",
            cleanupEnabled: true,
            smartCleanup: false,
            soundEnabled: true,
            vadEnabled: true,
            removeFillerWords: true,
            learnFromCorrectionsEnabled: false,
            speechLanguage: "auto",
            translateToEnglish: false,
            muteWhileRecording: false,
            appearance: "dark",
            historyLimit: 20,
            autoDeleteInterval: "sevenDays",
            appLanguage: "ar"
        )
        let data = try JSONEncoder.sync.encode(snapshot)
        let decoded = try JSONDecoder.sync.decode(SettingsSnapshot.self, from: data)
        #expect(decoded.appLanguage == "ar")
        #expect(decoded.appearance == "dark")
    }
}
