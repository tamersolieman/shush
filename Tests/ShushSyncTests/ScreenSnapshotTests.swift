import AppKit
import Foundation
@testable import ShushDictionary
import SwiftUI
import Testing
@testable import Shush

/// Draws every screen with made-up data into PNG files, to compare with `docs/redesign/mockups`.
///
///     SHUSH_BENCH=1 SHUSH_SHOTS=/tmp/shots CFFIXED_USER_HOME=$(mktemp -d) make test
@Suite("Screen pictures", .serialized, .enabled(if: ScreenFixtures.isSandboxed && ScreenFixtures.shots != nil))
@MainActor
struct ScreenSnapshotTests {
    @Test("Every screen, light and dark")
    func pictures() async throws {
        let (limit, appearance, language) = (
            Settings.shared.historyLimit, Settings.shared.appearance, Settings.shared.appLanguage
        )
        defer {
            Settings.shared.historyLimit = limit
            Settings.shared.appearance = appearance
            Settings.shared.appLanguage = language
        }
        try ScreenFixtures.seed()
        seedWords()
        let controller = DictationController()

        for lang in AppLanguage.allCases {
            Settings.shared.appLanguage = lang
            let prefix = lang == .arabic ? "ar-" : ""
            for dark in [false, true] {
                let mode = dark ? "dark" : "light"
                let pages: [(String, MainWindow.Section, SettingsSection, CGFloat)] = [
                    ("dashboard", .dashboard, .simple, 860), ("transcripts", .transcripts, .simple, 720),
                    ("dictionary", .dictionary, .simple, 720), ("snippets", .snippets, .simple, 720),
                    ("settings-simple", .settings, .simple, 720), ("settings-general", .settings, .general, 900),
                    ("settings-dictation", .settings, .dictation, 940), ("settings-writing", .settings, .writing, 720),
                ]
                for (name, section, settings, height) in pages {
                    try await shoot(
                        MainWindow(controller: controller, section: section, settingsSection: settings),
                        size: NSSize(width: 1100, height: height), name: "\(prefix)\(name)-\(mode)", dark: dark)
                }
                if !dark {
                    try await shoot(
                        MainWindow(controller: controller, section: .dashboard, settingsSection: .simple, sidebarVisible: false),
                        size: NSSize(width: 1100, height: 860), name: "\(prefix)dashboard-collapsed-\(mode)", dark: dark)
                }
                try await shoot(popups, size: NSSize(width: 960, height: 760), name: "\(prefix)popups-\(mode)", dark: dark)
                try await shoot(rewrites, size: NSSize(width: 400, height: 760), name: "\(prefix)rewrite-\(mode)", dark: dark)
                try await shoot(pills, size: NSSize(width: 940, height: 500), name: "\(prefix)pills-\(mode)", dark: dark)
                try await shoot(dialogs, size: NSSize(width: 1640, height: 700), name: "\(prefix)dialogs-\(mode)", dark: dark)
            }
        }
    }

    private func seedWords() {
        for word in [
            DictionaryWord(write: "Claude Code", mishearings: ["cloth code", "cloud code"], note: "The coding tool", whenItFits: []),
            DictionaryWord(write: "Nexus", mishearings: ["next us"], note: "Scaling framework", whenItFits: ["next us"]),
            DictionaryWord(write: "Jira", mishearings: ["جيرا", "gear a"], note: "Issue tracker", whenItFits: []),
        ] {
            DictionaryStore.shared.save(word, replacing: word.write)
        }
        if SnippetStore.shared.snippets.isEmpty {
            SnippetStore.shared.add(Snippet(id: UUID(), cue: "my calendly", text: "calendly.com/your-name", isEnabled: true))
            SnippetStore.shared.add(Snippet(id: UUID(), cue: "my signature", text: "Best regards, Sam", isEnabled: true))
        }
    }

