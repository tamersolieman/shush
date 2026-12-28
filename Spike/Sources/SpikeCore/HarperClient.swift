import Foundation

public struct Lint: Sendable, Identifiable {
    public let id = UUID()
    /// The flagged text.
    public let text: String
    public let range: NSRange
    public let message: String
    public var suggestions: [String]
}

public struct HarperError: Error, CustomStringConvertible {
    public let description: String
}

/// Talks to the bundled `harper-ls` over stdio (no network port).
///
/// Blocking on purpose: call it off the main thread. Text is sent as unsaved
/// `untitled:` documents, and every file Harper may write is pointed inside `home`.
/// `HarperRecordLint` is never sent, because it saves flagged words to disk.
public final class HarperClient: @unchecked Sendable {
    private let executable: URL
    private let home: URL
    private let lock = NSLock()
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private var nextID = 0
    private var documents = 0

    public init(executable: URL, home: URL) {
        self.executable = executable
        self.home = home
        signal(SIGPIPE, SIG_IGN)
    }

    public var processID: Int32? {
        lock.withLock { process?.isRunning == true ? process?.processIdentifier : nil }
    }

    public func stop() {
        lock.withLock { shutDown() }
    }

    /// Kills the process without telling this object, to test recovery.
    public func killForTest() {
        lock.withLock {
            guard let process, process.isRunning else { return }
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
        }
    }

    /// Checks `text` and returns errors with suggested fixes.
    public func check(_ text: String) throws -> [Lint] {
        try lock.withLock {
            try ensureRunning()
            let uri = try open(text)
            defer { close(uri) }
            let diagnostics = try waitForDiagnostics(uri: uri) { _ in true }
            return try diagnostics.map { try lint($0, uri: uri, text: text) }
        }
    }

    /// Seconds Harper needs to recheck an already open document after an edit.
    public func recheckTime(_ text: String) throws -> Double {
        try lock.withLock {
            try ensureRunning()
            let uri = try open(text)
            defer { close(uri) }
            let before = try waitForDiagnostics(uri: uri) { _ in true }.count
            let start = Date()
            // The added sentence has a known error, so the new result can be told apart.
            try send(["method": "textDocument/didChange", "params": [
                "textDocument": ["uri": uri, "version": 2],
                "contentChanges": [["text": text + "\n\nThis is an test."]],
            ]])
            _ = try waitForDiagnostics(uri: uri) { $0.count > before }
            return Date().timeIntervalSince(start)
        }
    }

    // MARK: - Protocol

    private func ensureRunning() throws {
        if process?.isRunning == true { return }
        shutDown()
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)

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
        // SIGKILL, not SIGTERM: harper-ls can outlive a polite request, which would block
        // here for good. It holds nothing that needs saving.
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

    private func lint(_ diagnostic: [String: Any], uri: String, text: String) throws -> Lint {
        guard let range = diagnostic["range"] as? [String: Any],
              let start = range["start"] as? [String: Any],
              let end = range["end"] as? [String: Any]
        else { throw HarperError(description: "diagnostic without a range") }
        func offset(_ position: [String: Any]) -> Int {
            TextRules.utf16Offset(
                line: position["line"] as? Int ?? 0,
                character: position["character"] as? Int ?? 0,
                in: text)
        }
        let from = offset(start)
        let nsRange = NSRange(location: from, length: max(0, offset(end) - from))

        nextID += 1
        let id = nextID
        try send(["id": id, "method": "textDocument/codeAction", "params": [
            "textDocument": ["uri": uri],
            "range": range,
            "context": ["diagnostics": [diagnostic]],
        ] as [String: Any]])
        let actions = try waitForResponse(id)["result"] as? [[String: Any]] ?? []
        let suggestions = actions.compactMap { action -> String? in
            let edit = action["edit"] as? [String: Any]
            let changes = edit?["changes"] as? [String: Any]
            let edits = changes?[uri] as? [[String: Any]]
            return edits?.first?["newText"] as? String
        }

        return Lint(
            text: (text as NSString).substring(with: nsRange),
            range: nsRange,
            message: diagnostic["message"] as? String ?? "",
            suggestions: suggestions)
    }

    private var settings: [String: Any] {
        func path(_ name: String) -> String { home.appendingPathComponent(name).path }
        return ["harper-ls": [
            "userDictPath": path("user-dictionary.txt"),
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
        guard let input else { throw HarperError(description: "harper-ls is not running") }
        try input.write(contentsOf: Data("Content-Length: \(body.count)\r\n\r\n".utf8) + body)
    }

    private func waitForResponse(_ id: Int) throws -> [String: Any] {
        try wait { $0["method"] == nil && $0["id"] as? Int == id }
    }

    private func waitForDiagnostics(
        uri: String, where accept: ([[String: Any]]) -> Bool
    ) throws -> [[String: Any]] {
        var found: [[String: Any]] = []
        _ = try wait { message in
            guard message["method"] as? String == "textDocument/publishDiagnostics",
                  let params = message["params"] as? [String: Any],
                  params["uri"] as? String == uri,
                  let diagnostics = params["diagnostics"] as? [[String: Any]],
                  accept(diagnostics)
            else { return false }
            found = diagnostics
            return true
        }
        return found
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
            guard let output else { throw HarperError(description: "harper-ls is not running") }
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else { throw HarperError(description: "harper-ls did not answer in time") }
            var descriptor = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, Int32(left * 1000) + 1) > 0 else { continue }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let count = read(output.fileDescriptor, &chunk, chunk.count)
            guard count > 0 else { throw HarperError(description: "harper-ls stopped") }
            buffer.append(contentsOf: chunk[0..<count])
        }
    }

    private func takeMessage() throws -> [String: Any]? {
        guard let separator = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let header = String(decoding: buffer[buffer.startIndex..<separator.lowerBound], as: UTF8.self)
        let length = header.components(separatedBy: "\r\n")
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) }
        guard let length else { throw HarperError(description: "bad message from harper-ls") }
        guard buffer.endIndex - separator.upperBound >= length else { return nil }
        let end = separator.upperBound + length
        let body = buffer[separator.upperBound..<end]
        let object = try JSONSerialization.jsonObject(with: Data(body))
        buffer = Data(buffer[end...])
        return object as? [String: Any] ?? [:]
    }
}
