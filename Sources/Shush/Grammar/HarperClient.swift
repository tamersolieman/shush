import Foundation

struct GrammarFlag: Sendable, Identifiable {
    struct Fix: Sendable, Hashable {
        /// UTF-16 range to replace; it can differ from the flagged range.
        let range: NSRange
        let text: String
    }

    let id = UUID()
    /// The flagged text.
    let text: String
    let range: NSRange
    let message: String
    var fixes: [Fix]

    /// `source` with `fix` made. `source` must be the text that was checked.
    static func applying(_ fix: Fix, to source: String) -> String {
        let string = source as NSString
        guard NSMaxRange(fix.range) <= string.length else { return source }
        return string.replacingCharacters(in: fix.range, with: fix.text)
    }

    /// An LSP position (line, UTF-16 column) as a UTF-16 offset, which is what macOS ranges count.
    static func utf16Offset(line: Int, character: Int, in text: String) -> Int {
        let units = Array(text.utf16)
        var offset = 0
        var remaining = line
        while remaining > 0 && offset < units.count {
            if units[offset] == 10 { remaining -= 1 }
            offset += 1
        }
        return min(offset + character, units.count)
    }
}

struct HarperError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Talks to the bundled `harper-ls` over stdio (no network port).
///
/// Blocking on purpose: call it off the main thread. Text is sent as unsaved `untitled:`
/// documents, and every file Harper may write is pointed inside `home`. `HarperRecordLint` is
/// never sent, because it saves flagged words to disk.
final class HarperClient: @unchecked Sendable {
    private let executable: URL
    private let home: URL
    private let lock = NSLock()
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private var nextID = 0
    private var documents = 0

    init(executable: URL, home: URL) {
        self.executable = executable
        self.home = home
        signal(SIGPIPE, SIG_IGN)
    }

    var userDictionary: URL { home.appendingPathComponent("user-dictionary.txt") }

    func stop() {
        lock.withLock { shutDown() }
    }

    /// Spelling and grammar errors in `text`, with suggested fixes.
    /// `words` are spellings to accept, such as the names in the Shush dictionary.
    func check(_ text: String, accepting words: [String] = []) throws -> [GrammarFlag] {
        try lock.withLock {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            // Harper's dictionary holds single words.
            let list = words.flatMap { $0.split(separator: " ") }.joined(separator: "\n")
            try list.write(to: userDictionary, atomically: true, encoding: .utf8)
            try ensureRunning()
            do {
                let uri = try open(text)
                defer { close(uri) }
                return try diagnostics(for: uri).map { try flag($0, uri: uri, text: text) }
            } catch {
                // A half-read reply would break every later check, so start afresh next time.
                shutDown()
                throw error
            }
        }
    }

    // MARK: - Protocol

    private func ensureRunning() throws {
        if process?.isRunning == true { return }
        shutDown()

        let process = Process()
        let toHarper = Pipe()
        let fromHarper = Pipe()
        process.executableURL = executable
        process.arguments = ["--stdio"]
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = home.path
        environment["XDG_CONFIG_HOME"] = home.appendingPathComponent("config").path
        environment["XDG_DATA_HOME"] = home.appendingPathComponent("data").path
        process.environment = environment
        process.standardInput = toHarper
        process.standardOutput = fromHarper
        process.standardError = FileHandle.nullDevice
        try process.run()

        self.process = process
        input = toHarper.fileHandleForWriting
        output = fromHarper.fileHandleForReading
        buffer = Data()

        nextID += 1
        let id = nextID
        try send(["id": id, "method": "initialize", "params": [
            "processId": ProcessInfo.processInfo.processIdentifier,
            "capabilities": ["workspace": ["configuration": true]],
        ] as [String: Any]])
        _ = try waitForResponse(id)
        try send(["method": "initialized", "params": [String: Any]()])
    }

