import Foundation

/// The two choices on the simple Settings page. Each one sets everything that affects how
/// long a dictation takes and how accurate it is, and nothing else: key, microphone, sounds,
/// theme, sync, history and language are never touched.
///
/// Both use Apple's engine, the one that listens for dictionary words. Accurate also checks
/// "When it fits" words against the sentence and fixes clear mistakes with Harper. Neither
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
        var fixGrammar: Bool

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
            if fixGrammar != other.fixGrammar { names.append("Fix clear mistakes") }
            return names
        }
    }

    var values: Values {
        switch self {
        case .fast:
            Values(engine: .apple, cleanupEnabled: true, smartCleanup: false,
                   polishWriting: false, removeFillerWords: true, vadEnabled: true,
                   checkWhenItFits: false, fixGrammar: false)
        case .accurate:
            Values(engine: .apple, cleanupEnabled: true, smartCleanup: false,
                   polishWriting: false, removeFillerWords: true, vadEnabled: true,
                   checkWhenItFits: true, fixGrammar: true)
        }
    }

    var title: String {
        switch self {
        case .fast: "Fast"
        case .accurate: "Accurate"
        }
    }

    var summary: String {
        switch self {
        case .fast: "Your words, tidied by fixed rules."
        case .accurate: "Also checks words in context and fixes clear mistakes."
        }
    }

    /// Typical time to recognise speech after releasing the key.
    var typicalWait: String {
        switch self {
        case .fast: "≈ 0.2 s"
        case .accurate: "≈ 0.5 s"
        }
    }

    static func matching(_ values: Values) -> SpeechPreset? {
        allCases.first { $0.values == values }
    }
}
