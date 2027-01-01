import AppKit
import SwiftUI

/// The app's usage dashboard — a KPI strip, monthly trend, desktop usage, correction
/// accuracy, busiest weekday, and a streak calendar. Computed from `LifetimeStatsStore`, a
/// running tally that's independent of `RunLog`'s own history — so History Limit,
/// Auto-Delete Recordings, and manual deletes never make these numbers go backwards.
/// Nothing here is benchmarked against other users, because Shush only ever sees this
/// machine.
struct StatsDashboard: View {
    @State private var lifetimeStore = LifetimeStatsStore.shared
    @State private var settings = Settings.shared
    // `merged`: this device's totals plus every synced device's last-pushed snapshot. Equals
    // `current` when signed out or never synced, so this is a strict superset of prior behavior.
    private var stats: DictationStats {
        DictationStats(stats: lifetimeStore.merged, language: settings.appLanguage)
    }

    private let sideColumn: CGFloat = 270

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Space.roomy) {
                if lifetimeStore.merged.totalRuns == 0 {
                    EmptyPage(
                        title: L.t("No stats yet", "لا توجد إحصائيات بعد"),
                        detail: L.t("Dictate something — the numbers fill in from there.", "ابدأ بالإملاء وستظهر أرقامك هنا.")
                    )
                        .frame(minHeight: 300)
                } else {
                    let stats = stats
                    KPIStrip(stats: stats)

                    HStack(alignment: .top, spacing: DS.Space.roomy) {
                        MonthlyTrendCard(stats: stats)
                        DesktopUsageCard(usage: stats.appUsage)
                            .frame(width: sideColumn)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: DS.Space.roomy) {
                        StreakCard(stats: stats)
                        CorrectionAccuracyCard(stats: stats)
                            .frame(width: sideColumn)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: DS.Space.roomy) {
                        BusiestWeekdayCard(stats: stats)
                        DictionaryFixesCard(stats: stats)
                            .frame(width: sideColumn)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, DS.Space.panel)
            .padding(.top, DS.Space.base)
            .padding(.bottom, DS.Space.panel)
        }
    }
}

// MARK: - Data

private struct AppUsage: Identifiable {
    var id: String { bundleID ?? name }
    let name: String
    let bundleID: String?
    let runCount: Int
    let fraction: Double
}

private struct StreakDay: Identifiable {
    var id: Date { date }
    let date: Date
    let count: Int
}

private struct MonthLabel: Identifiable {
    var id: Int { columnIndex }
    let columnIndex: Int
    let text: String
}

/// The days one page of the streak grid shows.
enum StreakWindow {
    /// From a Sunday, so each column is one calendar week. The newest page ends today, and each
    /// older one on the Saturday before the next page starts.
    static func days(page: Int, weeks: Int, today: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        let intoWeek = calendar.component(.weekday, from: today) - 1
        guard
            let start = calendar.date(byAdding: .day, value: -((page + 1) * weeks - 1) * 7 - intoWeek, to: today),
            let saturday = calendar.date(byAdding: .day, value: weeks * 7 - 1, to: start)
        else { return nil }
        return (start, min(saturday, today))
    }
}

private struct StreakInfo {
    /// Sunday-first columns, oldest week to newest, matching a GitHub contribution graph.
    let columns: [[StreakDay?]]
    let monthLabels: [MonthLabel]
    let current: Int
    let longest: Int
    /// Consecutive active days ending today (or yesterday) — outlined in the grid.
    let currentStreakDates: Set<Date>
    /// False once paging has gone back far enough that another page would still be
    /// entirely before the very first recorded day.
    let canGoOlder: Bool
}

private struct MonthPoint: Identifiable {
    var id: String { key }
    let key: String
    let label: String
    let words: Int
    let fraction: Double
}

private struct WeekdayCount: Identifiable {
    var id: String { label }
    let label: String
    let count: Int
    let fraction: Double
}

