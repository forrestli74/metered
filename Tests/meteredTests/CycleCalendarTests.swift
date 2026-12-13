import XCTest
@testable import metered

final class CycleCalendarTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        CycleCalendar.makeDate(year: y, month: m, day: d, calendar: cal)!
    }

    func testClampAndOrdinal() {
        XCTAssertEqual(CycleCalendar.clampDay(0), 1)
        XCTAssertEqual(CycleCalendar.clampDay(40), 31)
        XCTAssertEqual(CycleCalendar.ordinal(1), "1st")
        XCTAssertEqual(CycleCalendar.ordinal(2), "2nd")
        XCTAssertEqual(CycleCalendar.ordinal(3), "3rd")
        XCTAssertEqual(CycleCalendar.ordinal(11), "11th")
        XCTAssertEqual(CycleCalendar.ordinal(22), "22nd")
    }

    func testDaysInMonthLeapYear() {
        XCTAssertEqual(CycleCalendar.daysInMonth(year: 2024, month: 2, calendar: cal), 29)
        XCTAssertEqual(CycleCalendar.daysInMonth(year: 2025, month: 2, calendar: cal), 28)
    }

    func testCycleStartingOnFirstIsCalendarMonth() {
        let w = CycleCalendar.cycleWindow(for: date(2026, 3, 10), startDay: 1, calendar: cal)
        XCTAssertEqual(w.days.count, 31)
        XCTAssertEqual(w.todayIndex, 9)
        XCTAssertEqual(w.days.first, date(2026, 3, 1))
    }

    func testMidMonthCycleBeforeAnchorUsesPreviousMonth() {
        let w = CycleCalendar.cycleWindow(for: date(2026, 3, 5), startDay: 15, calendar: cal)
        XCTAssertEqual(w.days.first, date(2026, 2, 15))
        XCTAssertEqual(w.days.last, date(2026, 3, 14))
        XCTAssertEqual(w.days[w.todayIndex], date(2026, 3, 5))
    }

    func testStartDay31ClampsToShortMonths() {
        // February has no 31st: cycle starts Feb 28 and ends the day before Mar 31.
        let w = CycleCalendar.cycleWindow(for: date(2026, 3, 1), startDay: 31, calendar: cal)
        XCTAssertEqual(w.days.first, date(2026, 2, 28))
        XCTAssertEqual(w.days.last, date(2026, 3, 30))
        XCTAssertEqual(w.days[w.todayIndex], date(2026, 3, 1))
    }

    func testYearBoundary() {
        let w = CycleCalendar.cycleWindow(for: date(2026, 1, 3), startDay: 20, calendar: cal)
        XCTAssertEqual(w.days.first, date(2025, 12, 20))
        XCTAssertEqual(w.days.last, date(2026, 1, 19))
    }

    func testTodayIsAlwaysInsideWindow() {
        for start in 1...31 {
            for offset in stride(from: 0, to: 400, by: 7) {
                let d = cal.date(byAdding: .day, value: offset, to: date(2025, 1, 1))!
                let w = CycleCalendar.cycleWindow(for: d, startDay: start, calendar: cal)
                XCTAssertTrue(cal.isDate(w.days[w.todayIndex], inSameDayAs: d), "start \(start), \(d)")
            }
        }
    }
}
