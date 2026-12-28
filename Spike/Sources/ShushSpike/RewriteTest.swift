import SpikeCore
import SwiftUI

struct RewriteRow: Identifiable {
    let id = UUID()
    let engine: String
    let original: String
    var result: String
    var seconds: Double
    var failed = false
    var usable = false
    var changedFact = false
}

/// The same 20 sentences through both models.
struct RewriteTestView: View {
    @State private var input = ""
    @State private var tone = Tone.enhance
    @State private var rows: [RewriteRow] = []
    @State private var status = ""
    @State private var localMemory: Int64?

    var body: some View {
        VStack(alignment: .leading) {
            Text("Paste 20 real sentences, one per line. They stay in memory and are never saved.")
            TextEditor(text: $input).frame(height: 90).border(.quaternary)
            HStack {
                Picker("Tone", selection: $tone) {
                    ForEach(Tone.allCases) { Text($0.rawValue).tag($0) }
                }.frame(width: 220)
                Button("Run Apple model") { run("Apple", Rewriter.apple) }
                Button("Run \(Rewriter.localModel)") { run("Local", Rewriter.local) }
                Button("Save scores to report") { save() }.disabled(rows.isEmpty)
                Text(status).foregroundStyle(.secondary)
            }
            List($rows) { $row in
                VStack(alignment: .leading) {
                    Text("\(row.engine), \(row.seconds, specifier: "%.1f") s").font(.caption).foregroundStyle(.secondary)
                    Text(row.original).foregroundStyle(.secondary)
                    Text(row.result).textSelection(.enabled)
                    HStack {
                        Toggle("Usable without edits", isOn: $row.usable)
                        Toggle("Changed a fact", isOn: $row.changedFact)
                    }.disabled(row.failed)
                }
            }
        }.padding()
    }

    private func run(_ engine: String, _ rewrite: @escaping @Sendable (String, Tone) async throws -> String) {
        let sentences = TextRules.lines(input)
        guard !sentences.isEmpty, status.isEmpty else { return }
        rows.removeAll { $0.engine == engine }
        let tone = tone
        Task {
            status = "Loading model..."
            _ = try? await rewrite("Warm up.", tone) // the first call includes loading
            for (number, sentence) in sentences.enumerated() {
                status = "\(engine): \(number + 1) of \(sentences.count)"
                let start = Date()
                var row = RewriteRow(engine: engine, original: sentence, result: "", seconds: 0)
                do {
                    row.result = try await rewrite(sentence, tone)
                } catch {
                    row.result = "Error: \(error.localizedDescription)"
                    row.failed = true
                }
                row.seconds = Date().timeIntervalSince(start)
                rows.append(row)
            }
            if engine == "Local" {
                localMemory = await Rewriter.localModelMemory()
                await Rewriter.unloadLocalModel()
            }
            status = ""
        }
    }

    private func save() {
        var lines = ["Tone: \(tone.rawValue)"]
        for engine in ["Apple", "Local"] {
            let group = rows.filter { $0.engine == engine }
            guard !group.isEmpty else { continue }
            let times = group.map(\.seconds).sorted()
            lines.append("- \(engine): \(group.count) sentences, \(group.filter(\.usable).count) usable, "
                + "\(group.filter(\.changedFact).count) changed a fact, \(group.filter(\.failed).count) failed, "
                + String(format: "median %.1f s, slowest %.1f s", times[times.count / 2], times.last ?? 0))
        }
        if let localMemory { lines.append("- Local model memory: \(localMemory / 1_048_576) MB") }
        Results.shared.rewrite = lines.joined(separator: "\n")
        status = ""
    }
}