private struct DictationStats {
    let stats: LifetimeStats
    let language: AppLanguage

    private static let westernLocale = Locale(identifier: "en_US")

    func formatInt(_ value: Int) -> String {
        value.formatted(.number.locale(Self.westernLocale))
    }

    var wordsPerMinute: Double {
        let totalMinutes = stats.totalAudioSeconds / 60
        guard totalMinutes > 0.05 else { return 0 }
        return Double(stats.totalWords) / totalMinutes
    }

    var totalWords: Int { stats.totalWords }
    var wordsCorrected: Int { stats.wordsCorrected }
    var dictionaryFixes: Int { stats.dictionaryFixes }

    /// This calendar month's words vs last month's, as a percent change. Nil until there's
    /// a previous month to compare against.
    var monthOverMonth: Double? {
        let calendar = Calendar.current
        let now = Date()
        guard let thisMonthStart = calendar.dateInterval(of: .month, for: now)?.start,
              let lastMonthStart = calendar.date(byAdding: .month, value: -1, to: thisMonthStart)
        else { return nil }

        let thisMonth = stats.monthWords[LifetimeStatsStore.monthKey(thisMonthStart, calendar: calendar)] ?? 0
        let lastMonth = stats.monthWords[LifetimeStatsStore.monthKey(lastMonthStart, calendar: calendar)] ?? 0
        guard lastMonth > 0 else { return nil }
        return (Double(thisMonth) - Double(lastMonth)) / Double(lastMonth) * 100
    }

    /// "14.2h", or minutes once under an hour — total time spent dictating, lifetime.
    var totalTimeFormatted: String {
        let hours = stats.totalAudioSeconds / 3600
        if hours >= 1 {
            return language.isArabic
                ? String(format: "%.1f س", hours)
                : String(format: "%.1fh", hours)
        }
        let mins = max(Int(stats.totalAudioSeconds / 60), 0)
        return language.isArabic ? "\(mins) د" : "\(mins)m"
    }

    var avgWordsPerSession: Int {
        guard stats.totalRuns > 0 else { return 0 }
        return Int((Double(stats.totalWords) / Double(stats.totalRuns)).rounded())
    }

    /// Share of dictated words the dictionary had to auto-correct — the inverse of this is
    /// shown as "accuracy".
    var correctionRatePercent: Double {
        guard stats.totalWords > 0 else { return 0 }
        return Double(stats.wordsCorrected) / Double(stats.totalWords) * 100
    }

    var appUsage: [AppUsage] {
        let tallies = Array(stats.appTallies.values)
        guard !tallies.isEmpty else { return [] }
        let total = tallies.reduce(0) { $0 + $1.count }
        return tallies.map { tally in
            AppUsage(
                name: tally.name,
                bundleID: tally.bundleID,
                runCount: tally.count,
                fraction: Double(tally.count) / Double(total)
            )
        }
        .sorted { $0.runCount > $1.runCount }
    }

