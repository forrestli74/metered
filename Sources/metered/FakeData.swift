import AppKit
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
    let icon: NSImage?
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

// MARK: - synthetic traffic over real running apps

enum FakeData {
    private struct RunningSpec {
        let id: String
        let name: String
        let icon: NSImage?
    }

    private static let hourShape: [Double] = [
        0.25, 0.15, 0.10, 0.08, 0.08, 0.10, 0.20, 0.40, 0.70, 1.00, 1.15, 1.20,
        1.00, 0.85, 0.90, 1.00, 1.10, 1.25, 1.50, 1.70, 1.60, 1.35, 1.00, 0.60
    ]

    private static let palette: [UInt32] = [
        0x7FA6FF, 0xF0C069, 0x6FD8BF, 0x86D98A, 0xC79BFF, 0xF08FA8, 0x7FD1E8, 0xD9A66B
    ]

    private static let appLimit = 7

    /// Real running apps, fake traffic: the seeded history is generated once and split
    /// across whatever the user actually has running.
    static func make() -> UsageModel {
        let mb = 1024.0 * 1024.0
        var rng = Mulberry32(seed: 0x6D65_7465)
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

        var hourly = [Double](repeating: 0, count: 24)
        for h in 0...18 {
            hourly[h] = 120 * mb * hourShape[h] * (0.72 + rng.next() * 0.56)
        }
        let dailyTotals = dayTotals + [hourly.reduce(0, +)]

        let specs = runningSpecs(limit: appLimit) + [RunningSpec(id: "metered.system", name: "System Services", icon: nil)]
        let count = specs.count

        var rawWeights: [Double] = []
        for _ in 0..<count {
            rawWeights.append(0.45 + rng.next() * 1.55)
        }
        let weightSum = rawWeights.reduce(0, +)
        let weights = rawWeights.map { $0 / weightSum }

        var rawHourly = [[Double]]()
        var rawDaily = [[Double]]()
        for _ in 0..<count {
            rawHourly.append((0..<24).map { _ in (0.75 + rng.next() * 0.5) })
            rawDaily.append((0..<30).map { _ in (0.75 + rng.next() * 0.5) })
        }

        // normalise each bucket so the apps add up to the seeded totals
        for h in 0..<24 {
            let sum = (0..<count).reduce(0.0) { $0 + weights[$1] * rawHourly[$1][h] }
            guard sum > 0 else { continue }
            for i in 0..<count {
                rawHourly[i][h] = hourly[h] * weights[i] * rawHourly[i][h] / sum
            }
        }
        for d in 0..<30 {
            let sum = (0..<count).reduce(0.0) { $0 + weights[$1] * rawDaily[$1][d] }
            guard sum > 0 else { continue }
            for i in 0..<count {
                rawDaily[i][d] = dailyTotals[d] * weights[i] * rawDaily[i][d] / sum
            }
        }

        var apps: [UsageApp] = []
        for (i, spec) in specs.enumerated() {
            apps.append(
                UsageApp(
                    id: spec.id,
                    name: spec.name,
                    color: spec.id == "metered.system" ? Color(hex: 0x939AA7) : Color(hex: palette[i % palette.count]),
                    icon: spec.icon,
                    hourly: rawHourly[i],
                    daily: rawDaily[i],
                    upRatio: 0.06 + rng.next() * 0.36,
                    share: weights[i]
                )
            )
        }

        return UsageModel(apps: apps, days: days)
    }

    private static func runningSpecs(limit: Int) -> [RunningSpec] {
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
        var result: [RunningSpec] = []
        for app in candidates {
            let name = app.localizedName ?? ""
            let id = app.bundleIdentifier ?? name
            if seen.contains(id) { continue }
            seen.insert(id)
            result.append(RunningSpec(id: id, name: name, icon: app.icon))
            if result.count >= limit { break }
        }

        if result.isEmpty {
            result.append(RunningSpec(id: "metered.system", name: "System Services", icon: nil))
        }
        return result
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
