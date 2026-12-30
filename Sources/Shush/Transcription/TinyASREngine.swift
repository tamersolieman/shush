import AVFoundation
import CTinyASR
import Foundation

/// The words of a TinyASR live session, built from the events it returns.
struct TinyASRTranscript {
    private var committed: [String] = []
    private var open: [String] = []

    var text: String { Self.join(committed + open) }

    mutating func apply(_ json: String) {
        for event in Self.objects(json) {
            switch event["type"] as? String {
            case "commit": committed += Self.words(event["words"])
            case "replace":
                committed = Self.words(event["words"])
                open = []
            case "partial": open = Self.words(event["open"]) + Self.words(event["tail"])
            default: break
            }
        }
    }

    /// The words of one piece from the second pass, which is a plain array of words.
    static func words(inPiece json: String) -> [String] {
        objects(json).compactMap { $0["text"] as? String }
    }

    static func join(_ words: [String]) -> String {
        words.joined(separator: " ")
    }

    /// The model ends a sentence it takes to be unfinished with dots, which nobody dictated.
    static func trimmingTrailingDots(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while result.hasSuffix("...") || result.hasSuffix("…") {
            result.removeLast(result.hasSuffix("…") ? 1 : 3)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func objects(_ json: String) -> [[String: Any]] {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [[String: Any]] ?? []
    }

    private static func words(_ value: Any?) -> [String] {
        (value as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
    }
}

/// The loaded models. TinyASR lets several sessions read one set at the same time.
final class TinyASRModels: @unchecked Sendable {
    let pointer: OpaquePointer

    init(directory: URL) throws {
        var error = [CChar](repeating: 0, count: 512)
        guard let pointer = tinyasr_load_file(
            ArabicModel.url(for: ArabicModel.speech, in: directory).path,
            ArabicModel.url(for: ArabicModel.voiceDetector, in: directory).path,
            &error, error.count)
        else { throw TranscriptionError.modelInstallFailed(TinyASREngine.message(error)) }
        self.pointer = pointer
        tinyasr_set_threads(pointer, Self.performanceCores)
    }

    deinit { tinyasr_free(pointer) }

    private static var performanceCores: UInt32 {
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 else { return 1 }
        return UInt32(count)
    }
}

/// Loading takes a moment, so the models are kept once loaded.
private actor TinyASRCache {
    static let shared = TinyASRCache()
    private var loaded: [URL: TinyASRModels] = [:]

    func models(in directory: URL) throws -> TinyASRModels {
        if let models = loaded[directory] { return models }
        let models = try TinyASRModels(directory: directory)
        loaded[directory] = models
        return models
    }
}

/// Arabic, with TinyASR: live text while the key is held, then a second pass over the whole
/// recording on release, which is more accurate and gives the text that is typed.
actor TinyASREngine: TranscriptionEngine {
    /// The model's Egyptian setting.
    static let dialect = "ar-EG"

    private let directory: URL
    /// Dictionary words, which the model leans towards.
    private let hints: String
    private var models: TinyASRModels?
    private var session: OpaquePointer?
    private var transcript = TinyASRTranscript()
    private var samples: [Float] = []
    private var continuation: AsyncThrowingStream<TranscriptionChunk, Error>.Continuation?

    init(hints: [String], directory: URL = ArabicModel.directory) {
        self.hints = hints.joined(separator: ", ")
        self.directory = directory
    }

    func preferredInputFormat() async -> AVAudioFormat? {
        AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)
    }

    func start() async throws -> AsyncThrowingStream<TranscriptionChunk, Error> {
        let models = try await TinyASRCache.shared.models(in: directory)
        self.models = models

        var error = [CChar](repeating: 0, count: 512)
        // Beam 4 and the light live mode: the default live mode used far more memory.
        guard let session = tinyasr_session_new(
            models.pointer, Self.dialect, nil, 4, 1, &error, error.count)
        else { throw TranscriptionError.modelInstallFailed(Self.message(error)) }
        if !hints.isEmpty { tinyasr_session_set_context(session, hints, nil, nil, 0) }

        self.session = session
        transcript = TinyASRTranscript()
        samples.removeAll(keepingCapacity: true)
        let (stream, continuation) = AsyncThrowingStream<TranscriptionChunk, Error>.makeStream()
        self.continuation = continuation
        return stream
    }

    func feed(_ chunk: AudioChunk) async {
        let buffer = chunk.buffer
        guard let session, buffer.frameLength > 0, let channel = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: count))

        guard let events = tinyasr_session_push(session, channel, count) else { return }
        let before = transcript.text
        transcript.apply(String(cString: events))
        if transcript.text != before {
            continuation?.yield(TranscriptionChunk(text: transcript.text, isFinal: false))
        }
    }

    func finish() async {
        guard let session else { return }
        self.session = nil
        tinyasr_session_free(session)

        // A failed second pass leaves what was shown live.
        let final = secondPass() ?? transcript.text
        continuation?.yield(
            TranscriptionChunk(text: TinyASRTranscript.trimmingTrailingDots(final), isFinal: true))
        continuation?.finish()
        continuation = nil
        samples = []
    }

    /// Ends without the second pass, whose text nobody would read.
    func discard() async {
        if let session { tinyasr_session_free(session) }
        session = nil
        continuation?.finish()
        continuation = nil
        samples = []
    }

    private func secondPass() -> String? {
        guard let models, !samples.isEmpty else { return nil }
        var error = [CChar](repeating: 0, count: 512)
        guard let file = tinyasr_file_new(models.pointer, Self.dialect, 4, &error, error.count) else {
            Log.speech.error("TinyASR second pass failed: \(Self.message(error), privacy: .public)")
            return nil
        }
        defer { tinyasr_file_free(file) }
        if !hints.isEmpty { tinyasr_file_set_context(file, hints, nil, nil, 0) }

        var words: [String] = []
        func drain() {
            while let piece = tinyasr_file_next(file) {
                words += TinyASRTranscript.words(inPiece: String(cString: piece))
            }
        }
        samples.withUnsafeBufferPointer { tinyasr_file_push(file, $0.baseAddress, $0.count) }
        drain()
        tinyasr_file_finish(file)
        drain()
        return TinyASRTranscript.join(words)
    }

    static func message(_ error: [CChar]) -> String {
        String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
