import CryptoKit
import Foundation

/// The TinyASR Arabic model and its voice detector, downloaded the first time Arabic is used.
///
/// Kept out of the app, which is stored in the repository. Each file comes from one pinned
/// revision and is unpacked only if it matches its checksum.
enum ArabicModel {
    struct File: Sendable {
        /// The name once unpacked. It is published with ".gz" added.
        let name: String
        /// Size and checksum of the download.
        let bytes: Int64
        let sha256: String
    }

    static let revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"

    static let speech = File(
        name: "ar.tzf", bytes: 31_288_180,
        sha256: "ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3")
    static let voiceDetector = File(
        name: "silero_vad.onnx", bytes: 1_936_861,
        sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13")
    static let files = [speech, voiceDetector]

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shush/Models/tinyasr-\(revision.prefix(8))")
    }

    static func url(for file: File, in directory: URL = directory) -> URL {
        directory.appendingPathComponent(file.name)
    }

    static func isInstalled(in directory: URL = directory) -> Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: url(for: $0, in: directory).path) }
    }

    enum Failure: LocalizedError {
        case download
        case checksum
        case unpack

        var errorDescription: String? {
            switch self {
            case .download: "The Arabic model could not be downloaded."
            case .checksum: "The downloaded Arabic model is damaged."
            case .unpack: "The Arabic model could not be unpacked."
            }
        }
    }

    /// Downloads whatever is missing. `progress` runs from 0 to 1 over all the files.
    static func install(
        in directory: URL = directory,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let total = Double(files.reduce(0) { $0 + $1.bytes })
        var done: Int64 = 0

        for file in files {
            defer { done += file.bytes }
            if FileManager.default.fileExists(atPath: url(for: file, in: directory).path) { continue }

            let remote = URL(string:
                "https://huggingface.co/TelegramMessenger/TinyASR/resolve/\(revision)/models/\(file.name).gz")!
            let packed = directory.appendingPathComponent(file.name + ".gz")
            let before = done
            try await download(remote, to: packed) { received in
                progress(min(1, Double(before + min(received, file.bytes)) / total))
            }
            try unpack(packed, sha256: file.sha256, to: url(for: file, in: directory))
        }
        progress(1)
    }

    /// Checks `packed` against its checksum and unpacks it. The result appears only when
    /// complete, and `packed` is removed either way.
    static func unpack(_ packed: URL, sha256: String, to destination: URL) throws {
        let manager = FileManager.default
        defer { try? manager.removeItem(at: packed) }

        let data = try Data(contentsOf: packed, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == sha256 else { throw Failure.checksum }

        let partial = destination.appendingPathExtension("partial")
        defer { try? manager.removeItem(at: partial) }
        guard manager.createFile(atPath: partial.path, contents: nil) else { throw Failure.unpack }
        let output = try FileHandle(forWritingTo: partial)
        defer { try? output.close() }

        let gunzip = Process()
        gunzip.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        gunzip.arguments = ["-c", packed.path]
        gunzip.standardOutput = output
        try gunzip.run()
        gunzip.waitUntilExit()
        guard gunzip.terminationStatus == 0 else { throw Failure.unpack }

        try? manager.removeItem(at: destination)
        try manager.moveItem(at: partial, to: destination)
    }

    private static func download(
        _ remote: URL, to destination: URL,
        received: @escaping @Sendable (Int64) -> Void
    ) async throws {
        let (finished, continuation) = AsyncThrowingStream<Void, Error>.makeStream()
        let task = URLSession.shared.downloadTask(with: remote) { temporary, response, error in
            do {
                if let error { throw error }
                guard let temporary, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw Failure.download
                }
                // The temporary file is gone once this closure returns.
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporary, to: destination)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let poll = Task {
            while !Task.isCancelled {
                received(task.countOfBytesReceived)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { poll.cancel() }

        task.resume()
        try await withTaskCancellationHandler {
            for try await _ in finished {}
            try Task.checkCancellation()
        } onCancel: {
            task.cancel()
        }
    }
}
