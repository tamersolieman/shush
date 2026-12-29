import Foundation

/// Decides which captured buffers reach the speech engine when Skip Silence is on.
///
/// Nothing is dropped before the first voiced buffer: the start of a first word is often
/// quieter than the threshold, and dropping it lost whole words. After that, silence longer
/// than `tail` is skipped, and `tail` keeps a mid-sentence pause from being chopped out from
/// under the speaker.
struct SilenceGate: Sendable {
    let threshold: Float
    let tail: TimeInterval
    private var lastVoiceAt: TimeInterval?

    /// Whether any buffer has been loud enough to be speech. A hold with none is thrown away:
    /// given only room noise, the engines can still make up a word.
    var heardVoice: Bool { lastVoiceAt != nil }

    init(threshold: Float, tail: TimeInterval) {
        self.threshold = threshold
        self.tail = tail
    }

    mutating func keeps(level: Float, at now: TimeInterval) -> Bool {
        if level >= threshold {
            lastVoiceAt = now
            return true
        }
        guard let lastVoiceAt else { return true }
        return now - lastVoiceAt <= tail
    }
}
