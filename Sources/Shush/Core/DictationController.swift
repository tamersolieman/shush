import ShushDictionary
import AVFoundation
import AppKit
import FluidAudio
import Foundation
import Observation

/// Builds the engine named by the current setting.
///
/// Deliberately at file scope rather than a static on `DictationController`: the class is
/// `@MainActor`, which would make a static method main-actor-isolated and therefore
/// ineligible to be `@Sendable`. Reading the setting per-utterance is what lets the menu's
/// engine picker take effect on the very next hold instead of needing a restart.
@Sendable
func engineForCurrentSetting() -> any TranscriptionEngine {
    // Always invoked from `beginDictation`, which runs on the main actor.
    MainActor.assumeIsolated {
        if Settings.shared.arabicDictation {
            return TinyASREngine(hints: DictionaryStore.shared.biasPhrases)
        }
        switch Settings.shared.engine {
        case .apple:
            let language = Settings.shared.speechLanguage
            return AppleSpeechEngine(locale: language == "auto" ? Locale.current : Locale(identifier: language))
        case .appleDictionary:
            let language = Settings.shared.speechLanguage
            return AppleDictationEngine(locale: language == "auto" ? Locale.current : Locale(identifier: language))
        case .cohere:
            let language = Settings.shared.speechLanguage
            let code = String(language.prefix(2)).lowercased()
            return CohereEngine(language: CohereAsrConfig.Language(rawValue: code) ?? .english)
        }
    }
}

@MainActor
@Observable
final class DictationController {
    enum State: Equatable {
        case idle
        case starting
        case listening
        case finishing
        /// The Arabic model is arriving, as a percentage.
        case downloading(Int)
        /// Something to read in the HUD while nothing is being recorded.
        case notice(String)
        case error(String)

        var isActive: Bool {
            switch self {
            case .starting, .listening, .finishing, .downloading: true
            case .idle, .notice, .error: false
            }
        }

        var showsHUD: Bool {
            if case .notice = self { return true }
            return isActive
        }

        var acceptsNewRecording: Bool {
            switch self {
            case .idle, .notice: true
            default: false
            }
        }
    }

    private(set) var state: State = .idle
    /// Whether the current recording is Arabic, fixed when it starts.
    private(set) var isArabic = false
    private var downloadTask: Task<Void, Never>?
    /// Live transcript, updated as the engine revises it. Drives the HUD.
    private(set) var transcript = ""
    /// Smoothed 0…1 mic level for the waveform.
    private(set) var level: Float = 0

    private let hotkey = HotkeyMonitor()
    private let capture = AudioCapture()
    /// Escape, watched only while a recording is active — a passive observer, so it never
    /// swallows Escape presses that belong to whatever app has focus.
    private var cancelMonitor: Any?
    private let makeEngine: @Sendable () -> any TranscriptionEngine

    /// Told about "When it fits" replacements after the text is typed, so they can be taken back.
    var onFitChanges: ((FitNotice) -> Void)?

    /// Injected only by tests; production reads the setting per-utterance below.
    private let formatter: (any TextFormatter)?

    /// Chosen per-utterance so the menu toggle applies to the very next hold.
    private var activeFormatter: any TextFormatter {
        if let formatter { return formatter }
        let removeFillerWords = Settings.shared.removeFillerWords
        return Settings.shared.smartCleanup
            ? FoundationModelFormatter(
                removeFillerWords: removeFillerWords,
                polish: Settings.shared.polishWriting,
                terms: DictionaryStore.shared.biasPhrases
            )
            : RuleBasedFormatter(removeFillerWords: removeFillerWords)
    }

    private var engine: (any TranscriptionEngine)?
    private var consumeTask: Task<Void, Never>?
    private var feedTask: Task<Void, Never>?
    private var audioContinuation: AsyncStream<AudioChunk>.Continuation?

