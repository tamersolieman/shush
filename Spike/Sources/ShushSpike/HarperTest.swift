import AppKit
import SpikeCore
import SwiftUI

struct Flag: Identifiable {
    let id = UUID()
    let engine: String
    let paragraph: Int
    let text: String
    let note: String
    var wrong = false
}

/// Harper inside a signed app, compared with NSSpellChecker.
struct HarperTestView: View {
    @State private var input = ""
    @State private var flags: [Flag] = []
    @State private var measured: [String] = []
    @State private var status = ""

    static let home = URL.applicationSupportDirectory.appendingPathComponent("ShushSpike/harper")

    var body: some View {
        VStack(alignment: .leading) {
            Text("Paste 20 real paragraphs with a blank line between them. Keep Shush running while you test.")
            TextEditor(text: $input).frame(height: 110).border(.quaternary)
            HStack {
                Button("Run Harper test") { run() }.disabled(!status.isEmpty)
                Button("Save scores to report") { save() }.disabled(measured.isEmpty)
                Text(status).foregroundStyle(.secondary)
            }
            ForEach(measured, id: \.self) { Text($0).font(.callout) }
            Text("Tick every flag that is wrong.").font(.caption)
            List($flags) { $flag in
                Toggle(isOn: $flag.wrong) {
                    Text("\(flag.engine), paragraph \(flag.paragraph): “\(flag.text)” \(flag.note)")
                }
            }
        }.padding()
    }

    private func run() {
        let paragraphs = TextRules.paragraphs(input)
        guard !paragraphs.isEmpty else { return }
        let binary = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/harper-ls")
        flags = []
        measured = []
        status = "Running..."
        Task {
            do {
                let outcome = try await Task.detached {
                    try Self.measure(paragraphs, binary: binary)
                }.value
                measured = outcome.lines
                if let speech = Memory.shush {
                    measured.append("Shush (with its speech model): \(speech) MB")
                } else {
                    measured.append("Shush was not running")
                }
                for (number, lints) in outcome.lints.enumerated() {
                    flags += lints.map {
                        Flag(engine: "Harper", paragraph: number + 1, text: $0.text,
                             note: "\($0.message) → \($0.suggestions.prefix(3).joined(separator: " / "))")
                    }
                }
                flags += appleFlags(paragraphs)
                status = ""
            } catch {
                status = "Failed: \(error)"
                Results.shared.harper = "Failed: \(error)"
            }
        }
    }

    private nonisolated static func measure(
        _ paragraphs: [String], binary: URL
    ) throws -> (lines: [String], lints: [[Lint]]) {
        try? FileManager.default.removeItem(at: home)
        let harper = HarperClient(executable: binary, home: home)
        defer { harper.stop() }

        var start = Date()
        _ = try harper.check("This is an test.")
        let firstResult = Date().timeIntervalSince(start)

        start = Date()
        let lints = try paragraphs.map { try harper.check($0) }
        let each = Date().timeIntervalSince(start) / Double(paragraphs.count)

        let whole = paragraphs.joined(separator: "\n\n")
        let recheck = try harper.recheckTime(whole)
        let memory = harper.processID.flatMap(Memory.megabytes(of:))

        harper.killForTest()
        let recovered = try !harper.check("This is an test.").isEmpty
        harper.stop()

        // Look for written text in every file Harper was allowed to write.
        let files = (FileManager.default.enumerator(at: home, includingPropertiesForKeys: [.isRegularFileKey])?
            .compactMap { $0 as? URL } ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
        let leaked = files.filter { file in
            let contents = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            return paragraphs.contains { contents.contains($0.prefix(20)) }
                || lints.joined().contains { $0.text.count > 3 && contents.contains($0.text) }
        }

        return ([
            String(format: "Start to first result: %.2f s", firstResult),
            String(format: "Average new paragraph with fixes: %.2f s", each),
            String(format: "Recheck of %d words: %.3f s", TextRules.wordCount(whole), recheck),
            "harper-ls memory: \(memory.map(String.init) ?? "?") MB",
            "Recovered after being killed: \(recovered ? "yes" : "no")",
            "Files written by Harper: \(files.count), containing your text: \(leaked.count)",
        ], lints)
    }

    private func appleFlags(_ paragraphs: [String]) -> [Flag] {
        let checker = NSSpellChecker.shared
        let types: NSTextCheckingResult.CheckingType = [.spelling, .grammar]
        return paragraphs.enumerated().flatMap { number, paragraph in
            let text = paragraph as NSString
            let results = checker.check(
                paragraph, range: NSRange(location: 0, length: text.length), types: types.rawValue,
                options: nil, inSpellDocumentWithTag: 0, orthography: nil, wordCount: nil)
            return results.map {
                Flag(engine: "Apple", paragraph: number + 1, text: text.substring(with: $0.range),
                     note: $0.resultType == .spelling ? "spelling" : "grammar")
            }
        }
    }

    private func save() {
        var lines = measured.map { "- \($0)" }
        for engine in ["Harper", "Apple"] {
            let group = flags.filter { $0.engine == engine }
            lines.append("- \(engine): \(group.count) flags, \(group.filter(\.wrong).count) wrong")
        }
        Results.shared.harper = lines.joined(separator: "\n")
    }
}
