import AVFoundation
import Carbon.HIToolbox
import os
import XCTest
@testable import Shush

/// Reports how many samples it has heard, and in which number format.
private actor CountingEngine: TranscriptionEngine {
    private let format: AVAudioCommonFormat
    private var samples = 0
    private var continuation: AsyncThrowingStream<TranscriptionChunk, Error>.Continuation?

    init(format: AVAudioCommonFormat) {
        self.format = format
    }

    func preferredInputFormat() async -> AVAudioFormat? {
        AVAudioFormat(commonFormat: format, sampleRate: 16_000, channels: 1, interleaved: false)
    }

    func start() async throws -> AsyncThrowingStream<TranscriptionChunk, Error> {
        let (stream, continuation) = AsyncThrowingStream<TranscriptionChunk, Error>.makeStream()
        self.continuation = continuation
        return stream
    }

    func feed(_ chunk: AudioChunk) async {
        XCTAssertEqual(chunk.buffer.format.commonFormat, format)
        samples += Int(chunk.buffer.frameLength)
    }

    func finish() async {
        continuation?.yield(TranscriptionChunk(text: "\(samples)", isFinal: true))
        continuation?.finish()
    }

    func discard() async {
        continuation?.finish()
    }
}

final class DictationSessionTests: XCTestCase {
    private func session(_ language: DictationLanguage) -> DictationSession {
        DictationSession(language: language) { language in
            CountingEngine(format: language == .arabic ? .pcmFormatFloat32 : .pcmFormatInt16)
        }
    }

    private func chunk(_ format: AVAudioFormat, silence: Bool = false) -> AudioChunk {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
        buffer.frameLength = 1600
        return AudioChunk(buffer: buffer, isSkippedSilence: silence)
    }

    private func lastText(of session: DictationSession) async throws -> DictationSession.Update? {
        var last: DictationSession.Update?
        for try await update in session.updates { last = update }
        return last
    }

    func testTheNewLanguageHearsTheRecordingFromTheStart() async throws {
        let session = session(.english)
        let format = try await session.start()
        session.feed(chunk(format))
        session.feed(chunk(format))
        session.use(.arabic)
        session.feed(chunk(format))
        await session.finish()

        let last = try await lastText(of: session)
        XCTAssertEqual(last, .init(language: .arabic, text: "4800"))
    }

    func testSwitchingBackLosesNothing() async throws {
        let session = session(.arabic)
        let format = try await session.start()
        session.feed(chunk(format))
        session.use(.english)
        session.feed(chunk(format))
        session.use(.arabic)
        session.use(.english)
        session.feed(chunk(format))
        await session.finish()

        let last = try await lastText(of: session)
        XCTAssertEqual(last, .init(language: .english, text: "4800"))
    }

    func testOnlyArabicHearsSkippedSilence() async throws {
        for (language, heard) in [(DictationLanguage.english, "1600"), (.arabic, "3200")] {
            let session = session(.english)
            let format = try await session.start()
            session.feed(chunk(format))
            session.feed(chunk(format, silence: true))
            session.use(language)
            await session.finish()

            let last = try await lastText(of: session)
            XCTAssertEqual(last?.text, heard)
        }
    }

    func testACancelledRecordingGivesNoText() async throws {
        let session = session(.english)
        let format = try await session.start()
        session.feed(chunk(format))
        session.cancel()

        let last = try await lastText(of: session)
        XCTAssertNil(last)
    }
}

@MainActor
final class SpaceSwitchTests: XCTestCase {
    private let space = Int64(kVK_Space)
    private var switches = 0

    private func monitor(recording: Bool = true) -> HotkeyMonitor {
        let monitor = HotkeyMonitor()
        monitor.key = .rightOption
        monitor.onSpace = {
            if recording { self.switches += 1 }
            return recording
        }
        return monitor
    }

    private func hold(_ monitor: HotkeyMonitor, _ down: Bool) {
        _ = monitor.handle(
            type: .flagsChanged, keyCode: monitor.key.keyCode,
            flags: CGEventFlags(rawValue: down ? monitor.key.flagMask! : 0), isRepeat: false)
    }

    private func press(_ monitor: HotkeyMonitor, _ type: CGEventType, repeats: Bool = false) -> Bool {
        monitor.handle(type: type, keyCode: space, flags: [], isRepeat: repeats)
    }

    func testSpaceWhileHoldingSwitchesAndIsNotTyped() {
        let monitor = monitor()
        hold(monitor, true)

        XCTAssertTrue(press(monitor, .keyDown))
        XCTAssertTrue(press(monitor, .keyDown, repeats: true))
        hold(monitor, false)
        XCTAssertTrue(press(monitor, .keyUp), "released after the key")
        XCTAssertEqual(switches, 1)
    }

    func testSpaceOtherwiseIsTyped() {
        let idle = monitor()
        XCTAssertFalse(press(idle, .keyDown))
        XCTAssertFalse(press(idle, .keyUp))

        let notRecording = monitor(recording: false)
        hold(notRecording, true)
        XCTAssertFalse(press(notRecording, .keyDown))
        XCTAssertFalse(press(notRecording, .keyUp))
        XCTAssertEqual(switches, 0)
    }
}

@MainActor
final class KeyboardLanguageTests: XCTestCase {
    private let keyboards = [["en"], ["ar"]]

    func testTheKeyboardInUseDecides() {
        XCTAssertEqual(KeyboardLanguage.language(current: ["ar"], enabled: keyboards), .arabic)
        XCTAssertEqual(KeyboardLanguage.language(current: ["en"], enabled: keyboards), .english)
        XCTAssertEqual(KeyboardLanguage.language(current: ["fr"], enabled: keyboards + [["fr"]]), .english)
    }

    func testOnlyTheMainLanguageOfAKeyboardCounts() {
        XCTAssertEqual(KeyboardLanguage.language(current: ["en", "ar"], enabled: keyboards), .english)
    }

    func testWithoutAnArabicKeyboardThereIsNothingToFollow() {
        XCTAssertNil(KeyboardLanguage.language(current: ["en"], enabled: [["en"], ["fr"]]))
    }
}
