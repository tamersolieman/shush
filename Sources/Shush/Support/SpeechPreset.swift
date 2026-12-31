import Foundation

/// The two choices on the simple Settings page. Each one sets everything that affects how
/// long a dictation takes and how accurate it is, and nothing else: key, microphone, sounds,
/// theme, sync, history and language are never touched.
///
/// Accurate uses Apple's dictation engine, the one that listens for dictionary words, and
/// checks "When it fits" words against the sentence. Fast keeps the streaming engine. Neither
/// uses AI cleanup, which took over 3 s. Change the presets here.
enum SpeechPreset: String, CaseIterable, Sendable {
    case fast
    case accurate

    struct Values: Equatable, Sendable {
        var engine: SpeechEngineChoice
        var cleanupEnabled: Bool
        var smartCleanup: Bool
        var polishWriting: Bool
        var removeFillerWords: Bool
        var vadEnabled: Bool
        var checkWhenItFits: Bool

        /// The names, as shown in Advanced, of whatever differs from `other`.
        func differences(from other: Values) -> [String] {
            var names: [String] = []
            if engine != other.engine { names.append("Speech engine") }
            if cleanupEnabled != other.cleanupEnabled || smartCleanup != other.smartCleanup {
                names.append("Cleanup")
            }
            if polishWriting != other.polishWriting { names.append("Polish writing") }
            if removeFillerWords != other.removeFillerWords { names.append("Remove filler words") }
            if vadEnabled != other.vadEnabled { names.append("Skip silence") }
            if checkWhenItFits != other.checkWhenItFits { names.append("Check words in context") }
            return names
        }

        @MainActor
        func localizedDifferences(from other: Values) -> [String] {
            var names: [String] = []
            if engine != other.engine { names.append(L.t("Speech engine", "محرك الكلام")) }
            if cleanupEnabled != other.cleanupEnabled || smartCleanup != other.smartCleanup {
                names.append(L.t("Cleanup", "التنقيح"))
            }
            if polishWriting != other.polishWriting { names.append(L.t("Polish writing", "تحسين الصياغة")) }
            if removeFillerWords != other.removeFillerWords { names.append(L.t("Remove filler words", "إزالة كلمات التردد")) }
            if vadEnabled != other.vadEnabled { names.append(L.t("Skip silence", "تخطي الصمت")) }
            if checkWhenItFits != other.checkWhenItFits { names.append(L.t("Check words in context", "فحص الكلمات في السياق")) }
            return names
        }
    }

    var values: Values {
        switch self {
        case .fast:
            Values(engine: .apple, cleanupEnabled: true, smartCleanup: false,
                   polishWriting: false, removeFillerWords: true, vadEnabled: true,
                   checkWhenItFits: false)
        case .accurate:
            Values(engine: .appleDictionary, cleanupEnabled: true, smartCleanup: false,
                   polishWriting: false, removeFillerWords: true, vadEnabled: true,
                   checkWhenItFits: true)
        }
    }

    var title: String {
        switch self {
        case .fast: "Fast"
        case .accurate: "Accurate"
        }
    }

    @MainActor
    var localizedTitle: String {
        switch self {
        case .fast: L.t("Fast", "سريع")
        case .accurate: L.t("Accurate", "دقيق")
        }
    }

    var summary: String {
        switch self {
        case .fast: "Your words, tidied by fixed rules."
        case .accurate: "Listens for your dictionary words."
        }
    }

    @MainActor
    var localizedSummary: String {
        switch self {
        case .fast: L.t("Your words, tidied by fixed rules.", "كلماتك مُرتّبة وفق قواعد ثابتة وسريعة.")
        case .accurate: L.t("Listens for your dictionary words.", "ينتبه لكلمات القاموس الخاص بك بدقة أعلى.")
        }
    }

    /// Typical time to recognise speech after releasing the key.
    var typicalWait: String {
        switch self {
        case .fast: "≈ 0.2 s"
        case .accurate: "≈ 0.2 s"
        }
    }

    static func matching(_ values: Values) -> SpeechPreset? {
        allCases.first { $0.values == values }
    }
}
