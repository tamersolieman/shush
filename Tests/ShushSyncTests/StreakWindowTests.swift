import Foundation
import Testing
@testable import Shush

@Suite("Streak pages")
struct StreakWindowTests {
    @Test("Pages follow each other without a gap, whatever day it is", arguments: 0..<7)
    func contiguous(offset: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Africa/Cairo"))
        let sunday = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27)))
        let today = try #require(calendar.date(byAdding: .day, value: offset, to: sunday))

        var newer = try #require(StreakWindow.days(page: 0, weeks: 20, today: today, calendar: calendar))
        #expect(newer.end == today)
        for page in 1...3 {
            let older = try #require(StreakWindow.days(page: page, weeks: 20, today: today, calendar: calendar))
            #expect(calendar.date(byAdding: .day, value: 1, to: older.end) == newer.start)
            #expect(calendar.component(.weekday, from: older.start) == 1)
            #expect(calendar.dateComponents([.day], from: older.start, to: older.end).day == 139)
            newer = older
        }
    }
}
