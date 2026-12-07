import AppKit
import Darwin
import SwiftUI

enum RangeMode: String, CaseIterable, Identifiable {
    case today, month

    var id: String { rawValue }
    var title: String { self == .today ? "Today" : "30 days" }
}

struct UsageApp: Identifiable {
    let id: String
    var name: String
    let color: Color
    var icon: NSImage?
    var hourly: [Double]      // total bytes per hour, today
    var hourlyUp: [Double]    // upload bytes per hour, today
    var daily: [Double]       // total bytes per day, 30 days ending today
    var dailyUp: [Double]     // upload bytes per day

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

    var nowHour: Int {
        Calendar.current.component(.hour, from: Date())
    }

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
                    u += a.hourlyUp[h]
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
                    u += a.dailyUp[i]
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

// MARK: - seeded history (days before today only)

enum FakeData {
    static let palette: [UInt32] = [
        0x7FA6FF, 0xF0C069, 0x6FD8BF, 0x86D98A, 0xC79BFF, 0xF08FA8, 0x7FD1E8, 0xD9A66B
    ]

    private static let appLimit = 20

    static func color(for index: Int) -> Color {
        Color(hex: palette[index % palette.count])
    }

    /// Fake history for the 29 days before today, split across whatever is running.
    /// Today is left at zero and filled by `UsageRecorder` from real samples.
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

        let specs = runningApps(limit: appLimit) + [RunningApp(id: Background.id, name: Background.name, icon: nil)]
        let count = specs.count

        let rawWeights = (0..<count).map { _ in 0.45 + rng.next() * 1.55 }
        let weightSum = rawWeights.reduce(0, +)
        let weights = rawWeights.map { $0 / weightSum }

        var rawDaily = [[Double]]()
        for _ in 0..<count {
            rawDaily.append((0..<29).map { _ in 0.75 + rng.next() * 0.5 })
        }
        for d in 0..<29 {
            let sum = (0..<count).reduce(0.0) { $0 + weights[$1] * rawDaily[$1][d] }
            guard sum > 0 else { continue }
            for i in 0..<count {
                rawDaily[i][d] = dayTotals[d] * weights[i] * rawDaily[i][d] / sum
            }
        }
        for i in 0..<count {
            rawDaily[i].append(0)
        }

        var apps: [UsageApp] = []
        for (i, spec) in specs.enumerated() {
            let upRatio = 0.08 + rng.next() * 0.32
            let total = rawDaily[i]
            let up = total.map { $0 * upRatio }
            apps.append(
                UsageApp(
                    id: spec.id,
                    name: spec.name,
                    color: spec.id == Background.id ? Color(hex: 0x939AA7) : color(for: i),
                    icon: spec.icon,
                    hourly: [Double](repeating: 0, count: 24),
                    hourlyUp: [Double](repeating: 0, count: 24),
                    daily: total,
                    dailyUp: up
                )
            )
        }

        return UsageModel(apps: apps, days: days)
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

// MARK: - real recording

/// Owns the model, samples real per-process traffic with `nettop`, and persists
/// today's buckets so a restart does not lose the day.
final class UsageRecorder: ObservableObject {
    @Published private(set) var model: UsageModel

    private let sampler = NetSampler()
    private var lastSave = Date.distantPast

    init(live: Bool = true) {
        model = FakeData.make()

        sampler.onDeltas = { [weak self] deltas in
            self?.apply(deltas)
        }

        if live {
            loadToday()
            sampler.start()
        }
    }

    deinit {
        sampler.stop()
        saveToday()
    }

    func saveNow() {
        saveToday()
    }

    /// Pick up apps that launched since the last open; never drops existing rows
    /// (they may hold today's recorded bytes).
    func refreshApps() {
        let specs = FakeData.runningApps() + [RunningApp(id: Background.id, name: Background.name, icon: nil)]
        var apps = model.apps
        var index = Dictionary(uniqueKeysWithValues: apps.enumerated().map { ($1.id, $0) })

        for spec in specs {
            if let i = index[spec.id] {
                apps[i].name = spec.name
                apps[i].icon = spec.icon
            } else {
                apps.append(
                    UsageApp(
                        id: spec.id,
                        name: spec.name,
                        color: spec.id == Background.id ? Color(hex: 0x939AA7) : FakeData.color(for: apps.count),
                        icon: spec.icon,
                        hourly: [Double](repeating: 0, count: 24),
                        hourlyUp: [Double](repeating: 0, count: 24),
                        daily: [Double](repeating: 0, count: 30),
                        dailyUp: [Double](repeating: 0, count: 30)
                    )
                )
                index[spec.id] = apps.count - 1
            }
        }

        model = UsageModel(apps: apps, days: model.days)
    }