    /// The last 6 calendar months' word counts, oldest first, each normalized against the
    /// tallest month in the window for bar heights.
    var monthlyTrend: [MonthPoint] {
        let calendar = Calendar.current
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.dateFormat = language.isArabic ? "MMMM" : "MMM"

        let points: [(key: String, label: String, words: Int)] = (0...5).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .month, value: -offset, to: now) else { return nil }
            let key = LifetimeStatsStore.monthKey(date, calendar: calendar)
            return (key, formatter.string(from: date), stats.monthWords[key] ?? 0)
        }
        let maxWords = max(points.map(\.words).max() ?? 1, 1)
        return points.map { MonthPoint(key: $0.key, label: $0.label, words: $0.words, fraction: Double($0.words) / Double(maxWords)) }
    }

    /// Every recorded day's count, bucketed by weekday (Monday first) and summed across all
    /// history — which day of the week you tend to dictate most.
    var busiestWeekdays: [WeekdayCount] {
        let calendar = Calendar.current
        var totals = [Int](repeating: 0, count: 7) // Mon = 0 ... Sun = 6
        for (key, count) in stats.dayCounts {
            guard let date = LifetimeStatsStore.date(fromDayKey: key, calendar: calendar) else { continue }
            let sundayFirst = calendar.component(.weekday, from: date) - 1 // Sun = 0
            totals[(sundayFirst + 6) % 7] += count
        }
        let maxTotal = max(totals.max() ?? 1, 1)
        let labels = language.isArabic
            ? ["الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت", "الأحد"]
            : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return (0..<7).map { WeekdayCount(label: labels[$0], count: totals[$0], fraction: Double(totals[$0]) / Double(maxTotal)) }
    }

    /// GitHub-style streak: every calendar day in the visible window, how many recordings
    /// happened ("were you here" not "did you inject text"), plus the current and longest
    /// consecutive-day runs across all history. Built
    /// from the lifetime day-count tally, so deleted entries don't erase the streak.
    ///
    /// `page` pages the visible window back one full width (0 = the most recent weeks,
    /// ending today). Current/longest streak and the current-streak outline are always
    /// computed against *all* history, independent of which page is showing.
    func streak(page: Int, weeksSpanned: Int = 20) -> StreakInfo {
        let calendar = Calendar.current
        let dayOf: (Date) -> Date = { calendar.startOfDay(for: $0) }

        let counts: [Date: Int] = stats.dayCounts.reduce(into: [:]) { result, entry in
            guard let date = LifetimeStatsStore.date(fromDayKey: entry.key, calendar: calendar) else { return }
            result[dayOf(date)] = entry.value
        }

        let today = dayOf(Date())
        guard let (start, windowEnd) = StreakWindow.days(
            page: page, weeks: weeksSpanned, today: today, calendar: calendar)
        else {
            return StreakInfo(columns: [], monthLabels: [], current: 0, longest: 0, currentStreakDates: [], canGoOlder: false)
        }

        var days: [StreakDay] = []
        var cursor = start
        while cursor <= windowEnd {
            days.append(StreakDay(date: cursor, count: counts[cursor] ?? 0))
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor)!
        }

        var columns = Array(repeating: [StreakDay?](repeating: nil, count: 7), count: weeksSpanned)
        for day in days {
            let weekday = calendar.component(.weekday, from: day.date) - 1 // Sun = 0
            let daysFromStart = calendar.dateComponents([.day], from: start, to: day.date).day ?? 0
            let week = daysFromStart / 7
            guard columns.indices.contains(week) else { continue }
            columns[week][weekday] = day
        }

        var monthLabels: [MonthLabel] = []
        var lastMonth: Int?
        let monthFormatter = DateFormatter()
        monthFormatter.locale = language.locale
        monthFormatter.dateFormat = language.isArabic ? "MMMM" : "MMM"
        for (index, column) in columns.enumerated() {
            guard let first = column.compactMap({ $0 }).first else { continue }
            let month = calendar.component(.month, from: first.date)
            if index == 0 || month != lastMonth {
                monthLabels.append(MonthLabel(columnIndex: index, text: monthFormatter.string(from: first.date)))
            }
            lastMonth = month
        }

        // Longest run over *all* history, not just the visible window.
        let activeDays = Set(counts.keys).sorted()
        var longest = 0
        var run = 0
        var previous: Date?
        for day in activeDays {
            if let previous, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = day
        }

        // Current streak: consecutive active days ending today (or yesterday, so a streak
        // isn't reported broken before today has actually ended).
        var current = 0
        var currentStreakDates: Set<Date> = []
        var probe = counts[today] != nil ? today : calendar.date(byAdding: .day, value: -1, to: today)!
        while counts[probe] != nil {
            current += 1
            currentStreakDates.insert(probe)
            probe = calendar.date(byAdding: .day, value: -1, to: probe)!
        }

        let earliestActive = activeDays.first
        let canGoOlder = earliestActive.map { $0 < start } ?? false

        return StreakInfo(
            columns: columns,
            monthLabels: monthLabels,
            current: current,
            longest: longest,
            currentStreakDates: currentStreakDates,
            canGoOlder: canGoOlder
        )
    }
}

