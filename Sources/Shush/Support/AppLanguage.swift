import AppKit
import SwiftUI

/// The app's interface language, switched live without relaunching.
enum AppLanguage: String, CaseIterable, Sendable {
    case english = "en"
    case arabic = "ar"

    var isArabic: Bool { self == .arabic }

    var layoutDirection: LayoutDirection {
        isArabic ? .rightToLeft : .leftToRight
    }

    var locale: Locale {
        Locale(identifier: isArabic ? "ar" : "en_US")
    }

    var displayName: String {
        switch self {
        case .english: "English"
        case .arabic: "العربية"
        }
    }

    var toggled: AppLanguage {
        isArabic ? .english : .arabic
    }

    /// The label on the quick language switch button — shows the other language you switch to.
    var switchButtonTitle: String {
        isArabic ? "EN" : "ع"
    }
}

/// Live UI string lookup tied to `Settings.shared.appLanguage` so SwiftUI views re-render
/// immediately when the user switches between English and Arabic.
@MainActor
enum L {
    static var isArabic: Bool { Settings.shared.appLanguage.isArabic }
    static var language: AppLanguage { Settings.shared.appLanguage }

    static func t(_ english: String, _ arabic: String) -> String {
        Settings.shared.appLanguage.isArabic ? arabic : english
    }
}
