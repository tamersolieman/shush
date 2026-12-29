import AVFoundation
import Foundation
import ShushDictionary
import Speech

/// Apple's `DictationTranscriber`: the on-device engine that actually listens for the
/// dictionary's words (`SpeechTranscriber` gave identical text with and without them).
///
/// No live text. Each stretch of speech is committed once, choosing the recogniser's guess
/// that holds the most dictionary words (`AlternativePicker`).
actor AppleDictationEngine: TranscriptionEngine {
    private let locale: Locale

    private var transcriber: DictationTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?

    init(locale: Locale = Locale.current) {
        self.locale = locale
    }

    func preferredInputFormat() async -> AVAudioFormat? {
        let module = transcriber ?? Self.makeTranscriber(locale: locale)
        return await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
    }

    func start() async throws -> AsyncThrowingStream<TranscriptionChunk, Error> {
        let resolvedLocale = await DictationTranscriber.supportedLocale(equivalentTo: locale)
            ?? Locale(identifier: "en-US")

        let transcriber = Self.makeTranscriber(locale: resolvedLocale)
        self.transcriber = transcriber

        try await Self.ensureModelInstalled(for: transcriber)

        let (inputStream, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.inputContinuation = inputContinuation

        // The store lives on the main actor; its words and rules are plain values.
        let (terms, corrector) = await MainActor.run {
            (DictionaryStore.shared.biasPhrases, DictionaryStore.shared.corrector)
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer
        if !terms.isEmpty {
            // Before any audio arrives, or it has no effect on recognition.
            let context = AnalysisContext()
            context.contextualStrings[.general] = terms
            try? await analyzer.setContext(context)
            Log.speech.info("biasing with \(terms.count, privacy: .public) dictionary phrase(s)")
        }

        let (chunks, chunkContinuation) = AsyncThrowingStream<TranscriptionChunk, Error>.makeStream()

        Task {
            do {
                var text = ""
                for try await result in transcriber.results where result.isFinal {
                    let guesses = [result.text] + result.alternatives
                    text += AlternativePicker.pick(
                        guesses.map { String($0.characters) }, terms: terms,
                        corrected: { corrector.apply(to: $0).0 })
                    chunkContinuation.yield(TranscriptionChunk(
                        text: text.trimmingCharacters(in: .whitespaces), isFinal: false))
                }
                chunkContinuation.yield(TranscriptionChunk(
                    text: text.trimmingCharacters(in: .whitespaces), isFinal: true))
                chunkContinuation.finish()
            } catch {
                Log.speech.error("results stream failed: \(error.localizedDescription)")
                chunkContinuation.finish(throwing: error)
            }
        }

        try await analyzer.start(inputSequence: inputStream)
        Log.speech.info("DictationTranscriber started for \(resolvedLocale.identifier)")

        return chunks
    }

    func feed(_ chunk: AudioChunk) async {
        inputContinuation?.yield(AnalyzerInput(buffer: chunk.buffer))
    }

    func finish() async {
        inputContinuation?.finish()
        inputContinuation = nil

        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            Log.speech.error("finalize failed: \(error.localizedDescription)")
            await analyzer?.cancelAndFinishNow()
        }

        analyzer = nil
        transcriber = nil
    }

    private static func makeTranscriber(locale: Locale) -> DictationTranscriber {
        DictationTranscriber(
            locale: locale,
            contentHints: [],
            transcriptionOptions: [.punctuation],
            reportingOptions: [.alternativeTranscriptions],
            attributeOptions: []
        )
    }

    private static func ensureModelInstalled(for transcriber: DictationTranscriber) async throws {
        let installed = await DictationTranscriber.installedLocales
        let alreadyThere = transcriber.selectedLocales.allSatisfy { locale in
            installed.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
        }
        guard !alreadyThere else { return }

        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                Log.speech.info("downloading dictation model…")
                try await request.downloadAndInstall()
                Log.speech.info("dictation model installed")
            }
        } catch {
            throw TranscriptionError.modelInstallFailed(error.localizedDescription)
        }
    }
}