    /// Timestamps for the dashboard: when the key went down, and when it came up.
    private var holdStarted: Date?
    private var releasedAt: Date?
    private var engineName = ""

    /// Whether this hold actually muted the output — only true if `muteWhileRecording` was
    /// on *and* the mute call succeeded, so `endDictation`/`cancelDictation` know whether
    /// there's anything to restore.
    private var mutedForRecording = false

    init(
        formatter: (any TextFormatter)? = nil,
        makeEngine: @escaping @Sendable () -> any TranscriptionEngine = engineForCurrentSetting
    ) {
        self.formatter = formatter
        self.makeEngine = makeEngine
    }

    // MARK: - Lifecycle

    /// - Returns: `false` if the hotkey tap couldn't be installed (missing Accessibility).
    @discardableResult
    func activate() -> Bool {
        hotkey.key = Settings.shared.pushToTalkKey
        // In toggle mode the key's release is ignored entirely — press starts or stops
        // depending on current state, so a stray release (e.g. the tap losing the key
        // briefly) can't stop a recording the user meant to keep going.
        hotkey.onPress = { [weak self] in
            guard let self else { return }
            if Settings.shared.pushToTalkEnabled {
                self.beginDictation()
            } else if self.state.isActive {
                self.endDictation()
            } else {
                self.beginDictation()
            }
        }
        hotkey.onRelease = { [weak self] in
            guard let self, Settings.shared.pushToTalkEnabled else { return }
            self.endDictation()
        }
        installCancelMonitor()
        return hotkey.start()
    }

    func deactivate() {
        hotkey.stop()
        removeCancelMonitor()
        cancelDictation()
    }

    /// Cancels the in-progress recording — discards the audio, injects nothing. Wired to
    /// Escape while a recording is active.
    func cancelCurrentRecording() {
        guard state.isActive else { return }
        cancelDictation()
    }