// MARK: - Shared card pieces

private struct StatCard<Content: View>: View {
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: alignment, spacing: DS.Space.base) { content }
            .padding(DS.Space.wide)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .card()
    }
}

/// A card's title.
private struct CardHeader: View {
    let title: String

    var body: some View {
        Text(title).font(DS.Font.cardTitle).foregroundStyle(DS.Color.textPrimary)
    }
}

// MARK: - KPI strip

private struct KPIStrip: View {
    let stats: DictationStats

    var body: some View {
        let streak = stats.streak(page: 0)
        HStack(spacing: DS.Space.base) {
            KPITile(
                value: stats.formatInt(stats.totalWords),
                label: L.t("Total words", "إجمالي الكلمات"),
                sub: trendSubtitle, tint: DS.Color.wordsTint, subColor: trendColor
            )
            KPITile(
                value: stats.wordsPerMinute > 0 ? "\(Int(stats.wordsPerMinute.rounded()))" : "—",
                label: L.t("Words per minute", "كلمة في الدقيقة"),
                sub: L.t("avg \(stats.avgWordsPerSession) / session", "متوسط \(stats.avgWordsPerSession) / جلسة"),
                tint: DS.Color.speedTint
            )
            KPITile(
                value: stats.totalTimeFormatted,
                label: L.t("Total time", "الوقت الإجمالي"),
                sub: L.t(
                    L.english(stats.stats.totalRuns, "session", number: stats.formatInt(stats.stats.totalRuns)),
                    ArabicNoun.sessions.counted(stats.stats.totalRuns, number: stats.formatInt(stats.stats.totalRuns))
                ),
                tint: DS.Color.timeTint
            )
            KPITile(
                value: "\(streak.current)",
                label: L.t("Day streak", "أيام متتالية"),
                sub: L.t("best \(L.english(streak.longest, "day"))", "الأفضل \(ArabicNoun.days.counted(streak.longest))"),
                tint: DS.Color.streakTint
            )
            KPITile(
                value: String(format: "%.1f%%", stats.correctionRatePercent),
                label: L.t("Correction rate", "نسبة التصحيح"),
                sub: L.t("\(stats.dictionaryFixes) \(stats.dictionaryFixes == 1 ? "fix" : "fixes")", ArabicNoun.fixes.counted(stats.dictionaryFixes)),
                tint: DS.Color.correctionTint
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var trendSubtitle: String {
        guard let trend = stats.monthOverMonth else { return L.t("this month", "هذا الشهر") }
        let arrow = trend >= 0 ? "↑" : "↓"
        let pct = abs(Int(trend.rounded()))
        return L.t("\(arrow) \(pct)% this month", "\(arrow) \(pct)% هذا الشهر")
    }

    private var trendColor: Color { (stats.monthOverMonth ?? 0) >= 0 ? DS.Color.textSecondary : DS.Color.danger }
}

private struct KPITile: View {
    let value: String
    let label: String
    let sub: String
    let tint: DS.Color.Tint
    var subColor: Color = DS.Color.textSecondary

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.hair) {
            Text(value)
                .font(DS.Font.metricValue)
                .foregroundStyle(tint.number)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label).font(DS.Font.meta).foregroundStyle(DS.Color.textSecondary)
            Text(sub).font(DS.Font.meta).foregroundStyle(subColor)
        }
        .padding(DS.Space.roomy)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tint.accent.opacity(0.14))
        .background(DS.Color.surface)
        .overlay(alignment: .top) { tint.accent.frame(height: 4) }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.card)
                .strokeBorder(tint.accent.opacity(0.38), lineWidth: DS.Border.hairline)
        )
    }
}

