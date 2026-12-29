import Foundation

/// The two choices on the simple Settings page. Each one sets everything that affects how
/// long a dictation takes and how accurate it is, and nothing else: key, microphone, sounds,
/// theme, sync, history and language are never touched.
///
/// The engines and times are proposals until both are measured on a real Mac. Change them here.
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
            return names
        }
    }

    var values: Values {
        switch self {
        case .fast:
            Values(engine: .apple, cleanupEnabled: true, smartCleanup: false,
                   polishWriting: false, removeFillerWords: true, vadEnabled: true)
        case .accurate:
            Values(engine: .parakeet, cleanupEnabled: true, smartCleanup: true,
                   polishWriting: false, removeFillerWords: true, vadEnabled: true)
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
        case .accurate: "Stronger engine and AI punctuation."
        }
    }

    /// Target wait after releasing the key.
    var targetWait: String {
        switch self {
        case .fast: "≈ 0.5 s"
        case .accurate: "≈ 1.5 s"
        }
    }

    /// How long AI cleanup may take before the fixed rules are used instead.
    static let accurateAITimeout: Duration = .seconds(2)
    static let customAITimeout: Duration = .seconds(4)

    static func matching(_ values: Values) -> SpeechPreset? {
        allCases.first { $0.values == values }
    }
}
