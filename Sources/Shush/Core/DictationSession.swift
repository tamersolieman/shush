import AVFoundation
import Foundation

enum DictationLanguage: Sendable, Equatable {
    /// Everything that isn't Arabic: the engine and language chosen in Settings.
    case english
    case arabic
}

/// One recording: keeps its audio, feeds it to the engine of the chosen language, and can
/// change language part way. The new engine then hears the recording from the start, so no
/// words are lost.
///
/// Audio and language changes go through one queue, so the engine hears them in the order
/// they happened.
actor DictationSession {
    /// The full transcript so far, as heard in `language`.
    struct Update: Sendable, Equatable {
        let language: DictationLanguage
        let text: String
    }

    typealias EngineMaker = @MainActor @Sendable (DictationLanguage) -> any TranscriptionEngine

    private enum Command: Sendable {
        case audio(AudioChunk)
        case use(DictationLanguage)
        case cancel
    }

    nonisolated let updates: AsyncThrowingStream<Update, Error>
    private nonisolated let output: AsyncThrowingStream<Update, Error>.Continuation
    private nonisolated let input: AsyncStream<Command>.Continuation
    private let commands: AsyncStream<Command>
    private let makeEngine: EngineMaker

    private var language: DictationLanguage
    private var engine: (any TranscriptionEngine)?
    private var format: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var recording: [AudioChunk] = []
    /// Counts engines, so that words from a replaced one are ignored.
    private var generation = 0
    private var forwarding: Task<Void, Never>?
    private var pump: Task<Void, Never>?
    private var isCancelled = false

    init(language: DictationLanguage, makeEngine: @escaping EngineMaker) {
        self.language = language
        self.makeEngine = makeEngine
        (updates, output) = AsyncThrowingStream<Update, Error>.makeStream()
        // Unbounded: audio waits here while a new engine loads and catches up.
        (commands, input) = AsyncStream<Command>.makeStream()
    }

    /// Opens the first engine. Returns the format to capture in.
    func start() async throws -> AVAudioFormat {
        let opening = Task { try await self.open() }
        pump = Task {
            do {
                try await opening.value
            } catch {
                self.output.finish(throwing: error)
                return
            }
            await self.run()
        }
        try await opening.value
        guard let format else { throw TranscriptionError.noAudioFormat }
        return format
    }

    /// Safe to call from the audio thread.
    nonisolated func feed(_ chunk: AudioChunk) {
        input.yield(.audio(chunk))
    }

    nonisolated func use(_ language: DictationLanguage) {
        input.yield(.use(language))
    }

    /// Lets the engine hear everything captured, then ends it. `updates` finishes after the
    /// final text.
    func finish() async {
        input.finish()
        await pump?.value
    }

    /// Throws the recording away.
    nonisolated func cancel() {
        input.yield(.cancel)
        input.finish()
        Task { await self.markCancelled() }
    }

    private func markCancelled() {
        isCancelled = true
    }

    private func run() async {
        loop: for await command in commands {
            if isCancelled { break }
            switch command {
            case .audio(let chunk):
                recording.append(chunk)
                await hear(chunk)
            case .use(let next):
                guard next != language else { continue }
                do {
                    try await change(to: next)
                } catch {
                    output.finish(throwing: error)
                    break loop
                }
            case .cancel:
                isCancelled = true
                break loop
            }
        }

        if isCancelled {
            generation += 1
            await engine?.discard()
        } else {
            await engine?.finish()
            await forwarding?.value
        }
        engine = nil
        recording = []
        output.finish()
    }

    private func change(to next: DictationLanguage) async throws {
        generation += 1
        let old = engine
        engine = nil
        Task { await old?.discard() }

        language = next
        output.yield(Update(language: next, text: ""))
        try await open()
        for chunk in recording {
            if isCancelled { return }
            await hear(chunk)
        }
    }

    private func open() async throws {
        let engine = await makeEngine(language)
        self.engine = engine
        let chunks = try await engine.start()
        guard let preferred = await engine.preferredInputFormat() else {
            throw TranscriptionError.noAudioFormat
        }
        format = preferred
        converter = nil

        generation += 1
        let current = generation
        let language = language
        forwarding = Task {
            do {
                for try await chunk in chunks {
                    self.forward(Update(language: language, text: chunk.text), from: current)
                }
            } catch {
                self.fail(error, from: current)
            }
        }
    }

    private func forward(_ update: Update, from source: Int) {
        if source == generation { output.yield(update) }
    }

    private func fail(_ error: Error, from source: Int) {
        if source == generation { output.finish(throwing: error) }
    }

    private func hear(_ chunk: AudioChunk) async {
        // Skip Silence is for the English engines. TinyASR finds the speech itself, and
        // cutting silence first can clip quiet words.
        if chunk.isSkippedSilence && language != .arabic { return }
        guard let engine, let format, let buffer = converted(chunk.buffer, to: format) else { return }
        await engine.feed(AudioChunk(buffer: buffer))
    }

    /// The audio is captured in the first engine's format, which a later one may not take.
    private func converted(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard buffer.format != format else { return buffer }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let converter, let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            return nil
        }

        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: result, error: &error) { _, status in
            guard let input = pending else {
                status.pointee = .noDataNow
                return nil
            }
            pending = nil
            status.pointee = .haveData
            return input
        }
        if let error {
            Log.audio.error("conversion failed: \(error.localizedDescription)")
            return nil
        }
        return result.frameLength > 0 ? result : nil
    }
}
