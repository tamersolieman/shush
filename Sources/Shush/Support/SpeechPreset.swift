import Foundation

/// The two choices on the simple Settings page. Each one sets everything that affects how
/// long a dictation takes and how accurate it is, and nothing else: key, microphone, sounds,
/// theme, sync, history and language are never touched.
///
/// Measured on an M1 with 8 GB, 20 sentences: speech took 0.23 s (Apple) and 0.31 s
/// (Parakeet) at the median, with 34 and 29 word errors in 272. AI cleanup took over 3 s,
/// so neither preset uses it; it stays a choice in Advanced. Change the presets here.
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
            Values(engine: .parakeet, cleanupEnabled: true, smartCleanup: false,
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
        case .fast: "Quickest. Text appears as you speak."
        case .accurate: "Gets a few more words right."
        }
    }

    /// Typical time to recognise speech after releasing the key.
    var typicalWait: String {
        switch self {
        case .fast: "≈ 0.2 s"
        case .accurate: "≈ 0.3 s"
        }
    }

    static func matching(_ values: Values) -> SpeechPreset? {
        allCases.first { $0.values == values }
    }
}
