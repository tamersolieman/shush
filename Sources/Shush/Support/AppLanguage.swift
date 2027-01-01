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

/// The forms an Arabic noun takes after a number.
struct ArabicNoun: Sendable {
    /// For 1 and 2, which are said without the number.
    let one: String
    let two: String
    /// For 3–10 (and 103–110, and so on).
    let few: String
    /// For 11–99.
    let many: String
    /// For 0, 100, 101, 102 and so on.
    let other: String

    /// - Parameter number: how to write `n`, when it isn't just its digits.
    func counted(_ n: Int, number: String? = nil) -> String {
        let number = number ?? String(n)
        if n == 1 { return one }
        if n == 2 { return two }
        return switch n % 100 {
        case 3...10: "\(number) \(few)"
        case 11...99: "\(number) \(many)"
        default: "\(number) \(other)"
        }
    }

    static let words = ArabicNoun(one: "كلمة واحدة", two: "كلمتان", few: "كلمات", many: "كلمة", other: "كلمة")
    /// After a preposition or in a construct, where the dual ends in ـين.
    static let ofWords = ArabicNoun(one: "كلمة واحدة", two: "كلمتين", few: "كلمات", many: "كلمة", other: "كلمة")
    static let days = ArabicNoun(one: "يوم واحد", two: "يومان", few: "أيام", many: "يوماً", other: "يوم")
    static let ofDays = ArabicNoun(one: "يوم واحد", two: "يومين", few: "أيام", many: "يوماً", other: "يوم")
    static let sessions = ArabicNoun(one: "جلسة واحدة", two: "جلستان", few: "جلسات", many: "جلسة", other: "جلسة")
    static let fixes = ArabicNoun(one: "تصحيح واحد", two: "تصحيحان", few: "تصحيحات", many: "تصحيحاً", other: "تصحيح")
    static let apps = ArabicNoun(one: "تطبيق واحد", two: "تطبيقان", few: "تطبيقات", many: "تطبيقاً", other: "تطبيق")
    static let snippets = ArabicNoun(one: "مقتطف واحد", two: "مقتطفان", few: "مقتطفات", many: "مقتطفاً", other: "مقتطف")
    static let ofSnippets = ArabicNoun(one: "مقتطف واحد", two: "مقتطفين", few: "مقتطفات", many: "مقتطفاً", other: "مقتطف")
}

extension L {
    /// "1 day", "2 days": the English count of a noun whose plural only adds an "s".
    static func english(_ n: Int, _ noun: String, number: String? = nil) -> String {
        "\(number ?? String(n)) \(noun)\(n == 1 ? "" : "s")"
    }
}
