import AVFoundation
import CryptoKit
import os
import XCTest
@testable import Shush

final class TinyASRTranscriptTests: XCTestCase {
    func testPartialWordsAreReplacedAndCommittedWordsStay() {
        var transcript = TinyASRTranscript()
        transcript.apply(#"[{"type":"partial","open":[{"text":"افتح"}],"tail":[{"text":"جي"}]}]"#)
        XCTAssertEqual(transcript.text, "افتح جي")

        transcript.apply(#"[{"type":"commit","words":[{"text":"افتح"}]},{"type":"partial","open":[{"text":"الملف"}],"tail":[]}]"#)
        XCTAssertEqual(transcript.text, "افتح الملف")

        transcript.apply(#"[{"type":"replace","words":[{"text":"تمام."}]},{"type":"eou","at":1.0,"p":0.9}]"#)
        XCTAssertEqual(transcript.text, "تمام.")
    }

    func testAPieceOfTheSecondPassIsAPlainListOfWords() {
        XCTAssertEqual(
            TinyASRTranscript.words(inPiece: #"[{"text":"تمام،","start":0,"end":1},{"text":"ماشي."}]"#),
            ["تمام،", "ماشي."])
        XCTAssertEqual(TinyASRTranscript.words(inPiece: "not json"), [])
    }

    func testDotsNobodyDictatedAreDropped() {
        XCTAssertEqual(TinyASRTranscript.trimmingTrailingDots("عايز أأجل..."), "عايز أأجل")
        XCTAssertEqual(TinyASRTranscript.trimmingTrailingDots("عايز أأجل…"), "عايز أأجل")
        XCTAssertEqual(TinyASRTranscript.trimmingTrailingDots("تمام، ماشي."), "تمام، ماشي.")
    }
}

final class ArabicModelTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func packed(_ text: String) throws -> (URL, String) {
        let plain = directory.appendingPathComponent("file")
        try Data(text.utf8).write(to: plain)
        let gzip = Process()
        gzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        gzip.arguments = [plain.path]
        try gzip.run()
        gzip.waitUntilExit()
        let url = plain.appendingPathExtension("gz")
        let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
        return (url, digest)
    }

    func testAMatchingDownloadIsUnpacked() throws {
        let (url, digest) = try packed("model")
        let destination = directory.appendingPathComponent("model.bin")

        try ArabicModel.unpack(url, sha256: digest, to: destination)

        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "model")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testADamagedDownloadIsRefusedAndRemoved() throws {
        let (url, _) = try packed("model")
        let destination = directory.appendingPathComponent("model.bin")

        XCTAssertThrowsError(try ArabicModel.unpack(url, sha256: String(repeating: "0", count: 64), to: destination))

        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testNothingIsInstalledInAnEmptyFolder() {
        XCTAssertFalse(ArabicModel.isInstalled(in: directory))
    }
}

/// Runs only when asked, because it downloads the model:
/// `SHUSH_ARABIC_AUDIO=<folder of 16 kHz WAV files> make test`
final class TinyASREngineTests: XCTestCase {
    func testRealAudio() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SHUSH_ARABIC_AUDIO"] else {
            throw XCTSkip("set SHUSH_ARABIC_AUDIO to a folder of WAV files")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("shush-arabic-test")
        let highest = OSAllocatedUnfairLock(initialState: 0.0)
        try await ArabicModel.install(in: directory) { fraction in
            highest.withLock { $0 = max($0, fraction) }
        }
        XCTAssertEqual(highest.withLock { $0 }, 1)
        XCTAssertTrue(ArabicModel.isInstalled(in: directory))

        let hints = ProcessInfo.processInfo.environment["SHUSH_ARABIC_HINTS"]?.components(separatedBy: ",") ?? []
        let files = try FileManager.default.contentsOfDirectory(atPath: folder)
            .filter { $0.hasSuffix(".wav") }.sorted()
        for name in files {
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: folder).appendingPathComponent(name))
            let engine = TinyASREngine(hints: hints, directory: directory)
            let stream = try await engine.start()
            let format = await engine.preferredInputFormat()
            XCTAssertEqual(format?.sampleRate, file.processingFormat.sampleRate)

            var feeds: [Double] = []
            while file.framePosition < file.length {
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1600)!
                try file.read(into: buffer)
                let began = Date()
                await engine.feed(AudioChunk(buffer: buffer))
                feeds.append(Date().timeIntervalSince(began))
                // At the speed of speech when timing, so work done while speaking counts as it would.
                if ProcessInfo.processInfo.environment["SHUSH_ARABIC_REALTIME"] != nil {
                    try await Task.sleep(for: .seconds(Double(buffer.frameLength) / 16_000))
                }
            }
            let ordered = feeds.sorted()
            FileHandle.standardError.write(Data(String(
                format: "%@ live step median %.0f ms, 95th %.0f ms, total %.1f s\n", name,
                ordered[ordered.count / 2] * 1000, ordered[ordered.count * 95 / 100] * 1000,
                feeds.reduce(0, +)).utf8))
            let released = Date()
            await engine.finish()

            var live = "", final = ""
            for try await chunk in stream {
                if chunk.isFinal { final = chunk.text } else { live = chunk.text }
            }
            let seconds = String(format: "%.2f", Date().timeIntervalSince(released))
            FileHandle.standardError.write(Data("\(name) final in \(seconds) s | live: \(live) | final: \(final)\n".utf8))
        }
    }
}

/// Runs only when asked, like the test above: switching part way through real audio gives
/// the same text as Arabic from the start.
final class ArabicSwitchTests: XCTestCase {
    func testSwitchingPartWayKeepsEveryWord() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SHUSH_ARABIC_AUDIO"] else {
            throw XCTSkip("set SHUSH_ARABIC_AUDIO to a folder of WAV files")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("shush-arabic-test")
        try await ArabicModel.install(in: directory) { _ in }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder)
            .filter { $0.hasSuffix(".wav") }.sorted()

        for name in names {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(name)
            func run(from first: DictationLanguage) async throws -> String {
                let session = DictationSession(language: first) { language in
                    if language == .arabic { return TinyASREngine(hints: [], directory: directory) }
                    return SilentEngine()
                }
                let format = try await session.start()
                let file = try AVAudioFile(
                    forReading: url, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
                while file.framePosition < file.length {
                    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1600)!
                    try file.read(into: buffer)
                    session.feed(AudioChunk(buffer: buffer))
                    if first == .english && file.framePosition >= file.length / 2 { session.use(.arabic) }
                }
                await session.finish()
                var text = ""
                for try await update in session.updates { text = update.text }
                return text
            }
            let straight = try await run(from: .arabic)
            let switched = try await run(from: .english)
            XCTAssertEqual(switched, straight, name)
        }
    }
}

/// Stands in for an English engine, which takes 16-bit audio.
private actor SilentEngine: TranscriptionEngine {
    private var continuation: AsyncThrowingStream<TranscriptionChunk, Error>.Continuation?

    func preferredInputFormat() async -> AVAudioFormat? {
        AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false)
    }

    func start() async throws -> AsyncThrowingStream<TranscriptionChunk, Error> {
        let (stream, continuation) = AsyncThrowingStream<TranscriptionChunk, Error>.makeStream()
        self.continuation = continuation
        return stream
    }

    func feed(_ chunk: AudioChunk) async {}

    func finish() async {
        continuation?.finish()
    }
}
