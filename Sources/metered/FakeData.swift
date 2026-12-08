import AppKit
import SwiftUI

enum FakeData {
    static let palette: [UInt32] = [
        0x7FA6FF, 0xF0C069, 0x6FD8BF, 0x86D98A, 0xC79BFF, 0xF08FA8, 0x7FD1E8, 0xD9A66B
    ]

    private static let appLimit = 20

    static func color(for index: Int) -> Color {
        Color(hex: palette[index % palette.count])
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Generates synthetic multi-month history + today's hourly samples for offscreen rendering / previews.
    static func makeStore(monthsBack: Int = 7) -> UsageStoreFile {
        let mb = 1024.0 * 1024.0
        var rng = Mulberry32(seed: 0x6D65_7465)
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        let nowHour = cal.component(.hour, from: now)

        let specs = runningApps(limit: appLimit) + [RunningApp(id: Background.id, name: Background.name, icon: nil)]
        let count = max(specs.count, 1)

        let rawWeights = (0..<count).map { _ in 0.45 + rng.next() * 1.55 }
        let weightSum = rawWeights.reduce(0, +)
        let weights = rawWeights.map { $0 / weightSum }
        let upRatios = (0..<count).map { _ in 0.08 + rng.next() * 0.32 }

        var store = UsageStoreFile()

        // Generate daily history going back ~monthsBack months
        let startMonth = cal.date(byAdding: .month, value: -monthsBack, to: CycleCalendar.startOfMonth(for: today, calendar: cal)) ?? today
        var cursor = startMonth
        while cursor < today {
            let key = dayFormatter.string(from: cursor)
            let weekday = cal.component(.weekday, from: cursor)
            let weekend = (weekday == 1 || weekday == 7) ? 1.16 : 1.0
            let spike = rng.next() > 0.93 ? 1.75 : 1.0
            let dayTotal = 1460 * mb * weekend * spike * (0.65 + rng.next() * 0.65)

            let meteredFraction = rng.next() > 0.65 ? (0.25 + rng.next() * 0.65) : 0.0
            var rawShares = (0..<count).map { _ in 0.70 + rng.next() * 0.60 }
            let sum = (0..<count).reduce(0.0) { $0 + weights[$1] * rawShares[$1] }
            var dayApps: [String: UsageStoreFile.DailyAppRecord] = [:]
            if sum > 0 {
                for (i, spec) in specs.enumerated() {
                    rawShares[i] = dayTotal * weights[i] * rawShares[i] / sum
                    let total = rawShares[i]
                    let meteredTotal = total * meteredFraction
                    dayApps[spec.id] = UsageStoreFile.DailyAppRecord(
                        name: spec.name,
                        total: total,
                        up: total * upRatios[i],
                        meteredTotal: meteredTotal,
                        meteredUp: meteredTotal * upRatios[i]
                    )
                }
            }
            store.days[key] = dayApps
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        // Generate today's hourly data up to nowHour
        let todayKey = dayFormatter.string(from: today)
        var todayHourly: [String: UsageStoreFile.HourlyAppRecord] = [:]
        var todayDaily: [String: UsageStoreFile.DailyAppRecord] = [:]

        for (i, spec) in specs.enumerated() {
            var hourly = [Double](repeating: 0, count: 24)
            var hourlyUp = [Double](repeating: 0, count: 24)
            var meteredHourly = [Double](repeating: 0, count: 24)
            var meteredHourlyUp = [Double](repeating: 0, count: 24)
            for h in 0...nowHour {
                let activity = (h >= 9 && h <= 22) ? 1.0 : 0.25
                let amount = 95 * mb * weights[i] * activity * (0.4 + rng.next() * 1.4)
                hourly[h] = amount
                hourlyUp[h] = amount * upRatios[i]
                if h >= 11 && h <= 14 {
                    meteredHourly[h] = amount * 0.75
                    meteredHourlyUp[h] = amount * 0.75 * upRatios[i]
                }
            }
            todayHourly[spec.id] = UsageStoreFile.HourlyAppRecord(
                name: spec.name,
                hourly: hourly,
                hourlyUp: hourlyUp,
                meteredHourly: meteredHourly,
                meteredHourlyUp: meteredHourlyUp
            )
            todayDaily[spec.id] = UsageStoreFile.DailyAppRecord(
                name: spec.name,
                total: hourly.reduce(0, +),
                up: hourlyUp.reduce(0, +),
                meteredTotal: meteredHourly.reduce(0, +),
                meteredUp: meteredHourlyUp.reduce(0, +)
            )
        }

        store.today = UsageStoreFile.TodayRecord(date: todayKey, apps: todayHourly)
        store.days[todayKey] = todayDaily
        return store
    }

    static func runningApps(limit: Int = 20) -> [RunningApp] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundle = Bundle.main.bundleIdentifier

        let candidates = NSWorkspace.shared.runningApplications
            .filter { app in
                app.activationPolicy == .regular
                    && !app.isTerminated
                    && app.processIdentifier != ownPID
                    && app.bundleIdentifier != ownBundle
                    && app.localizedName?.isEmpty == false
            }
            .sorted { ($0.launchDate ?? .distantPast) > ($1.launchDate ?? .distantPast) }

        var seen = Set<String>()
        var result: [RunningApp] = []
        for app in candidates {
            let name = app.localizedName ?? ""
            let id = app.bundleIdentifier ?? name
            if seen.contains(id) { continue }
            seen.insert(id)
            result.append(RunningApp(id: id, name: name, icon: app.icon))
            if result.count >= limit { break }
        }
        return result
    }
}

enum Background {
    static let id = "background"
    static let name = "Background processes"
}

struct RunningApp {
    let id: String
    let name: String
    let icon: NSImage?
}

struct Mulberry32 {
    private var state: UInt32

    init(seed: UInt32) { state = seed }

    mutating func next() -> Double {
        state = state &+ 0x6D2B_79F5
        var t = state
        t = (t ^ (t >> 15)) &* (t | 1)
        t = (t &+ ((t ^ (t >> 7)) &* (t | 61))) ^ t
        return Double(t ^ (t >> 14)) / 4_294_967_296.0
    }
}
