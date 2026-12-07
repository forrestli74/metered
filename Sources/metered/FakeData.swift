import SwiftUI

enum RangeMode: String, CaseIterable, Identifiable {
    case today, month

    var id: String { rawValue }
    var title: String { self == .today ? "Today" : "30 days" }
}

struct UsageApp: Identifiable {
    let id: String
    let name: String
    let color: Color
    var hourly: [Double]
    var daily: [Double]
    let upRatio: Double
    let share: Double

    var initial: String { String(name.prefix(1)) }
}

struct Series {
    let values: [Double]
    let ups: [Double]
    let labels: [String]
    let axis: [String?]
    let isNow: [Bool]

    var total: Double { values.reduce(0, +) }
    var upTotal: Double { ups.reduce(0, +) }
    var downTotal: Double { total - upTotal }
}

struct UsageModel {
    let apps: [UsageApp]
    let days: [Date]
    let nowHour = 18

    func app(_ id: String?) -> UsageApp? {
        guard let id else { return nil }
        return apps.first { $0.id == id }
    }

    func total(_ app: UsageApp, range: RangeMode) -> Double {
        (range == .today ? app.hourly : app.daily).reduce(0, +)
    }

    func series(range: RangeMode, focus: String?) -> Series {
        let selected = focus == nil ? apps : apps.filter { $0.id == focus }
        var values: [Double] = []
        var ups: [Double] = []
        var labels: [String] = []
        var axis: [String?] = []
        var now: [Bool] = []

        if range == .today {
            for h in 0..<24 {
                var v = 0.0, u = 0.0
                for a in selected {
                    v += a.hourly[h]
                    u += a.hourly[h] * a.upRatio
                }
                values.append(v)
                ups.append(u)
                labels.append(String(format: "%02d:00 – %02d:00", h, (h + 1) % 24))
                axis.append(h % 6 == 0 ? String(format: "%02d", h) : nil)
                now.append(h == nowHour)
            }
        } else {
            for i in 0..<30 {
                var v = 0.0, u = 0.0
                for a in selected {
                    v += a.daily[i]
                    u += a.daily[i] * a.upRatio
                }
                let day = Self.dayLabel(days[i]) + (i == 29 ? " · today" : "")
                values.append(v)
                ups.append(u)
                labels.append(day)
                axis.append(i % 7 == 0 ? Self.dayLabel(days[i]) : nil)
                now.append(i == 29)
            }
        }

        return Series(values: values, ups: ups, labels: labels, axis: axis, isNow: now)
    }

    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func dayLabel(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: d)
        return "\(months[(c.month ?? 1) - 1]) \(c.day ?? 1)"
    }
}

// MARK: - deterministic fake traffic

enum FakeData {
    private struct Seed {
        let id: String
        let name: String
        let hex: UInt32
        let share: Double
        let up: Double
    }

    private static let seeds: [Seed] = [
        Seed(id: "chrome", name: "Chrome", hex: 0x7FA6FF, share: 0.310, up: 0.07),
        Seed(id: "photos", name: "Photos", hex: 0xF0C069, share: 0.210, up: 0.11),
        Seed(id: "dropbox", name: "Dropbox", hex: 0x6FD8BF, share: 0.145, up: 0.38),
        Seed(id: "wechat", name: "WeChat", hex: 0x86D98A, share: 0.125, up: 0.30),
        Seed(id: "onedrive", name: "OneDrive", hex: 0xC79BFF, share: 0.115, up: 0.42),
        Seed(id: "system", name: "System Services", hex: 0x939AA7, share: 0.095, up: 0.45)
    ]

    private static let hourShape: [Double] = [
        0.25, 0.15, 0.10, 0.08, 0.08, 0.10, 0.20, 0.40, 0.70, 1.00, 1.15, 1.20,
        1.00, 0.85, 0.90, 1.00, 1.10, 1.25, 1.50, 1.70, 1.60, 1.35, 1.00, 0.60
    ]

    /// Same generator as the HTML demo, so the fake numbers match it exactly.
    static func make() -> UsageModel {
        let mb = 1024.0 * 1024.0
        var rng = Mulberry32(seed: 0x6D6574_65)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        var days: [Date] = []
        for offset in stride(from: 29, through: 0, by: -1) {
            days.append(cal.date(byAdding: .day, value: -offset, to: today) ?? today)
        }

        var dayTotals: [Double] = []
        for i in 0..<29 {
            let weekday = cal.component(.weekday, from: days[i]) // 1 = Sunday, 7 = Saturday
            let weekend = (weekday == 1 || weekday == 7) ? 1.16 : 1.0
            dayTotals.append(1460 * mb * weekend * (0.74 + rng.next() * 0.50))
        }
        dayTotals[8] *= 1.80
        dayTotals[22] *= 1.38

        var rawDaily: [String: [Double]] = [:]
        var apps: [UsageApp] = []

        for seed in seeds {
            var hourly = [Double](repeating: 0, count: 24)
            for h in 0...18 {
                hourly[h] = 120 * mb * seed.share * hourShape[h] * (0.72 + rng.next() * 0.56)
            }

            var daily: [Double] = []
            for i in 0..<29 {
                daily.append(dayTotals[i] * seed.share * (0.82 + rng.next() * 0.36))
            }
            daily.append(hourly.reduce(0, +))

            rawDaily[seed.id] = daily
            apps.append(
                UsageApp(
                    id: seed.id,
                    name: seed.name,
                    color: Color(hex: seed.hex),
                    hourly: hourly,
                    daily: daily,
                    upRatio: seed.up,
                    share: seed.share
                )
            )
        }

        // make each day's app values add up to the day's total
        for i in 0..<29 {
            let sum = apps.reduce(0.0) { $0 + (rawDaily[$1.id]?[i] ?? 0) }
            guard sum > 0 else { continue }
            for a in apps {
                rawDaily[a.id]?[i] *= dayTotals[i] / sum
            }
        }

        apps = apps.map { app in
            UsageApp(
                id: app.id,
                name: app.name,
                color: app.color,
                hourly: app.hourly,
                daily: rawDaily[app.id] ?? app.daily,
                upRatio: app.upRatio,
                share: app.share
            )
        }

        return UsageModel(apps: apps, days: days)
    }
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


// MARK: - live recording

/// Holds the seeded history and keeps appending traffic to the current hour,
/// the way the real sampler will once it is wired up.
final class UsageRecorder: ObservableObject {
    @Published private(set) var model: UsageModel

    private var timer: Timer?

    init(live: Bool = true) {
        model = FakeData.make()
        if live { start() }
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.record()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func record() {
        let bytes = Double.random(in: 0.35...2.6) * 1024 * 1024
        var apps = model.apps

        for i in apps.indices {
            let delta = bytes * apps[i].share * Double.random(in: 0.6...1.4)
            apps[i].hourly[model.nowHour] += delta
            apps[i].daily[29] += delta
        }

        model = UsageModel(apps: apps, days: model.days)
    }
}
