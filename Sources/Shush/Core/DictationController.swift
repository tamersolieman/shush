import ShushDictionary
import AVFoundation
import AppKit
import CoreAudio
import FluidAudio
import Foundation
import Observation

/// Builds the engine for a language: TinyASR for Arabic, else the one named in Settings.
///
/// Reading the setting per-utterance is what lets the menu's engine picker take effect on the
/// very next hold instead of needing a restart.
@MainActor
func engineForCurrentSetting(_ language: DictationLanguage) -> any TranscriptionEngine {
    if language == .arabic {
        return TinyASREngine(hints: DictionaryStore.shared.biasPhrases)
    }
    let chosen = Settings.shared.speechLanguage
    switch Settings.shared.engine {
    case .apple:
        return AppleSpeechEngine(locale: chosen == "auto" ? Locale.current : Locale(identifier: chosen))
    case .appleDictionary:
        return AppleDictationEngine(locale: chosen == "auto" ? Locale.current : Locale(identifier: chosen))
    case .cohere:
        let code = String(chosen.prefix(2)).lowercased()
        return CohereEngine(language: CohereAsrConfig.Language(rawValue: code) ?? .english)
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
        /// Something to read in the HUD while nothing is being recorded.
        case notice(String)
        case error(String)

        var isActive: Bool {
            switch self {
            case .starting, .listening, .finishing: true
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
    /// The language of the current recording. It can change while the key is held.
    private(set) var language: DictationLanguage = .english
    var isArabic: Bool { language == .arabic }
    /// How much of the Arabic model has arrived, as a percentage, while it is downloading.
    private(set) var arabicDownload: Int?
    /// Said once the current recording is over.
    private var pendingNotice: String?
    private var downloadTask: Task<Void, Never>?
    /// Live transcript, updated as the engine revises it. Drives the HUD.
    private(set) var transcript = ""
    /// Smoothed 0…1 mic level for the waveform.
    private(set) var level: Float = 0

    private let hotkey = HotkeyMonitor()
    private let keyboard: KeyboardLanguage
    private let keyboardWatcher = KeyboardLanguageWatcher()
    private let capture = AudioCapture()
    /// Escape, watched only while a recording is active — a passive observer, so it never
    /// swallows Escape presses that belong to whatever app has focus.
    private var cancelMonitor: Any?
    private let makeEngine: DictationSession.EngineMaker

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

    private var session: DictationSession?
    private var consumeTask: Task<Void, Never>?
    /// Counts recordings, so that one that was cancelled while finishing types nothing and
    /// leaves the next one alone.
    private var utterance = 0
    private var followsHotkeySetting = false

    /// Timestamps for the dashboard: when the key went down, and when it came up.
    private var holdStarted: Date?
    private var releasedAt: Date?
    private var engineName = ""

    /// The output this hold muted, if any — nil when `muteWhileRecording` is off, the mute
    /// failed, or the output was muted already, so there is nothing to restore.
    private var mutedOutput: AudioDeviceID?

    init(
        formatter: (any TextFormatter)? = nil,
        makeEngine: @escaping DictationSession.EngineMaker = engineForCurrentSetting,
        keyboard: KeyboardLanguage = .system
    ) {
        self.formatter = formatter
        self.makeEngine = makeEngine
        self.keyboard = keyboard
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
        hotkey.onSpace = { [weak self] in self?.toggleLanguage() ?? false }
        keyboardWatcher.onChange = { [weak self] in self?.followKeyboard() }
        keyboardWatcher.start()
        installCancelMonitor()
        followHotkeySetting()
        return hotkey.start()
    }

    /// A key that arrives from another Mac through sync applies without a restart.
    private func followHotkeySetting() {
        guard !followsHotkeySetting else { return }
        followsHotkeySetting = true
        withObservationTracking {
            _ = Settings.shared.pushToTalkKey
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.followsHotkeySetting = false
                self.hotkey.key = Settings.shared.pushToTalkKey
                self.followHotkeySetting()
            }
        }
    }

    func deactivate() {
        hotkey.stop()
        keyboardWatcher.stop()
        removeCancelMonitor()
        downloadTask?.cancel()
        downloadTask = nil
        arabicDownload = nil
        pendingNotice = nil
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
            Task { @MainActor in self?.cancelCurrentRecording() }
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

    /// Switches between English and Arabic during a recording: the HUD button, or Space while
    /// the key is held. The keyboard moves with it, and the choice is kept for the next dictation.
    ///
    /// - Returns: `false` when there is no recording to switch.
    @discardableResult
    func toggleLanguage() -> Bool {
        guard state == .starting || state == .listening, session != nil else { return false }
        if use(isArabic ? .english : .arabic) { keyboard.select(language) }
        return true
    }

    /// The keyboard language changed: a recording in progress changes with it.
    private func followKeyboard() {
        guard state == .starting || state == .listening, let next = keyboard.current(), next != language
        else { return }
        use(next)
    }

    /// - Returns: `false` if the recording stays as it was because Arabic has to be downloaded first.
    @discardableResult
    private func use(_ next: DictationLanguage) -> Bool {
        guard let session else { return false }
        if next == .arabic && !ArabicModel.isInstalled() {
            // English carries on while the model arrives.
            downloadArabicModel()
            return false
        }
        language = next
        Settings.shared.arabicDictation = isArabic
        transcript = ""
        session.use(language)
        return true
    }

    private func beginDictation() {
        guard state.acceptsNewRecording else { return }
        // The keyboard decides. Without an Arabic keyboard, the last language used does.
        language = keyboard.current() ?? (Settings.shared.arabicDictation ? .arabic : .english)
        if isArabic && !ArabicModel.isInstalled() {
            language = .english
            downloadArabicModel()
        }
        utterance += 1
        state = .starting
        transcript = ""
        holdStarted = Date()

        if Settings.shared.muteWhileRecording {
            mutedOutput = SystemAudio.muteOutput()
        }

        let session = DictationSession(language: language, makeEngine: makeEngine)
        self.session = session

        Task { @MainActor in
            do {
                guard await Permissions.requestMicrophone() else {
                    fail(L.t(
                        "Microphone access is off. Enable it in System Settings ▸ Privacy & Security ▸ Microphone.",
                        "الوصول إلى الميكروفون متوقف. فعّله من إعدادات النظام ◂ الخصوصية والأمن ◂ الميكروفون."
                    ))
                    return
                }

                let format = try await session.start()

                // Bail out if the user already let go while we were spinning up.
                guard self.session === session, case .starting = self.state else {
                    session.cancel()
                    return
                }

                let microphoneDeviceID = Settings.shared.microphoneDeviceID
                    .flatMap { MicrophoneDevices.resolve(uid: $0)?.audioDeviceID }

                try capture.start(
                    outputFormat: format,
                    microphoneDeviceID: microphoneDeviceID,
                    vadEnabled: Settings.shared.vadEnabled,
                    vadTailSeconds: Settings.shared.engine.silenceTail,
                    onBuffer: { chunk in
                        session.feed(chunk)
                    },
                    onLevel: { [weak self] level in
                        Task { @MainActor in self?.updateLevel(level) }
                    }
                )

                self.state = .listening
                if Settings.shared.cleanupEnabled, !self.isArabic, let model = self.activeFormatter as? FoundationModelFormatter {
                    Task { await model.prewarm() }
                }
                if Settings.shared.soundEnabled { NSSound(named: "Tink")?.play() }

                self.consumeTask = Task { @MainActor in
                    do {
                        for try await update in session.updates where update.language == self.language {
                            self.transcript = update.text
                        }
                    } catch {
                        self.fail(Self.message(for: error))
                    }
                }
            } catch {
                guard self.session === session else { return }
                self.fail(Self.message(for: error))
            }
        }
    }

    private func endDictation() {
        // `.finishing` is "active", so without this a second press during processing would
        // run the whole tail again — re-reading `transcript` before the first pass cleared
        // it and pasting the same utterance twice. The window is wide: a batch engine transcribes
        // inside `finish()`, and smart cleanup adds up to 4s on top.
        guard state.isActive, state != .finishing else { return }
        // Let go before anything was captured.
        if state == .starting {
            cancelDictation()
            return
        }
        state = .finishing
        capture.stop()
        level = 0
        releasedAt = Date()
        unmuteIfNeeded()

        let current = utterance
        Task { @MainActor in
            // A wedged engine call (native model code stuck, `finalizeAndFinishThroughEndOfInput`
            // never returning) used to leave `state` parked at `.finishing` forever — the HUD
            // stuck on "Transcribing…" and every further hold a no-op, since `endDictation`
            // guards on `state != .finishing`. Race the finalize sequence against a timeout so
            // the app always recovers to `.idle` even if the stuck call itself never unblocks;
            // the abandoned task is left to finish (or not) on its own rather than blocking UI.
            let finished = await Self.completes(within: .seconds(30)) { await self.finishSession() }
            // Escape while finishing: nothing is typed, and a newer recording is left alone.
            guard current == utterance else { return }

            consumeTask = nil
            session = nil
            engineName = isArabic ? "TinyASR (Arabic)" : Settings.shared.engine.displayName

            guard finished else {
                Log.speech.error("dictation finalize timed out after 30s — resetting to idle")
                fail(L.t(
                    "Transcription took too long and was cancelled.",
                    "استغرق التفريغ وقتاً طويلاً فأُلغي."
                ))
                return
            }

            // Words made up from room noise are not typed.
            let raw = capture.heardOnlySilence && !isArabic ? "" : transcript
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                becomeIdle()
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
                // Cleanup, "When it fits" and translation are written for English, so Arabic gets
                // the dictionary and the self-corrections only.
                (output, corrections) = DictionaryStore.shared.corrector.apply(to: raw)
                if Settings.shared.cleanupEnabled {
                    output = SelfCorrector.apply(to: output).text
                }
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

            // Cleanup and translation take a while; Escape may have come during them.
            guard current == utterance else { return }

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

            becomeIdle()
        }
    }

    /// Fetches the Arabic model. Dictating in English works meanwhile.
    private func downloadArabicModel() {
        guard downloadTask == nil else { return }
        arabicDownload = 0
        downloadTask = Task { @MainActor in
            var failure: String?
            do {
                try await ArabicModel.install { fraction in
                    Task { @MainActor in
                        guard self.arabicDownload != nil else { return }
                        self.arabicDownload = Int(fraction * 100)
                    }
                }
            } catch {
                Log.speech.error("Arabic model download failed: \(error.localizedDescription, privacy: .public)")
                failure = L.t(
                    "Couldn’t get the Arabic model. Check your connection and try again.",
                    "تعذّر تنزيل النموذج العربي. تحقق من الاتصال وحاول مجدداً."
                )
            }
            guard !Task.isCancelled else { return }
            downloadTask = nil
            arabicDownload = nil
            let notice = failure ?? arabicReadyNotice()
            if state.acceptsNewRecording { show(notice: notice) } else { pendingNotice = notice }
        }
    }

    private func arabicReadyNotice() -> String {
        // Without an Arabic keyboard there is nothing to switch to, so point at the other ways.
        guard keyboard.current() != nil else {
            return L.t(
                "Arabic is ready. Tap Space while holding your key, or click EN in the bar, to dictate in it.",
                "العربية جاهزة. اضغط Space أثناء الضغط على مفتاح الإملاء، أو انقر EN في الشريط، للإملاء بها."
            )
        }
        return L.t(
            "Arabic is ready. Switch your keyboard to Arabic to dictate in it.",
            "العربية جاهزة. حوّل لوحة المفاتيح إلى العربية للإملاء بها."
        )
    }

    /// What the floating bar says about an error, in the app's language where Shush wrote it.
    private static func message(for error: any Error) -> String {
        if error is AudioCapture.NoMicrophone, L.isArabic { return "لا يوجد ميكروفون متصل." }
        guard L.isArabic, let error = error as? TranscriptionError else { return error.localizedDescription }
        return switch error {
        case .localeUnsupported(let locale): "الإملاء غير متاح للغة \(locale.identifier) على هذا الجهاز."
        case .modelInstallFailed(let detail): "تعذّر تثبيت نموذج الكلام: \(detail)"
        case .noAudioFormat: "لا يوجد تنسيق صوتي متوافق مع محرك الكلام."
        case .notRunning: "محرك التفريغ لا يعمل."
        }
    }

    private func show(notice: String) {
        state = .notice(notice)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if state == .notice(notice) { state = .idle }
        }
    }

    private func becomeIdle() {
        state = .idle
        transcript = ""
        if let notice = pendingNotice {
            pendingNotice = nil
            show(notice: notice)
        }
    }

    private func cancelDictation() {
        utterance += 1
        capture.stop()
        unmuteIfNeeded()
        consumeTask?.cancel()
        consumeTask = nil
        session?.cancel()
        session = nil
        level = 0
        becomeIdle()
    }

    private func finishSession() async {
        // Read both now: a newer recording may replace them while the engine finishes.
        let (session, consumeTask) = (session, consumeTask)
        await session?.finish()
        await consumeTask?.value
    }

    /// Whether `work` ends in time. It is left running if not: a task group would wait for it
    /// anyway, since a stuck engine call ignores cancellation.
    static func completes(within limit: Duration, _ work: @escaping @MainActor () async -> Void) async -> Bool {
        let (results, continuation) = AsyncStream<Bool>.makeStream()
        Task { @MainActor in
            await work()
            continuation.yield(true)
        }
        let timer = Task {
            try? await Task.sleep(for: limit)
            continuation.yield(false)
        }
        var iterator = results.makeAsyncIterator()
        let finished = await iterator.next() ?? false
        timer.cancel()
        return finished
    }

    // MARK: - Helpers

    private func unmuteIfNeeded() {
        guard let device = mutedOutput else { return }
        SystemAudio.unmute(device)
        mutedOutput = nil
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
        unmuteIfNeeded()
        session?.cancel()
        session = nil
        consumeTask?.cancel()
        consumeTask = nil
        state = .error(message)
        level = 0

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if case .error = state { becomeIdle() }
        }
    }
}
