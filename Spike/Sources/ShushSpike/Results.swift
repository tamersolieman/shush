import AppKit
import Observation

/// What happened in one app. Never holds any text.
struct AppResult: Identifiable {
    var id: String { name }
    let name: String
    var selectionRead = false
    var iconAnchor = "-"
    var replace = "-"
    var underlineDrawn = false
    var diagnosis = ""
    var undoWorked = false
    var formattingKept = false
    var underlinePlaced = false
    var underlineFollows = false
}

/// Test results. Kept in memory only; the report carries numbers and app names.
@MainActor
@Observable
final class Results {
    static let shared = Results()

    var apps: [AppResult] = []
    var rewrite = ""
    var harper = ""
    var dictationUnaffected = false

    func update(_ name: String, _ change: (inout AppResult) -> Void) {
        if let index = apps.firstIndex(where: { $0.name == name }) {
            change(&apps[index])
        } else {
            var result = AppResult(name: name)
            change(&result)
            apps.append(result)
        }
    }

    /// A browser is several test targets, so Gmail and Google Docs are told apart by title.
    static func label(for app: NSRunningApplication) -> String {
        let name = app.localizedName ?? app.bundleIdentifier ?? "unknown"
        let title = AX.windowTitle(of: app)
        if title.contains("Google Docs") { return "\(name) - Google Docs" }
        if title.contains("Gmail") { return "\(name) - Gmail" }
        return name
    }

    var report: String {
        func mark(_ value: Bool) -> String { value ? "yes" : "no" }
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        var lines = [
            "## Shush Release 0 results",
            "macOS \(os), \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB",
            "Apple model: \(Rewriter.appleStatus)",
            "Dictation unaffected: \(mark(dictationUnaffected))",
            "",
            "| App | Selection read | Icon by | Replace | Undo | Format kept | Underline drawn | In place | Follows |",
            "|---|---|---|---|---|---|---|---|---|",
        ]
        for app in apps {
            lines.append("| \(app.name) | \(mark(app.selectionRead)) | \(app.iconAnchor) | \(app.replace) | \(mark(app.undoWorked)) | \(mark(app.formattingKept)) | \(mark(app.underlineDrawn)) | \(mark(app.underlinePlaced)) | \(mark(app.underlineFollows)) |")
        }
        let diagnoses = apps.filter { !$0.diagnosis.isEmpty }.map { "- \($0.name): \($0.diagnosis)" }
        if !diagnoses.isEmpty { lines += ["", "Diagnoses:"] + diagnoses }
        lines += ["", "### Rewrite", rewrite.isEmpty ? "not run" : rewrite]
        lines += ["", "### Harper", harper.isEmpty ? "not run" : harper]
        return lines.joined(separator: "\n")
    }
}