// MARK: - Monthly trend

private struct MonthlyTrendCard: View {
    let stats: DictationStats

    var body: some View {
        StatCard {
            CardHeader(title: L.t("Monthly words dictated", "الكلمات المُملَاة شهرياً"))

            HStack(alignment: .bottom, spacing: DS.Space.roomy) {
                ForEach(stats.monthlyTrend) { point in
                    VStack(spacing: DS.Space.tight) {
                        Text(stats.formatInt(point.words))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.Color.textTertiary)
                        RoundedRectangle(cornerRadius: DS.Radius.chip)
                            // The current month in amber.
                            .fill(point.id == stats.monthlyTrend.last?.id ? DS.Color.accent : DS.Color.primary)
                            .frame(height: max(point.fraction * 130, 4))
                        Text(point.label)
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.Color.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 170)
        }
    }
}

// MARK: - Desktop usage

private struct DesktopUsageCard: View {
    let usage: [AppUsage]

    var body: some View {
        StatCard {
            HStack {
                CardHeader(title: L.t("Desktop usage", "الاستخدام حسب التطبيق"))
                Spacer()
                Text(L.t(L.english(usage.count, "app"), ArabicNoun.apps.counted(usage.count))).font(DS.Font.meta).foregroundStyle(DS.Color.textTertiary)
            }

            if usage.isEmpty {
                Text(L.t("Dictate into a few different apps to see this fill in.", "أملِ داخل عدة تطبيقات مختلفة لتظهر الإحصائيات هنا."))
                    .font(DS.Font.label)
                    .foregroundStyle(DS.Color.textSecondary)
            } else {
                VStack(spacing: DS.Space.base) {
                    ForEach(usage.prefix(6)) { app in
                        row(app)
                    }
                }
            }
        }
    }

    private func row(_ app: AppUsage) -> some View {
        let countText = app.runCount.formatted(.number.locale(Locale(identifier: "en_US")))
        return VStack(spacing: DS.Space.tight) {
            HStack(spacing: DS.Space.snug) {
                AppIcon(bundleID: app.bundleID).frame(width: 16, height: 16)
                Text(app.name)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text("\(countText) · \(Int((app.fraction * 100).rounded()))%")
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            DynamicBar(fraction: app.fraction, tint: DS.Color.primary)
                .frame(height: 6)
        }
    }
}

/// A proportional fill bar sized entirely by its container's flexible layout — no
/// `GeometryReader`. `GeometryReader` has no well-defined "ideal size," and asking for one
/// as a `Grid` cell (`UsageBar`) or between rigid `HStack` siblings (`BusiestWeekdayCard`)
/// let the reported width balloon far past the actual window, which is what was blowing the
/// whole dashboard's layout out past its edge whenever the sidebar toggled changed the
/// available width. `.scaleEffect` only affects rendering, not layout, so the fill can shrink
/// from a full-width shape without ever telling its parent it needs more room than it has —
/// and because it's driven by the container's live width on every layout pass, it stays
/// correct through the sidebar's expand/collapse animation instead of needing a remeasure.
private struct DynamicBar: View {
    let fraction: Double
    let tint: Color
    var minimumVisibleFraction: Double = 0.08

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: DS.Radius.chip)
                .fill(DS.Color.raised)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            RoundedRectangle(cornerRadius: DS.Radius.chip)
                .fill(tint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(x: max(fraction, minimumVisibleFraction), y: 1, anchor: .leading)
        }
    }
}

/// The real running app icon, looked up by bundle id and cached — falls back to a generic
/// glyph for runs recorded before app-tracking existed.
private struct AppIcon: View {
    let bundleID: String?

    var body: some View {
        if let bundleID, let image = AppIconCache.shared.icon(for: bundleID) {
            Image(nsImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: "app.dashed")
                .foregroundStyle(DS.Color.textSecondary)
        }
    }
}