    private func shutDown() {
        // SIGKILL, not SIGTERM: harper-ls can outlive a polite request, which would block here
        // for good. It holds nothing that needs saving.
        if let process, process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
        }
        process = nil
        input = nil
        output = nil
        buffer = Data()
    }

    private func open(_ text: String) throws -> String {
        documents += 1
        let uri = "untitled:shush-\(documents)"
        try send(["method": "textDocument/didOpen", "params": [
            "textDocument": ["uri": uri, "languageId": "plaintext", "version": 1, "text": text] as [String: Any],
        ]])
        return uri
    }

    private func close(_ uri: String) {
        try? send(["method": "textDocument/didClose", "params": ["textDocument": ["uri": uri]]])
    }

    private func flag(_ diagnostic: [String: Any], uri: String, text: String) throws -> GrammarFlag {
        guard let lspRange = diagnostic["range"] as? [String: Any],
              let range = Self.range(lspRange, in: text)
        else { throw HarperError(message: "Harper sent a result without a position.") }

        nextID += 1
        let id = nextID
        try send(["id": id, "method": "textDocument/codeAction", "params": [
            "textDocument": ["uri": uri],
            "range": lspRange,
            "context": ["diagnostics": [diagnostic]],
        ] as [String: Any]])
        let actions = try waitForResponse(id)["result"] as? [[String: Any]] ?? []
        // Only text edits count. "Add to dictionary" and "ignore" actions are commands.
        var seen = Set<GrammarFlag.Fix>()
        let fixes = actions.compactMap { action -> GrammarFlag.Fix? in
            let edit = action["edit"] as? [String: Any]
            let changes = edit?["changes"] as? [String: Any]
            guard let first = (changes?[uri] as? [[String: Any]])?.first,
                  let newText = first["newText"] as? String,
                  let editRange = (first["range"] as? [String: Any]).flatMap({ Self.range($0, in: text) })
            else { return nil }
            let fix = GrammarFlag.Fix(range: editRange, text: newText)
            return seen.insert(fix).inserted ? fix : nil
        }

        return GrammarFlag(
            text: (text as NSString).substring(with: range),
            range: range,
            message: diagnostic["message"] as? String ?? "",
            fixes: fixes)
    }

    private static func range(_ range: [String: Any], in text: String) -> NSRange? {
        func offset(_ key: String) -> Int? {
            guard let position = range[key] as? [String: Any] else { return nil }
            return GrammarFlag.utf16Offset(
                line: position["line"] as? Int ?? 0, character: position["character"] as? Int ?? 0, in: text)
        }
        guard let from = offset("start"), let to = offset("end"), to >= from else { return nil }
        return NSRange(location: from, length: to - from)
    }

    private var settings: [String: Any] {
        func path(_ name: String) -> String { home.appendingPathComponent(name).path }
        return ["harper-ls": [
            "userDictPath": userDictionary.path,
            "workspaceDictPath": path("workspace-dictionary.txt"),
            "fileDictPath": path("file-dictionaries"),
            "ignoredLintsPath": path("ignored-lints"),
            "statsPath": path("stats.txt"),
        ]]
    }

    private func send(_ message: [String: Any]) throws {
        var message = message
        message["jsonrpc"] = "2.0"
        let body = try JSONSerialization.data(withJSONObject: message)
        guard let input else { throw HarperError(message: "Harper is not running.") }
        try input.write(contentsOf: Data("Content-Length: \(body.count)\r\n\r\n".utf8) + body)
    }

    private func waitForResponse(_ id: Int) throws -> [String: Any] {
        try wait { $0["method"] == nil && $0["id"] as? Int == id }
    }

    private func diagnostics(for uri: String) throws -> [[String: Any]] {
        let message = try wait { message in
            message["method"] as? String == "textDocument/publishDiagnostics"
                && (message["params"] as? [String: Any])?["uri"] as? String == uri
        }
        return (message["params"] as? [String: Any])?["diagnostics"] as? [[String: Any]] ?? []
    }

    /// Reads messages until `accept` matches, answering Harper's own requests on the way.
    private func wait(for accept: ([String: Any]) -> Bool) throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(10)
        while true {
            let message = try receive(deadline: deadline)
            if let method = message["method"] as? String, let id = message["id"] {
                var result: Any = NSNull()
                if method == "workspace/configuration" {
                    let items = (message["params"] as? [String: Any])?["items"] as? [Any] ?? []
                    result = items.map { _ in settings }
                }
                try send(["id": id, "result": result])
            }
            if accept(message) { return message }
        }
    }

    private func receive(deadline: Date) throws -> [String: Any] {
        while true {
            if let message = try takeMessage() { return message }
            guard let output else { throw HarperError(message: "Harper is not running.") }
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else { throw HarperError(message: "Harper did not answer in time.") }
            var descriptor = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, Int32(left * 1000) + 1) > 0 else { continue }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let count = read(output.fileDescriptor, &chunk, chunk.count)
            guard count > 0 else { throw HarperError(message: "Harper stopped.") }
            buffer.append(contentsOf: chunk[0..<count])
        }
    }

    private func takeMessage() throws -> [String: Any]? {
        guard let separator = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let header = String(decoding: buffer[buffer.startIndex..<separator.lowerBound], as: UTF8.self)
        let length = header.components(separatedBy: "\r\n")
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) }
        guard let length else { throw HarperError(message: "Harper sent a bad message.") }
        guard buffer.endIndex - separator.upperBound >= length else { return nil }
        let end = separator.upperBound + length
        let body = buffer[separator.upperBound..<end]
        let object = try JSONSerialization.jsonObject(with: Data(body))
        buffer = Data(buffer[end...])
        return object as? [String: Any] ?? [:]
    }
}

extension HarperClient {
    /// The copy inside Shush.app, or nil in a build without it (such as `swift run`).
    static let shared: HarperClient? = {
        let binary = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/harper-ls")
        guard FileManager.default.isExecutableFile(atPath: binary.path) else { return nil }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return HarperClient(executable: binary, home: support.appendingPathComponent("Shush/harper", isDirectory: true))
    }()
}