    private var popups: some View {
        let correction = CorrectionDiff.Correction(hear: "cloth code", write: "Claude Code")
        let fit = FitNotice(
            changes: [FitChange(heard: "beige", write: "page", ordinal: 0, total: 1)], typed: "", original: "", runID: nil, target: nil)
        return HStack(alignment: .top, spacing: 40) {
            VStack(spacing: 20) {
                pill(.listening, "", level: 0.8)
                pill(.listening, "عايز أأجل الاجتماع ده لبعد بكرة لو ينفع", level: 0.8, arabic: true)
                pill(.listening, "", level: 0.8, download: 40)
                pill(.finishing, "")
                pill(.error("Microphone access is off"), "")
                pill(.notice("Arabic is ready. Tap Space while holding your key to switch."), "")
            }
            VStack(spacing: 20) {
                CorrectionToastView(correction: correction, onSave: {}, onDismiss: {})
                FitNoticeView(notice: fit, onDismiss: {})
                UpdateNotice(version: "0.13.0", download: {}).frame(width: 440)
                rewrite("The data team needs one more day to finish.", nil)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DS.Color.background)
        .shushEnvironment()
    }

    private var rewrites: some View {
        VStack(spacing: 24) {
            rewrite("The data team needs one more day to finish.", nil)
            rewrite(nil, nil)
            rewrite("The data team needs one more day to finish.", "Could not replace it. Copy and paste instead.")
            rewrite(String(repeating: "The data team needs one more day to finish the report. ", count: 14), nil)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DS.Color.background)
        .shushEnvironment()
    }

    private func rewrite(_ result: String?, _ problem: String?) -> some View {
        RewriteView(
            original: "The data team need one more day to finish.", app: nil, close: {},
            sample: (result, problem)
        )
        .frame(height: result?.count ?? 0 > 200 ? RewriteView.maxHeight : problem != nil ? 130 : 100)
    }

    private var pills: some View {
        let english = "Please move the planning meeting to Thursday morning, send the new time to the whole team "
            + "and ask them to bring the latest numbers with them"
        let arabic = "عايز أأجل اجتماع التخطيط ليوم الخميس الصبح وابعت الميعاد الجديد لكل الفريق "
            + "واطلب منهم يجيبوا آخر الأرقام معاهم"
        return HStack(alignment: .top, spacing: 30) {
            VStack(spacing: 20) {
                pill(.listening, "", level: 0.8)
                pill(.listening, "Send the new time to the team", level: 0.8)
                pill(.listening, english, level: 0.8)
                pill(.finishing, "")
            }
            VStack(spacing: 20) {
                pill(.listening, "", level: 0.8, arabic: true)
                pill(.listening, "ابعت الميعاد الجديد للفريق", level: 0.8, arabic: true)
                pill(.listening, arabic, level: 0.8, arabic: true)
                pill(.finishing, "", arabic: true)
                pill(.listening, arabic + " وبعدين افتح Google Meet", level: 0.8, arabic: true)
                pill(.listening, arabic + " هل ده مناسب؟", level: 0.8, arabic: true)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DS.Color.background)
        .shushEnvironment()
    }

    private func pill(
        _ state: DictationController.State, _ words: String, level: Float = 0, arabic: Bool = false,
        download: Int? = nil
    ) -> some View {
        HUDPill(state: state, transcript: words, level: { level }, isArabic: arabic, download: download)
    }

    private var dialogs: some View {
        let run = DictationRun(
            date: Date(), engine: "Apple", audioSeconds: 3, processSeconds: 0.3,
            text: "We will try next us for the two teams")
        return HStack(alignment: .top, spacing: 30) {
            FixWordSheet(run: run)
            DictionaryEditor(word: DictionaryStore.shared.entries.isEmpty ? nil
                : DictionaryWord.group(DictionaryStore.shared.entries).first) { _ in }
            VStack(spacing: 30) {
                SnippetEditor(snippet: nil) { _ in }
            }
            ChangelogSheet(currentVersion: "0.12.1")
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DS.Color.background)
        .shushEnvironment()
    }

    private func shoot(_ view: some View, size: NSSize, name: String, dark: Bool) async throws {
        let directory = URL(fileURLWithPath: try #require(ScreenFixtures.shots))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        Settings.shared.appearance = dark ? .dark : .light
        let window = ScreenFixtures.window(view, size: size, dark: dark)
        defer { window.close() }
        // Lets measurements and animations settle before the picture is taken.
        try await Task.sleep(for: .milliseconds(400))
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        let bitmap = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:]))
            .write(to: directory.appendingPathComponent("\(name).png"))
    }
}