    private func apply(_ deltas: [NetSampler.Delta]) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let hour = model.nowHour
        var apps = model.apps
        var index = Dictionary(uniqueKeysWithValues: apps.enumerated().map { ($1.id, $0) })
        var touched = false

        for delta in deltas where delta.pid != ownPID {
            let owner = owner(for: delta)
            let id = owner.id
            let name = owner.name
            let icon = owner.icon

            if index[id] == nil {
                apps.append(
                    UsageApp(
                        id: id,
                        name: name,
                        color: id == Background.id ? Color(hex: 0x939AA7) : FakeData.color(for: apps.count),
                        icon: icon,
                        hourly: [Double](repeating: 0, count: 24),
                        hourlyUp: [Double](repeating: 0, count: 24),
                        daily: [Double](repeating: 0, count: 30),
                        dailyUp: [Double](repeating: 0, count: 30)
                    )
                )
                index[id] = apps.count - 1
            }

            guard let i = index[id] else { continue }
            apps[i].hourly[hour] += delta.down + delta.up
            apps[i].hourlyUp[hour] += delta.up
            apps[i].daily[29] += delta.down + delta.up
            apps[i].dailyUp[29] += delta.up
            touched = true
        }

        guard touched else { return }
        model = UsageModel(apps: apps, days: model.days)

        if Date().timeIntervalSince(lastSave) > 15 {
            saveToday()
            lastSave = Date()
        }
    }


    /// Walk the ancestry until a regular (Dock) app is found: a shell command, a helper
    /// or an XPC service is charged to the app that launched it. Processes owned by
    /// launchd (daemons, the proxy) keep their own row.
    private func owner(for delta: NetSampler.Delta) -> (id: String, name: String, icon: NSImage?) {
        if let app = owningApp(for: delta.pid),
           let bundle = app.bundleIdentifier, !bundle.isEmpty {
            return (bundle, app.localizedName ?? bundle, app.icon)
        }

        let name = delta.name.isEmpty ? "Other" : delta.name
        return ("proc:" + name, name, nil)
    }

    private func owningApp(for pid: pid_t) -> NSRunningApplication? {
        var current = pid
        var depth = 0

        while current > 1 && depth < 16 {
            if let app = NSRunningApplication(processIdentifier: current),
               app.activationPolicy == .regular {
                return app
            }
            guard let parent = parentPID(current), parent != current, parent > 1 else { return nil }
            current = parent
            depth += 1
        }

        return nil
    }

    private func parentPID(_ pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    // MARK: persistence

    private struct AppRecord: Codable {
        var name: String
        var hourly: [Double]
        var hourlyUp: [Double]
    }

    private struct DayRecord: Codable {
        var date: String
        var apps: [String: AppRecord]
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static var storageURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("metered", isDirectory: true).appendingPathComponent("today.json")
    }

    private func saveToday() {
        var records: [String: AppRecord] = [:]
        for app in model.apps where app.hourly.reduce(0, +) > 0 {
            records[app.id] = AppRecord(name: app.name, hourly: app.hourly, hourlyUp: app.hourlyUp)
        }
        guard !records.isEmpty else { return }

        let record = DayRecord(date: Self.dayFormatter.string(from: Date()), apps: records)
        guard let data = try? JSONEncoder().encode(record) else { return }
        let url = Self.storageURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private func loadToday() {
        let url = Self.storageURL
        guard let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(DayRecord.self, from: data),
              record.date == Self.dayFormatter.string(from: Date())
        else { return }

        var apps = model.apps
        var index = Dictionary(uniqueKeysWithValues: apps.enumerated().map { ($1.id, $0) })

        for (id, rec) in record.apps where rec.hourly.count == 24 && rec.hourlyUp.count == 24 {
            if let i = index[id] {
                apps[i].hourly = rec.hourly
                apps[i].hourlyUp = rec.hourlyUp
                apps[i].daily[29] = rec.hourly.reduce(0, +)
                apps[i].dailyUp[29] = rec.hourlyUp.reduce(0, +)
            } else {
                var daily = [Double](repeating: 0, count: 30)
                var dailyUp = [Double](repeating: 0, count: 30)
                daily[29] = rec.hourly.reduce(0, +)
                dailyUp[29] = rec.hourlyUp.reduce(0, +)
                apps.append(
                    UsageApp(
                        id: id,
                        name: rec.name,
                        color: FakeData.color(for: apps.count),
                        icon: nil,
                        hourly: rec.hourly,
                        hourlyUp: rec.hourlyUp,
                        daily: daily,
                        dailyUp: dailyUp
                    )
                )
                index[id] = apps.count - 1
            }
        }

        model = UsageModel(apps: apps, days: model.days)
    }
}