@MainActor
private final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage] = [:]

    func icon(for bundleID: String) -> NSImage? {
        if let cached = cache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = image
        return image
    }
}

// MARK: - Correction accuracy / fixes / busiest weekday

private struct CorrectionAccuracyCard: View {
    let stats: DictationStats

    var body: some View {
        StatCard {
            CardHeader(title: L.t("Correction accuracy", "دقة التصحيح"))
            Text(String(format: "%.1f%%", 100 - stats.correctionRatePercent))
                .font(DS.Font.heavy(34))
                .foregroundStyle(DS.Color.primary)
            Text(L.t(
                "\(stats.formatInt(stats.wordsCorrected)) of \(L.english(stats.totalWords, "word", number: stats.formatInt(stats.totalWords))) auto-corrected",
                "\(stats.formatInt(stats.wordsCorrected)) من \(ArabicNoun.ofWords.counted(stats.totalWords, number: stats.formatInt(stats.totalWords))) تم تصحيحها تلقائياً"
            ))
                .font(DS.Font.meta)
                .foregroundStyle(DS.Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct DictionaryFixesCard: View {
    let stats: DictationStats

    var body: some View {
        StatCard {
            CardHeader(title: L.t("Correction rules fired", "قواعد التصحيح المُطبّقة"))
            Text("\(stats.formatInt(stats.dictionaryFixes))")
                .font(DS.Font.heavy(34))
                .foregroundStyle(DS.Color.textPrimary)
        }
    }
}

private struct BusiestWeekdayCard: View {
    let stats: DictationStats

    var body: some View {
        StatCard {
            CardHeader(title: L.t("Busiest day of week", "أكثر أيام الأسبوع نشاطاً"))

            VStack(spacing: DS.Space.snug) {
                ForEach(stats.busiestWeekdays) { day in
                    HStack(spacing: DS.Space.snug) {
                        Text(day.label)
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.Color.textTertiary)
                            .frame(width: stats.language.isArabic ? 48 : 30, alignment: .leading)
                        DynamicBar(
                            fraction: day.fraction,
                            tint: day.fraction >= 0.999 ? DS.Color.accent : DS.Color.primary
                        )
                        .frame(height: 14)
                    }
                }
            }
        }
    }
}

// MARK: - Streak

private struct StreakCard: View {
    let stats: DictationStats

    @State private var page = 0
    /// Width available to the grid, excluding the page-arrow gutters either side —
    /// measured live so the number of weeks shown adapts to the card's actual width.
    @State private var gridWidth: CGFloat = 0

    private let cell: CGFloat = 16
    private let spacing: CGFloat = 4
    private var gutter: CGFloat { stats.language.isArabic ? 44 : 38 }

    /// However many weeks fit at a fixed, GitHub-style cell size — filling the card by
    /// showing more history rather than blowing up individual squares.
    private var weeksSpanned: Int {
        guard gridWidth > 0 else { return 20 }
        let weeks = Int((gridWidth - gutter + spacing) / (cell + spacing))
        return max(8, weeks)
    }

    var body: some View {
        let streak = stats.streak(page: page, weeksSpanned: weeksSpanned)
        StatCard {
            HStack {
                CardHeader(title: L.t("\(streak.current) day streak", "سلسلة \(ArabicNoun.ofDays.counted(streak.current))"))
                Spacer()
                Text(L.t("Longest: \(L.english(streak.longest, "day"))", "الأطول: \(ArabicNoun.days.counted(streak.longest))"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.Color.textTertiary)
            }

            HStack(alignment: .top, spacing: DS.Space.snug) {
                PageButton(systemName: "chevron.left", enabled: streak.canGoOlder) { page += 1 }

                // `Color.clear` has no intrinsic size and genuinely fills whatever this
                // slot is offered; `StreakGrid` itself hugs its (fixed-size) content, so
                // measuring the grid directly would never see more than what it just
                // drew. This sizer sits behind it purely to report the true slot width.
                ZStack(alignment: .topLeading) {
                    Color.clear
                    StreakGrid(
                        streak: streak,
                        weeksSpanned: weeksSpanned,
                        cell: cell,
                        spacing: spacing,
                        gutter: gutter,
                        isArabic: stats.language.isArabic
                    )
                }
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }

                PageButton(systemName: "chevron.right", enabled: page > 0) { page -= 1 }
            }

            HStack {
                HStack(spacing: DS.Space.tight) {
                    Text(L.t("More", "أكثر")).font(DS.Font.meta).foregroundStyle(DS.Color.textTertiary)
                    ForEach(Array(StreakGrid.scale.reversed().enumerated()), id: \.offset) { _, shade in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(shade)
                            .frame(width: 12, height: 12)
                    }
                    Text(L.t("Less", "أقل")).font(DS.Font.meta).foregroundStyle(DS.Color.textTertiary)
                }
                Spacer()
                HStack(spacing: DS.Space.tight) {
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(DS.Color.accent, lineWidth: 1.5)
                        .frame(width: 12, height: 12)
                    Text(L.t("Current streak", "السلسلة الحالية")).font(DS.Font.meta).foregroundStyle(DS.Color.textTertiary)
                }
            }
        }
    }

}

private struct PageButton: View {
    let systemName: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .flipsForRightToLeftLayoutDirection(true)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(enabled ? DS.Color.textSecondary : DS.Color.textTertiary.opacity(0.4))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .padding(.top, 20) // roughly centers on the month-label + grid block below it
    }
}

private struct StreakGrid: View {
    /// Quietest to busiest, above the empty colour.
    static var scale: [Color] { [DS.Color.raised, DS.Color.streakLow, DS.Color.streakMiddle, DS.Color.primary] }

    let streak: StreakInfo
    let weeksSpanned: Int
    let cell: CGFloat
    let spacing: CGFloat
    let gutter: CGFloat
    let isArabic: Bool

    private var maxCount: Int {
        max(streak.columns.flatMap { $0 }.compactMap { $0?.count }.max() ?? 1, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.tight) {
            // Month labels placed with leading padding so they track columns in both LTR and RTL.
            ZStack(alignment: .topLeading) {
                Color.clear.frame(height: 14)
                ForEach(streak.monthLabels) { label in
                    Text(label.text)
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.Color.textTertiary)
                        .fixedSize()
                        .padding(.leading, gutter + CGFloat(label.columnIndex) * (cell + spacing))
                }
            }

            HStack(alignment: .top, spacing: spacing) {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(0..<7, id: \.self) { row in
                        Text(weekdayLabel(row))
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.Color.textTertiary)
                            .frame(width: gutter - spacing, height: cell, alignment: .leading)
                            .fixedSize()
                    }
                }

                HStack(spacing: spacing) {
                    ForEach(Array(streak.columns.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: spacing) {
                            ForEach(0..<7, id: \.self) { row in
                                dayCell(week[row])
                            }
                        }
                    }
                }
            }
        }
    }

    private func weekdayLabel(_ row: Int) -> String {
        if isArabic {
            return ["أحد", "إثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"][row]
        }
        return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][row]
    }

    private func dayCell(_ day: StreakDay?) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color(for: day))
            .frame(width: cell, height: cell)
            .overlay {
                if let day, streak.currentStreakDates.contains(day.date) {
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(DS.Color.accent, lineWidth: 1.5)
                }
            }
    }

    private func color(for day: StreakDay?) -> Color {
        guard let day, day.count > 0 else { return Self.scale[0] }
        let intensity = min(Double(day.count) / Double(maxCount), 1.0)
        return Self.scale[min(Int(intensity * 3) + 1, 3)]
    }
}