    private func installCancelMonitor() {
        guard cancelMonitor == nil else { return }
        cancelMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 /* Escape */ else { return }
            Task { @MainActor in
                // Escape meant for another app should not stop a download.
                if case .downloading = self?.state { return }
                self?.cancelCurrentRecording()
            }
        }
    }

    private func removeCancelMonitor() {
        if let cancelMonitor { NSEvent.removeMonitor(cancelMonitor) }
        cancelMonitor = nil
    }

    /// Re-arms the tap after the user picks a different push-to-talk key.
    @discardableResult
    func reloadHotkey() -> Bool {
        hotkey.stop()
        return activate()
    }

    // MARK: - Button-driven recording

    /// Starts a recording from a Record button rather than the hotkey.
    func startButtonRecording() {
        guard state.acceptsNewRecording else { return }
        beginDictation()
    }

    func stopButtonRecording() {
        endDictation()
    }

    // MARK: - Dictation

    private func beginDictation() {
        guard state.acceptsNewRecording else { return }
        isArabic = Settings.shared.arabicDictation
        if isArabic && !ArabicModel.isInstalled() {
            downloadArabicModel()
            return
        }
        state = .starting
        transcript = ""
        holdStarted = Date()
        engineName = isArabic ? "TinyASR (Arabic)" : Settings.shared.engine.displayName

        if Settings.shared.muteWhileRecording {
            mutedForRecording = SystemAudio.setOutputMuted(true)
        }

        Task { @MainActor in
            do {
                guard await Permissions.requestMicrophone() else {
                    fail("Microphone access is off. Enable it in System Settings ▸ Privacy & Security ▸ Microphone.")
                    return
                }

                let engine = makeEngine()
                self.engine = engine

                let chunks = try await engine.start()

                guard let format = await engine.preferredInputFormat() else {
                    throw TranscriptionError.noAudioFormat
                }

                // Audio must reach the engine in capture order. A stream plus a single
                // draining task guarantees that; spawning a Task per buffer would not.
                let (audioStream, audioContinuation) = AsyncStream<AudioChunk>.makeStream(
                    bufferingPolicy: .bufferingNewest(64)
                )
                self.audioContinuation = audioContinuation

                self.feedTask = Task.detached(priority: .userInitiated) {
                    for await chunk in audioStream {
                        await engine.feed(chunk)
                    }
                }

                let microphoneDeviceID = Settings.shared.microphoneDeviceID
                    .flatMap { MicrophoneDevices.resolve(uid: $0)?.audioDeviceID }

                try capture.start(
                    outputFormat: format,
                    microphoneDeviceID: microphoneDeviceID,
                    // TinyASR finds the speech itself; cutting silence first can clip
                    // quiet opening words.
                    vadEnabled: Settings.shared.vadEnabled && !self.isArabic,
                    vadTailSeconds: Settings.shared.engine.silenceTail,
                    onBuffer: { chunk in
                        audioContinuation.yield(chunk)
                    },
                    onLevel: { [weak self] level in
                        Task { @MainActor in self?.updateLevel(level) }
                    }
                )

                // Bail out if the user already let go while we were spinning up.
                guard case .starting = self.state else {
                    await self.teardown()
                    return
                }

                self.state = .listening
                if Settings.shared.cleanupEnabled, !self.isArabic, let model = self.activeFormatter as? FoundationModelFormatter {
                    Task { await model.prewarm() }
                }
                if Settings.shared.soundEnabled { NSSound(named: "Tink")?.play() }

                self.consumeTask = Task { @MainActor in
                    do {
                        for try await chunk in chunks {
                            self.transcript = chunk.text
                        }
                    } catch {
                        self.fail(error.localizedDescription)
                    }
                }
            } catch {
                self.fail(error.localizedDescription)
            }
        }
    }

    private func endDictation() {
        // `.finishing` is "active", so without this a second press during processing would
        // run the whole tail again — re-reading `transcript` before the first pass cleared
        // it and pasting the same utterance twice. The window is wide: a batch engine transcribes
        // inside `finish()`, and smart cleanup adds up to 4s on top.
        guard state.isActive, state != .finishing else { return }
        // Letting go of the key leaves the download running.
        if case .downloading = state { return }
        state = .finishing
        capture.stop()
        level = 0
        releasedAt = Date()
        unmuteIfNeeded()

        Task { @MainActor in
            // Drain every captured buffer into the engine before asking it to finalize,
            // or the tail of the utterance gets dropped.
            audioContinuation?.finish()
            audioContinuation = nil

            // A wedged engine call (native model code stuck, `finalizeAndFinishThroughEndOfInput`
            // never returning) used to leave `state` parked at `.finishing` forever — the HUD
            // stuck on "Transcribing…" and every further hold a no-op, since `endDictation`
            // guards on `state != .finishing`. Race the finalize sequence against a timeout so
            // the app always recovers to `.idle` even if the stuck call itself never unblocks;
            // the abandoned task is left to finish (or not) on its own rather than blocking UI.
            let outcome = await withTaskGroup(of: Bool?.self) { group in
                // `TaskGroup.addTask { @MainActor in ... self ... }` directly trips a Swift
                // region-isolation-checker bug ("pattern the checker does not understand").
                // Routing through a plain `Task { @MainActor in }.value` from a non-isolated
                // addTask closure sidesteps it.
                group.addTask { await Task { @MainActor in await self.drainFeedFinishAndConsume() }.value }
                group.addTask {
                    try? await Task.sleep(for: .seconds(30))
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }

            feedTask = nil
            consumeTask = nil
            engine = nil

            guard outcome != nil else {
                Log.speech.error("dictation finalize timed out after 30s — resetting to idle")
                fail("Transcription took too long and was cancelled.")
                return
            }

            // Words made up from room noise are not typed.
            let raw = capture.heardOnlySilence ? "" : transcript
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                state = .idle
                transcript = ""
                return
            }

            // A snippet cue is matched on the raw transcript and its text typed verbatim —
            // cleanup, the dictionary and translation would all rewrite a link or a signature.
            let snippet = SnippetStore.shared.match(raw)
            var output: String
            var corrections: [AppliedCorrection] = []
            var fits: [FitChange] = []

            if let snippet {
                Log.speech.info("snippet · cue expanded")
                output = snippet.text
            } else if isArabic {
                // Self-corrections, cleanup, "When it fits" and translation are written for
                // English, so Arabic gets the dictionary only.
                (output, corrections) = DictionaryStore.shared.corrector.apply(to: raw)
                if !corrections.isEmpty {
                    Log.speech.info("dictionary · \(corrections.count, privacy: .public) correction(s) applied")
                }
            } else {
                // The dictionary reads what the engine heard before cleanup can reword it.
                let corrector = DictionaryStore.shared.corrector
                let (heard, earlyCorrections) = corrector.apply(to: raw)
                var cleaned = heard
                if Settings.shared.cleanupEnabled {
                    // Clear self-corrections are settled here, so they hold even when the model
                    // times out or is rejected.
                    let (corrected, fixes) = SelfCorrector.apply(
                        to: heard, names: DictionaryStore.shared.biasPhrases)
                    if fixes > 0 { Log.speech.notice("self-correction · \(fixes, privacy: .public) applied") }
                    cleaned = corrected
                }
                // Before cleanup, so the model sees the right word and its guard accepts it.
                if Settings.shared.checkWhenItFits {
                    (cleaned, fits) = await FitChecker.apply(corrector, to: cleaned)
                }
                if Settings.shared.cleanupEnabled {
                    cleaned = await activeFormatter.format(cleaned)
                }

                // And again after it, regardless of the cleanup setting, for anything cleanup
                // brought together. Biasing only raises the odds of the right word; this is what
                // guarantees it, so it must not be something the user can accidentally switch off.
                let late = corrector.apply(to: cleaned, skipping: Set(earlyCorrections.map(\.to)))
                output = late.text
                corrections = earlyCorrections
                    + fits.map { AppliedCorrection(from: $0.heard, to: $0.write, count: 1) } + late.applied
                if !corrections.isEmpty {
                    Log.speech.info("dictionary · \(corrections.count, privacy: .public) correction(s) applied")
                }

                if Settings.shared.translateToEnglish {
                    output = await Translator.translateToEnglish(output, sourceIdentifier: Settings.shared.speechLanguage)
                }
            }

            // Captured right before injection, not at hold-start: the HUD is a
            // non-activating panel, so whatever app is frontmost *now* is the one that's
            // about to receive the text — the one the dashboard should credit.
            let target = NSWorkspace.shared.frontmostApplication
            let runID = recordRun(text: output, corrections: corrections, appName: target?.localizedName, appBundleID: target?.bundleIdentifier)
            TextInjector.insert(output)
            if snippet == nil && Settings.shared.learnFromCorrectionsEnabled && Permissions.hasAccessibility {
                CorrectionWatcher.shared.observe(injected: output, target: target)
            }
            if !fits.isEmpty, let original = DictionaryCorrector.reverting(fits, in: output) {
                onFitChanges?(FitNotice(changes: fits, typed: output, original: original, runID: runID, target: target))
            }
            if Settings.shared.soundEnabled { NSSound(named: "Pop")?.play() }

            state = .idle
            transcript = ""
        }
    }

    /// Fetches the Arabic model, showing progress in the HUD. Nothing is recorded meanwhile.
    private func downloadArabicModel() {
        state = .downloading(0)
        downloadTask = Task { @MainActor in
            do {
                try await ArabicModel.install { fraction in
                    Task { @MainActor in
                        guard case .downloading = self.state else { return }
                        self.state = .downloading(Int(fraction * 100))
                    }
                }
                guard !Task.isCancelled else { return }
                show(notice: "Arabic is ready. Hold your key and speak.")
            } catch {
                guard !Task.isCancelled else { return }
                Log.speech.error("Arabic model download failed: \(error.localizedDescription, privacy: .public)")
                show(notice: "Couldn’t get the Arabic model. Check your connection and try again.")
            }
        }
    }

    private func show(notice: String) {
        state = .notice(notice)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if state == .notice(notice) { state = .idle }
        }
    }

    private func cancelDictation() {
        downloadTask?.cancel()
        downloadTask = nil
        capture.stop()
        unmuteIfNeeded()
        audioContinuation?.finish()
        audioContinuation = nil
        feedTask?.cancel()
        feedTask = nil
        consumeTask?.cancel()
        consumeTask = nil

        let engine = self.engine
        self.engine = nil
        Task { await engine?.finish() }

        state = .idle
        transcript = ""
        level = 0
    }

    private func teardown() async {
        capture.stop()
        audioContinuation?.finish()
        audioContinuation = nil

        // Same wedged-engine risk as `endDictation`'s finalize race — bound the wait so an
        // early release during startup can't strand `state` at `.finishing` either.
        let finished: Bool? = await withTaskGroup(of: Bool?.self) { group in
            group.addTask { await Task { @MainActor in await self.drainFeedAndFinish() }.value }
            group.addTask {
                try? await Task.sleep(for: .seconds(30))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if finished == nil {
            Log.speech.error("dictation teardown timed out after 30s — resetting to idle")
        }

        feedTask = nil
        engine = nil
        consumeTask?.cancel()
        consumeTask = nil
        state = .idle
    }

    /// The `.finishing`-tail work shared by `endDictation` and `teardown`, factored out so
    /// each can race it against a timeout — a bare `TaskGroup.addTask { @MainActor in ... }`
    /// closure that both awaits actor calls *and* mutates `self` in the same body trips a
    /// Swift region-isolation-checker bug ("pattern the checker does not understand"), so the
    /// work has to live in its own method and the child task just calls it.
    private func drainFeedFinishAndConsume() async -> Bool {
        await feedTask?.value
        await engine?.finish()
        await consumeTask?.value
        return true
    }

    private func drainFeedAndFinish() async -> Bool {
        _ = await feedTask?.value
        await engine?.finish()
        return true
    }

    // MARK: - Helpers

    private func unmuteIfNeeded() {
        guard mutedForRecording else { return }
        SystemAudio.setOutputMuted(false)
        mutedForRecording = false
    }

    /// Files the finished utterance for the dashboard.
    ///
    /// `processSeconds` is measured from key release, not from capture start — that's the
    /// wait the user actually experiences, and it's the only number on which a streaming
    /// engine and a batch engine can be compared honestly.
    private func recordRun(
        text: String,
        corrections: [AppliedCorrection] = [],
        appName: String? = nil,
        appBundleID: String? = nil
    ) -> DictationRun.ID? {
        guard let holdStarted, let releasedAt else { return nil }
        let run = DictationRun(
                date: releasedAt,
                engine: engineName,
                audioSeconds: releasedAt.timeIntervalSince(holdStarted),
                processSeconds: Date().timeIntervalSince(releasedAt),
                text: text,
                corrections: corrections.isEmpty ? nil : corrections,
                appName: appName,
                appBundleID: appBundleID
            )
        RunLog.record(run)
        self.holdStarted = nil
        self.releasedAt = nil
        return run.id
    }

    /// Light smoothing so the waveform glides instead of strobing at buffer rate.
    private func updateLevel(_ new: Float) {
        level += (new - level) * 0.35
    }

    private func fail(_ message: String) {
        Log.app.error("\(message)")
        capture.stop()
        audioContinuation?.finish()
        audioContinuation = nil
        feedTask?.cancel()
        feedTask = nil
        engine = nil
        consumeTask?.cancel()
        consumeTask = nil
        state = .error(message)
        level = 0

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if case .error = state { state = .idle }
        }
    }
}
