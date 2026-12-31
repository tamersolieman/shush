import AppKit
import CoreText
import Foundation
import ShushDictionary
import SwiftUI
import Testing
@testable import Shush

/// Times the work behind opening the window and finishing a dictation, on made-up data.
///
/// Runs only when asked, and only against a throwaway home folder, so it can never read or
/// change real history:
///
///     SHUSH_BENCH=1 CFFIXED_USER_HOME=$(mktemp -d) make test
@Suite("Screen benchmarks", .serialized, .enabled(if: ScreenFixtures.isSandboxed))
@MainActor
struct ScreenBenchmarkTests {
    @Test("Opening the window and saving a dictation")
    func timings() throws {
        let limit = Settings.shared.historyLimit
        defer { Settings.shared.historyLimit = limit }
        try ScreenFixtures.seed()

        let save = ScreenFixtures.median(of: 15) {
            RunLog.update(id: ScreenFixtures.firstRunID, text: "Move the planning session to Thursday.")
        }
        let launchWork = ScreenFixtures.median(of: 15) { RunLog.regenerate() }
        let open = ScreenFixtures.median(of: 10) {
            let window = ScreenFixtures.window(
                MainWindow(controller: DictationController()), size: NSSize(width: 1100, height: 720))
            window.close()
        }
        print(String(
            format: "BENCH save=%.1fms history-page=%.1fms open-dashboard=%.1fms",
            save, launchWork, open))
    }
}

@MainActor
enum ScreenFixtures {
    nonisolated static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["SHUSH_BENCH"] != nil
            && ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil
    }

    nonisolated static var shots: String? { ProcessInfo.processInfo.environment["SHUSH_SHOTS"] }

    static let firstRunID = UUID()

    private static let sentences = [
        "Can we move the planning session to Thursday? The data team needs one more day.",
        "Thanks for the update. I will review the handover notes this afternoon.",
        "افتح Jira وراجع الـbacklog قبل اجتماع الغد، ورتّب العناصر حسب الأولوية.",
        "Add a note to the retro board about ticket ownership between shifts.",
    ]

    /// 200 made-up dictations, the default history limit's worth and more than a page.
    static func seed() throws {
        let home = try #require(ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"])
        // Stop before writing anything if the throwaway home did not take.
        let directory = RunLog.directory.resolvingSymlinksInPath().path
        try #require(directory.hasPrefix(URL(fileURLWithPath: home).resolvingSymlinksInPath().path))

        useRepositoryResources()
        Settings.shared.historyLimit = 200
        let apps = ["Slack", "Mail", "Notion", "Claude"]
        let runs = (0..<200).map { index in
            DictationRun(
                id: index == 199 ? firstRunID : UUID(),
                date: Date().addingTimeInterval(Double(index - 199) * 3600),
                engine: index % 4 == 2 ? "TinyASR (Arabic)" : "Apple (streaming)",
                audioSeconds: 5, processSeconds: 0.3,
                text: sentences[index % sentences.count],
                appName: apps[(index * index) % apps.count])
        }
        try? FileManager.default.removeItem(at: RunLog.directory.appendingPathComponent("runs.jsonl"))
        RunLog.record(runs)
    }

    /// A test runs outside an app bundle, so the fonts and the mark come from the repository.
    static func useRepositoryResources() {
        let resources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources")
        BrandImage.developmentResources = resources
        let fonts = resources.appendingPathComponent("Fonts")
        for file in (try? FileManager.default.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil)) ?? [] {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }

    static func median(of count: Int, _ work: () -> Void) -> Double {
        let clock = ContinuousClock()
        let times = (0..<count).map { _ in
            let elapsed = clock.measure(work)
            return Double(elapsed.components.seconds) * 1000
                + Double(elapsed.components.attoseconds) / 1e15
        }
        return times.sorted()[count / 2]
    }

    /// The view in a window that is laid out and drawn but never shown.
    static func window(_ view: some View, size: NSSize, dark: Bool = false) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: view)
        window.setContentSize(size)
        window.layoutIfNeeded()
        window.displayIfNeeded()
        return window
    }
}
