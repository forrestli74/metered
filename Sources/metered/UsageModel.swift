import AppKit
import Darwin
import SwiftUI

enum RangeMode: String, CaseIterable, Identifiable {
    case today, cycle, history

    var id: String { rawValue }

    func title(cycleStartDay: Int) -> String {
        switch self {
        case .today:
            return "Today"
        case .cycle:
            return cycleStartDay == 1 ? "This month" : "Since \(CycleCalendar.ordinal(cycleStartDay))"
        case .history:
            return "History"
        }
    }
}

struct UsageApp: Identifiable {
    let id: String
    var name: String
    let color: Color
    var icon: NSImage?
    var hourly: [Double]      // 24 buckets, today
    var hourlyUp: [Double]    // 24 buckets, today
    var daily: [Double]       // cycleDays.count buckets, current billing cycle
    var dailyUp: [Double]
    var monthly: [Double]     // months.count buckets, all-time monthly breakdown
    var monthlyUp: [Double]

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

enum ProxyFilter {
    private static let substringMatches: [String] = [
        "verge-mihomo",
        "mihomo",
        "clash",
        "sing-box",
        "xray",
        "v2ray",
        "hiddify",
        "nekoray",
        "nekobox",
        "shadowsocks",
        "trojan",
        "tailscale",
        "wireguard",
        "openvpn",
        "mullvad",
        "warp-svc",
        "cloudflare warp",
        "proxifier",
        "quantumult",
        "shadowrocket",
        "nordvpn",
        "expressvpn",
        "protonvpn"
    ]

    private static let exactNameMatches: Set<String> = [
        "surge",
        "stash",
        "loon"
    ]

    static func isBuiltInProxy(id: String, name: String) -> Bool {
        let lowerId = id.lowercased()
        let lowerName = name.lowercased()

        if exactNameMatches.contains(lowerName) {
            return true
        }
        for exact in exactNameMatches {
            if lowerId == "proc:\(exact)" || lowerId.hasSuffix(".\(exact)") {
                return true
            }
        }
        for pattern in substringMatches {
            if lowerId.contains(pattern) || lowerName.contains(pattern) {
                return true
            }
        }
        return false
    }
}

enum CycleCalendar {
    static let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func clampDay(_ day: Int) -> Int {
        min(max(day, 1), 31)
    }

    static func ordinal(_ day: Int) -> String {
        let d = clampDay(day)
        let suffix: String
        switch d % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch d % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(d)\(suffix)"
    }

    static func daysInMonth(year: Int, month: Int, calendar: Calendar = .current) -> Int {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let date = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: date) else {
            return 30
        }
        return range.count
    }

    /// Returns all calendar days in the current billing cycle (from cycle start through the day before the next reset)
    /// and the index of `today` within that array.
    static func cycleWindow(for referenceDate: Date = Date(), startDay: Int, calendar: Calendar = .current) -> (days: [Date], todayIndex: Int) {
        let clampedStart = clampDay(startDay)
        let today = calendar.startOfDay(for: referenceDate)
        let comps = calendar.dateComponents([.year, .month, .day], from: today)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let day = comps.day ?? 1

        let thisMonthAnchorDay = min(clampedStart, daysInMonth(year: year, month: month, calendar: calendar))
        let cycleStart: Date
        let nextCycleStart: Date

        if day >= thisMonthAnchorDay {
            cycleStart = makeDate(year: year, month: month, day: thisMonthAnchorDay, calendar: calendar) ?? today
            let nextMonthDate = calendar.date(byAdding: .month, value: 1, to: makeDate(year: year, month: month, day: 1, calendar: calendar) ?? today) ?? today
            let nextComps = calendar.dateComponents([.year, .month], from: nextMonthDate)
            let ny = nextComps.year ?? year
            let nm = nextComps.month ?? month
            let nextAnchorDay = min(clampedStart, daysInMonth(year: ny, month: nm, calendar: calendar))
            nextCycleStart = makeDate(year: ny, month: nm, day: nextAnchorDay, calendar: calendar) ?? today
        } else {
            let prevMonthDate = calendar.date(byAdding: .month, value: -1, to: makeDate(year: year, month: month, day: 1, calendar: calendar) ?? today) ?? today
            let prevComps = calendar.dateComponents([.year, .month], from: prevMonthDate)
            let py = prevComps.year ?? year
            let pm = prevComps.month ?? month
            let prevAnchorDay = min(clampedStart, daysInMonth(year: py, month: pm, calendar: calendar))
            cycleStart = makeDate(year: py, month: pm, day: prevAnchorDay, calendar: calendar) ?? today
            nextCycleStart = makeDate(year: year, month: month, day: thisMonthAnchorDay, calendar: calendar) ?? today
        }

        var days: [Date] = []
        var cursor = cycleStart
        var todayIndex = 0
        while cursor < nextCycleStart {
            if calendar.isDate(cursor, inSameDayAs: today) {
                todayIndex = days.count
            }
            days.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        if days.isEmpty {
            days = [today]
            todayIndex = 0
        }
        return (days, todayIndex)
    }

    static func startOfMonth(for date: Date, calendar: Calendar = .current) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }

    static func makeDate(year: Int, month: Int, day: Int, calendar: Calendar = .current) -> Date? {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        return calendar.date(from: comps)
    }

    static func dayLabel(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.month, .day], from: d)
        return "\(monthNames[(c.month ?? 1) - 1]) \(c.day ?? 1)"
    }

    static func fullDayLabel(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return "\(monthNames[(c.month ?? 1) - 1]) \(c.day ?? 1), \(c.year ?? 2026)"
    }

    static func monthLabel(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        return "\(monthNames[(c.month ?? 1) - 1]) \(c.year ?? 2026)"
    }

    static func shortMonthAxis(_ d: Date, includeYear: Bool, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        let name = monthNames[(c.month ?? 1) - 1]
        if includeYear, let y = c.year {
            return "\(name) '\(String(format: "%02d", y % 100))"
        }
        return name
    }

    static func monthKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 2026, c.month ?? 1)
    }
}

struct UsageModel {
    let apps: [UsageApp]
    let cycleDays: [Date]
    let cycleStartDay: Int
    let todayCycleIndex: Int
    let months: [Date]

    var nowHour: Int {
        Calendar.current.component(.hour, from: Date())
    }

    func app(_ id: String?) -> UsageApp? {
        guard let id else { return nil }
        return apps.first { $0.id == id }
    }

    func total(_ app: UsageApp, range: RangeMode) -> Double {
        switch range {
        case .today:
            return app.hourly.reduce(0, +)
        case .cycle:
            return app.daily.reduce(0, +)
        case .history:
            return app.monthly.reduce(0, +)
        }
    }

    func cycleRangeCaption() -> String {
        guard let first = cycleDays.first else { return "this cycle" }
        return "since \(CycleCalendar.dayLabel(first))"
    }

    func historyRangeCaption() -> String {
        guard let first = months.first, let last = months.last else { return "all time" }
        if Calendar.current.isDate(first, equalTo: last, toGranularity: .month) {
            return CycleCalendar.monthLabel(last)
        }
        return "\(CycleCalendar.monthLabel(first)) – \(CycleCalendar.monthLabel(last))"
    }

    func series(range: RangeMode, focus: String?) -> Series {
        let selected = focus == nil ? apps : apps.filter { $0.id == focus }
        var values: [Double] = []
        var ups: [Double] = []
        var labels: [String] = []
        var axis: [String?] = []
        var now: [Bool] = []

        switch range {
        case .today:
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

        case .cycle:
            let count = cycleDays.count
            let step = max(1, Int(ceil(Double(count) / 5.0)))
            for i in 0..<count {
                var v = 0.0, u = 0.0
                for a in selected where i < a.daily.count {
                    v += a.daily[i]
                    u += a.dailyUp[i]
                }
                let isToday = i == todayCycleIndex
                let day = CycleCalendar.dayLabel(cycleDays[i]) + (isToday ? " · today" : "")
                values.append(v)
                ups.append(u)
                labels.append(day)
                let showAxis = i % step == 0
                axis.append(showAxis ? CycleCalendar.dayLabel(cycleDays[i]) : nil)
                now.append(isToday)
            }

        case .history:
            let count = months.count
            let step = max(1, Int(ceil(Double(count) / 6.0)))
            let spansYears: Bool = {
                guard let first = months.first, let last = months.last else { return false }
                return Calendar.current.component(.year, from: first) != Calendar.current.component(.year, from: last)
            }()
            for i in 0..<count {
                var v = 0.0, u = 0.0
                for a in selected where i < a.monthly.count {
                    v += a.monthly[i]
                    u += a.monthlyUp[i]
                }
                let isCurrent = i == count - 1
                let label = CycleCalendar.monthLabel(months[i]) + (isCurrent ? " · now" : "")
                values.append(v)
                ups.append(u)
                labels.append(label)
                let monthNum = Calendar.current.component(.month, from: months[i])
                let showAxis = i % step == 0 || (i == count - 1 && (count - 1) % step >= max(1, step / 2))
                let includeYear = spansYears && (i == 0 || monthNum == 1)
                axis.append(showAxis ? CycleCalendar.shortMonthAxis(months[i], includeYear: includeYear) : nil)
                now.append(isCurrent)
            }
        }

        return Series(values: values, ups: ups, labels: labels, axis: axis, isNow: now)
    }

    static func dayLabel(_ d: Date) -> String {
        CycleCalendar.dayLabel(d)
    }
}

// MARK: - persistent storage & real recording

struct UsageStoreFile: Codable {
    struct HourlyAppRecord: Codable {
        var name: String
        /// Direct (non-TUN / non-proxied) traffic
        var hourly: [Double]
        var hourlyUp: [Double]
        var meteredHourly: [Double]
        var meteredHourlyUp: [Double]
        /// Traffic through TUN / attributed from proxy
        var tunHourly: [Double]
        var tunHourlyUp: [Double]
        var meteredTunHourly: [Double]
        var meteredTunHourlyUp: [Double]

        init(
            name: String,
            hourly: [Double] = [Double](repeating: 0, count: 24),
            hourlyUp: [Double] = [Double](repeating: 0, count: 24),
            meteredHourly: [Double] = [Double](repeating: 0, count: 24),
            meteredHourlyUp: [Double] = [Double](repeating: 0, count: 24),
            tunHourly: [Double] = [Double](repeating: 0, count: 24),
            tunHourlyUp: [Double] = [Double](repeating: 0, count: 24),
            meteredTunHourly: [Double] = [Double](repeating: 0, count: 24),
            meteredTunHourlyUp: [Double] = [Double](repeating: 0, count: 24)
        ) {
            self.name = name
            self.hourly = hourly
            self.hourlyUp = hourlyUp
            self.meteredHourly = meteredHourly
            self.meteredHourlyUp = meteredHourlyUp
            self.tunHourly = tunHourly
            self.tunHourlyUp = tunHourlyUp
            self.meteredTunHourly = meteredTunHourly
            self.meteredTunHourlyUp = meteredTunHourlyUp
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            hourly = try c.decode([Double].self, forKey: .hourly)
            hourlyUp = try c.decode([Double].self, forKey: .hourlyUp)
            meteredHourly = try c.decodeIfPresent([Double].self, forKey: .meteredHourly) ?? [Double](repeating: 0, count: 24)
            meteredHourlyUp = try c.decodeIfPresent([Double].self, forKey: .meteredHourlyUp) ?? [Double](repeating: 0, count: 24)
            tunHourly = try c.decodeIfPresent([Double].self, forKey: .tunHourly) ?? [Double](repeating: 0, count: 24)
            tunHourlyUp = try c.decodeIfPresent([Double].self, forKey: .tunHourlyUp) ?? [Double](repeating: 0, count: 24)
            meteredTunHourly = try c.decodeIfPresent([Double].self, forKey: .meteredTunHourly) ?? [Double](repeating: 0, count: 24)
            meteredTunHourlyUp = try c.decodeIfPresent([Double].self, forKey: .meteredTunHourlyUp) ?? [Double](repeating: 0, count: 24)
        }
    }

    struct DailyAppRecord: Codable {
        var name: String
        /// Direct (non-TUN / non-proxied) traffic
        var total: Double
        var up: Double
        var meteredTotal: Double
        var meteredUp: Double
        /// Traffic through TUN / attributed from proxy
        var tunTotal: Double
        var tunUp: Double
        var meteredTunTotal: Double
        var meteredTunUp: Double

        init(
            name: String,
            total: Double = 0,
            up: Double = 0,
            meteredTotal: Double = 0,
            meteredUp: Double = 0,
            tunTotal: Double = 0,
            tunUp: Double = 0,
            meteredTunTotal: Double = 0,
            meteredTunUp: Double = 0
        ) {
            self.name = name
            self.total = total
            self.up = up
            self.meteredTotal = meteredTotal
            self.meteredUp = meteredUp
            self.tunTotal = tunTotal
            self.tunUp = tunUp
            self.meteredTunTotal = meteredTunTotal
            self.meteredTunUp = meteredTunUp
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            total = try c.decode(Double.self, forKey: .total)
            up = try c.decode(Double.self, forKey: .up)
            meteredTotal = try c.decodeIfPresent(Double.self, forKey: .meteredTotal) ?? 0
            meteredUp = try c.decodeIfPresent(Double.self, forKey: .meteredUp) ?? 0
            tunTotal = try c.decodeIfPresent(Double.self, forKey: .tunTotal) ?? 0
            tunUp = try c.decodeIfPresent(Double.self, forKey: .tunUp) ?? 0
            meteredTunTotal = try c.decodeIfPresent(Double.self, forKey: .meteredTunTotal) ?? 0
            meteredTunUp = try c.decodeIfPresent(Double.self, forKey: .meteredTunUp) ?? 0
        }
    }

    struct TodayRecord: Codable {
        var date: String
        var apps: [String: HourlyAppRecord]
    }

    var version: Int = 3
    var today: TodayRecord?
    /// Keyed by "yyyy-MM-dd", then app id -> DailyAppRecord
    var days: [String: [String: DailyAppRecord]] = [:]
}

/// Owns the model, samples real per-process traffic with `nettop`, tracks both
/// all traffic and metered-only traffic, and persists daily/hourly buckets + settings.
final class UsageRecorder: ObservableObject {
    @Published private(set) var model: UsageModel
    @Published private(set) var cycleStartDay: Int
    @Published private(set) var meteredOnly: Bool
    @Published private(set) var excludeProxies: Bool
    @Published private(set) var customExcluded: [String: String]

    private let live: Bool
    private let isMeteredProvider: () -> Bool
    private let sampler = NetSampler()
    private var lastSave = Date.distantPast
    private var store = UsageStoreFile()
    private var runningById: [String: RunningApp] = [:]
    private var colorMap: [String: Color] = [:]
    private var nextColorIndex = 0
    private var activeDayKey: String
    private var carryUtunDown: Double = 0
    private var carryUtunUp: Double = 0

    private static let cycleDayDefaultsKey = "metered.cycleStartDay"
    private static let meteredOnlyDefaultsKey = "metered.meteredOnly"
    private static let excludeProxiesDefaultsKey = "metered.excludeProxies"
    private static let customExcludedDefaultsKey = "metered.customExcluded"

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static var appSupportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("metered", isDirectory: true)
    }

    private static var storageURL: URL {
        appSupportDir.appendingPathComponent("usage.json")
    }

    private static var legacyTodayURL: URL {
        appSupportDir.appendingPathComponent("today.json")
    }

    init(
        live: Bool = true,
        isMetered: @escaping () -> Bool = { false },
        cycleStartDay overrideStartDay: Int? = nil,
        meteredOnly overrideMeteredOnly: Bool? = nil
    ) {
        self.live = live
        self.isMeteredProvider = isMetered

        let defaults = UserDefaults.standard
        let storedDay = defaults.integer(forKey: Self.cycleDayDefaultsKey)
        let resolvedDay = CycleCalendar.clampDay(overrideStartDay ?? (storedDay > 0 ? storedDay : 1))
        self.cycleStartDay = resolvedDay
        self.meteredOnly = overrideMeteredOnly ?? (live ? defaults.bool(forKey: Self.meteredOnlyDefaultsKey) : false)
        if live && defaults.object(forKey: Self.excludeProxiesDefaultsKey) != nil {
            self.excludeProxies = defaults.bool(forKey: Self.excludeProxiesDefaultsKey)
        } else {
            self.excludeProxies = true
        }
        self.customExcluded = live ? (defaults.dictionary(forKey: Self.customExcludedDefaultsKey) as? [String: String] ?? [:]) : [:]
        self.activeDayKey = Self.dayFormatter.string(from: Date())

        self.model = UsageModel(apps: [], cycleDays: [], cycleStartDay: resolvedDay, todayCycleIndex: 0, months: [])

        if live {
            loadStore()
            refreshRunningAppsCache()
            rebuildModel()

            sampler.onSample = { [weak self] sample in
                self?.apply(sample)
            }
            sampler.start()
        } else {
            self.store = FakeData.makeStore()
            refreshRunningAppsCache()
            rebuildModel()
        }
    }

    deinit {
        sampler.stop()
        if live {
            saveStore()
        }
    }

    func saveNow() {
        guard live else { return }
        saveStore()
    }

    func setCycleStartDay(_ day: Int) {
        let clamped = CycleCalendar.clampDay(day)
        guard clamped != cycleStartDay else { return }
        cycleStartDay = clamped
        if live {
            UserDefaults.standard.set(clamped, forKey: Self.cycleDayDefaultsKey)
        }
        rebuildModel()
    }

    func setMeteredOnly(_ enabled: Bool) {
        guard enabled != meteredOnly else { return }
        meteredOnly = enabled
        if live {
            UserDefaults.standard.set(enabled, forKey: Self.meteredOnlyDefaultsKey)
        }
        rebuildModel()
    }

    func setExcludeProxies(_ enabled: Bool) {
        guard enabled != excludeProxies else { return }
        excludeProxies = enabled
        if live {
            UserDefaults.standard.set(enabled, forKey: Self.excludeProxiesDefaultsKey)
        }
        rebuildModel()
    }

    func excludeApp(id: String, name: String) {
        customExcluded[id] = name
        if live {
            UserDefaults.standard.set(customExcluded, forKey: Self.customExcludedDefaultsKey)
        }
        rebuildModel()
    }

    func includeApp(id: String) {
        guard customExcluded.removeValue(forKey: id) != nil else { return }
        if live {
            UserDefaults.standard.set(customExcluded, forKey: Self.customExcludedDefaultsKey)
        }
        rebuildModel()
    }

    func isProxyProcess(id: String, name: String) -> Bool {
        customExcluded[id] != nil || ProxyFilter.isBuiltInProxy(id: id, name: name)
    }

    /// Summary of recorded data on or before `date` (through end of that calendar day).
    func dataSummary(through date: Date) -> (bytes: Double, dayCount: Int) {
        let cal = Calendar.current
        let cutoffKey = Self.dayFormatter.string(from: cal.startOfDay(for: date))
        var bytes = 0.0
        var dayCount = 0

        for (dayKey, appMap) in store.days where dayKey <= cutoffKey {
            let dayTotal = appMap.reduce(0.0) { acc, pair in
                let (id, rec) = pair
                let proxy = isProxyProcess(id: id, name: rec.name)
                return acc + displayedDailyTotal(rec, isProxy: proxy, meteredOnly: false).total
            }
            if dayTotal > 0 {
                bytes += dayTotal
                dayCount += 1
            }
        }
        return (bytes, dayCount)
    }

    /// Removes all recorded usage on or before `date` (inclusive, to infinite past).
    func cleanData(through date: Date) {
        let cal = Calendar.current
        let cutoffKey = Self.dayFormatter.string(from: cal.startOfDay(for: date))
        let todayKey = Self.dayFormatter.string(from: Date())

        store.days = store.days.filter { $0.key > cutoffKey }
        if todayKey <= cutoffKey {
            store.today = UsageStoreFile.TodayRecord(date: todayKey, apps: [:])
            if live {
                try? FileManager.default.removeItem(at: Self.legacyTodayURL)
            }
        }

        if live {
            saveStore()
        }
        rebuildModel()
    }

    /// Pick up apps that launched since the last open; also checks for day rollover.
    func refreshApps() {
        checkDayRollover()
        refreshRunningAppsCache()
        rebuildModel()
    }

    private func refreshRunningAppsCache() {
        let specs = FakeData.runningApps()
        var map: [String: RunningApp] = [:]
        for spec in specs {
            map[spec.id] = spec
        }
        runningById = map
    }

    private func color(for id: String) -> Color {
        if id == Background.id {
            return Color(hex: 0x939AA7)
        }
        if let existing = colorMap[id] {
            return existing
        }
        let assigned = FakeData.color(for: nextColorIndex)
        nextColorIndex += 1
        colorMap[id] = assigned
        return assigned
    }

    private func checkDayRollover() {
        let todayKey = Self.dayFormatter.string(from: Date())
        guard todayKey != activeDayKey else { return }
        activeDayKey = todayKey
        if store.today?.date != todayKey {
            store.today = UsageStoreFile.TodayRecord(date: todayKey, apps: [:])
        }
    }

    private func apply(_ sample: NetSampler.Sample) {
        checkDayRollover()

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let hour = Calendar.current.component(.hour, from: Date())
        let todayKey = activeDayKey
        let metered = isMeteredProvider()

        if store.today == nil || store.today?.date != todayKey {
            store.today = UsageStoreFile.TodayRecord(date: todayKey, apps: [:])
        }

        // Always record two buckets per app (`direct` and `tun`), regardless of the toggle:
        //   - Toggle ON  -> normal app shows `direct + tun`, proxy app shows `direct`
        //   - Toggle OFF -> normal app shows `direct`,       proxy app shows `direct + tun`
        // Totals stay conserved in both toggle states, and toggling retroactively updates display.
        struct BucketedEntry {
            let id: String
            let name: String
            let icon: NSImage?
            var directDown: Double
            var directUp: Double
            var tunDown: Double
            var tunUp: Double
        }

        var normalEntries: [BucketedEntry] = []
        var proxyEntries: [BucketedEntry] = []

        for delta in sample.deltas where delta.pid != ownPID {
            let owner = owner(for: delta)
            if let icon = owner.icon {
                runningById[owner.id] = RunningApp(id: owner.id, name: owner.name, icon: icon)
            }
            let entry = BucketedEntry(
                id: owner.id,
                name: owner.name,
                icon: owner.icon,
                directDown: delta.down,
                directUp: delta.up,
                tunDown: 0,
                tunUp: 0
            )
            if isProxyProcess(id: owner.id, name: owner.name) {
                proxyEntries.append(entry)
            } else {
                normalEntries.append(entry)
            }
        }

        // 1. TUN split: bytes carried over utun* are placed in `tun` on both normal apps
        //    (proportionally up to utun*) and proxy processes (up to utun* + 15% overhead).
        let overheadFactor = 1.15
        let normalSumDown = normalEntries.reduce(0.0) { $0 + $1.directDown }
        let normalSumUp = normalEntries.reduce(0.0) { $0 + $1.directUp }
        let tunShareDown = normalSumDown > 0 ? min(1.0, sample.utunDown / normalSumDown) : 0
        let tunShareUp = normalSumUp > 0 ? min(1.0, sample.utunUp / normalSumUp) : 0

        if tunShareDown > 0 || tunShareUp > 0 {
            for idx in normalEntries.indices {
                let td = normalEntries[idx].directDown * tunShareDown
                let tu = normalEntries[idx].directUp * tunShareUp
                normalEntries[idx].directDown -= td
                normalEntries[idx].tunDown += td
                normalEntries[idx].directUp -= tu
                normalEntries[idx].tunUp += tu
            }
        }

        var creditDown = sample.utunDown * overheadFactor + carryUtunDown
        var creditUp = sample.utunUp * overheadFactor + carryUtunUp

        for idx in proxyEntries.indices {
            let td = min(proxyEntries[idx].directDown, creditDown)
            proxyEntries[idx].directDown -= td
            proxyEntries[idx].tunDown += td
            creditDown -= td

            let tu = min(proxyEntries[idx].directUp, creditUp)
            proxyEntries[idx].directUp -= tu
            proxyEntries[idx].tunUp += tu
            creditUp -= tu
        }

        carryUtunDown = min(creditDown, sample.utunDown * overheadFactor)
        carryUtunUp = min(creditUp, sample.utunUp * overheadFactor)

        // 2. System-proxy attribution (mihomo `/connections` non-TUN traffic):
        //    Move attributed bytes from `proxy.direct` -> `proxy.tun`, and record the same
        //    bytes in `app.tun`. When toggle is ON, `app.tun` is shown and `proxy.tun` hidden;
        //    when toggle is OFF, `proxy.tun` is shown and `app.tun` hidden.
        var availProxyDown = proxyEntries.reduce(0.0) { $0 + $1.directDown }
        var availProxyUp = proxyEntries.reduce(0.0) { $0 + $1.directUp }

        for pDelta in sample.proxyDeltas {
            guard !isProxyProcess(id: pDelta.id, name: pDelta.name) else { continue }
            let moveDown = min(pDelta.down, availProxyDown)
            let moveUp = min(pDelta.up, availProxyUp)
            guard moveDown > 0 || moveUp > 0 else { continue }

            if let icon = pDelta.icon {
                runningById[pDelta.id] = RunningApp(id: pDelta.id, name: pDelta.name, icon: icon)
            }
            normalEntries.append(BucketedEntry(
                id: pDelta.id,
                name: pDelta.name,
                icon: pDelta.icon,
                directDown: 0,
                directUp: 0,
                tunDown: moveDown,
                tunUp: moveUp
            ))

            availProxyDown -= moveDown
            availProxyUp -= moveUp

            var remDown = moveDown
            var remUp = moveUp
            for idx in proxyEntries.indices {
                if remDown > 0 && proxyEntries[idx].directDown > 0 {
                    let d = min(proxyEntries[idx].directDown, remDown)
                    proxyEntries[idx].directDown -= d
                    proxyEntries[idx].tunDown += d
                    remDown -= d
                }
                if remUp > 0 && proxyEntries[idx].directUp > 0 {
                    let u = min(proxyEntries[idx].directUp, remUp)
                    proxyEntries[idx].directUp -= u
                    proxyEntries[idx].tunUp += u
                    remUp -= u
                }
            }
        }

        // 3. Persist both `direct` and `tun` buckets for every entry.
        var touched = false
        for entry in normalEntries + proxyEntries {
            let directTotal = entry.directDown + entry.directUp
            let tunTotal = entry.tunDown + entry.tunUp
            guard directTotal > 0 || tunTotal > 0 else { continue }

            var hourlyRec = store.today?.apps[entry.id] ?? UsageStoreFile.HourlyAppRecord(name: entry.name)
            hourlyRec.name = entry.name
            hourlyRec.hourly[hour] += directTotal
            hourlyRec.hourlyUp[hour] += entry.directUp
            hourlyRec.tunHourly[hour] += tunTotal
            hourlyRec.tunHourlyUp[hour] += entry.tunUp
            if metered {
                hourlyRec.meteredHourly[hour] += directTotal
                hourlyRec.meteredHourlyUp[hour] += entry.directUp
                hourlyRec.meteredTunHourly[hour] += tunTotal
                hourlyRec.meteredTunHourlyUp[hour] += entry.tunUp
            }
            store.today?.apps[entry.id] = hourlyRec

            var dayApps = store.days[todayKey] ?? [:]
            var dailyRec = dayApps[entry.id] ?? UsageStoreFile.DailyAppRecord(name: entry.name)
            dailyRec.name = entry.name
            dailyRec.total = hourlyRec.hourly.reduce(0, +)
            dailyRec.up = hourlyRec.hourlyUp.reduce(0, +)
            dailyRec.meteredTotal = hourlyRec.meteredHourly.reduce(0, +)
            dailyRec.meteredUp = hourlyRec.meteredHourlyUp.reduce(0, +)
            dailyRec.tunTotal = hourlyRec.tunHourly.reduce(0, +)
            dailyRec.tunUp = hourlyRec.tunHourlyUp.reduce(0, +)
            dailyRec.meteredTunTotal = hourlyRec.meteredTunHourly.reduce(0, +)
            dailyRec.meteredTunUp = hourlyRec.meteredTunHourlyUp.reduce(0, +)
            dayApps[entry.id] = dailyRec
            store.days[todayKey] = dayApps

            touched = true
        }

        guard touched else { return }
        rebuildModel()

        if Date().timeIntervalSince(lastSave) > 15 {
            saveStore()
            lastSave = Date()
        }
    }

    private func displayedHourly(_ rec: UsageStoreFile.HourlyAppRecord, isProxy: Bool, meteredOnly: Bool) -> (total: [Double], up: [Double]) {
        let directT = meteredOnly ? rec.meteredHourly : rec.hourly
        let directU = meteredOnly ? rec.meteredHourlyUp : rec.hourlyUp
        let tunT = meteredOnly ? rec.meteredTunHourly : rec.tunHourly
        let tunU = meteredOnly ? rec.meteredTunHourlyUp : rec.tunHourlyUp

        let includeTun = excludeProxies ? !isProxy : isProxy
        guard includeTun, directT.count == 24, tunT.count == 24, directU.count == 24, tunU.count == 24 else {
            return (directT, directU)
        }
        return (
            (0..<24).map { directT[$0] + tunT[$0] },
            (0..<24).map { directU[$0] + tunU[$0] }
        )
    }

    private func displayedDailyTotal(_ rec: UsageStoreFile.DailyAppRecord, isProxy: Bool, meteredOnly: Bool) -> (total: Double, up: Double) {
        let directT = meteredOnly ? rec.meteredTotal : rec.total
        let directU = meteredOnly ? rec.meteredUp : rec.up
        let tunT = meteredOnly ? rec.meteredTunTotal : rec.tunTotal
        let tunU = meteredOnly ? rec.meteredTunUp : rec.tunUp

        let includeTun = excludeProxies ? !isProxy : isProxy
        return includeTun ? (directT + tunT, directU + tunU) : (directT, directU)
    }

    private func rebuildModel() {
        let cal = Calendar.current
        let now = Date()
        let todayKey = Self.dayFormatter.string(from: now)
        let (cycleDays, todayCycleIndex) = CycleCalendar.cycleWindow(for: now, startDay: cycleStartDay, calendar: cal)

        var cycleIndexByKey: [String: Int] = [:]
        for (idx, d) in cycleDays.enumerated() {
            cycleIndexByKey[Self.dayFormatter.string(from: d)] = idx
        }

        let currentMonth = CycleCalendar.startOfMonth(for: now, calendar: cal)
        let defaultStartMonth = cal.date(byAdding: .month, value: -5, to: currentMonth) ?? currentMonth
        var earliestMonth = defaultStartMonth
        for dayKey in store.days.keys {
            if let d = Self.dayFormatter.date(from: dayKey) {
                let m = CycleCalendar.startOfMonth(for: d, calendar: cal)
                if m < earliestMonth {
                    earliestMonth = m
                }
            }
        }

        var months: [Date] = []
        var cursor = earliestMonth
        while cursor <= currentMonth {
            months.append(cursor)
            guard let next = cal.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        if months.isEmpty {
            months = [currentMonth]
        }

        var monthIndexByKey: [String: Int] = [:]
        for (idx, m) in months.enumerated() {
            monthIndexByKey[CycleCalendar.monthKey(m, calendar: cal)] = idx
        }

        var names: [String: String] = [:]
        var orderedIds: [String] = []
        var seen = Set<String>()

        func register(_ id: String, name: String) {
            if !seen.contains(id) {
                seen.insert(id)
                orderedIds.append(id)
            }
            names[id] = name
        }

        for (id, app) in runningById.sorted(by: { $0.value.name < $1.value.name }) {
            register(id, name: app.name)
        }
        for (_, dayMap) in store.days {
            for (id, rec) in dayMap {
                register(id, name: runningById[id]?.name ?? rec.name)
            }
        }
        if let todayRec = store.today, todayRec.date == todayKey {
            for (id, rec) in todayRec.apps {
                register(id, name: runningById[id]?.name ?? rec.name)
            }
        }

        var hourlyById: [String: [Double]] = [:]
        var hourlyUpById: [String: [Double]] = [:]
        var dailyById: [String: [Double]] = [:]
        var dailyUpById: [String: [Double]] = [:]
        var monthlyById: [String: [Double]] = [:]
        var monthlyUpById: [String: [Double]] = [:]

        for id in orderedIds {
            hourlyById[id] = [Double](repeating: 0, count: 24)
            hourlyUpById[id] = [Double](repeating: 0, count: 24)
            dailyById[id] = [Double](repeating: 0, count: cycleDays.count)
            dailyUpById[id] = [Double](repeating: 0, count: cycleDays.count)
            monthlyById[id] = [Double](repeating: 0, count: months.count)
            monthlyUpById[id] = [Double](repeating: 0, count: months.count)
        }

        if let todayRec = store.today, todayRec.date == todayKey {
            for (id, rec) in todayRec.apps where seen.contains(id) {
                let proxy = isProxyProcess(id: id, name: names[id] ?? rec.name)
                let (h, hu) = displayedHourly(rec, isProxy: proxy, meteredOnly: meteredOnly)
                if h.count == 24 && hu.count == 24 {
                    hourlyById[id] = h
                    hourlyUpById[id] = hu
                }
            }
        }

        for (dayKey, dayMap) in store.days {
            let cycleIdx = cycleIndexByKey[dayKey]
            let monthKey = String(dayKey.prefix(7))
            let monthIdx = monthIndexByKey[monthKey]

            for (id, rec) in dayMap where seen.contains(id) {
                let proxy = isProxyProcess(id: id, name: names[id] ?? rec.name)
                let (t, u) = displayedDailyTotal(rec, isProxy: proxy, meteredOnly: meteredOnly)
                if let ci = cycleIdx {
                    dailyById[id]?[ci] += t
                    dailyUpById[id]?[ci] += u
                }
                if let mi = monthIdx {
                    monthlyById[id]?[mi] += t
                    monthlyUpById[id]?[mi] += u
                }
            }
        }

        let apps: [UsageApp] = orderedIds.map { id in
            UsageApp(
                id: id,
                name: names[id] ?? id,
                color: color(for: id),
                icon: runningById[id]?.icon,
                hourly: hourlyById[id] ?? [Double](repeating: 0, count: 24),
                hourlyUp: hourlyUpById[id] ?? [Double](repeating: 0, count: 24),
                daily: dailyById[id] ?? [Double](repeating: 0, count: cycleDays.count),
                dailyUp: dailyUpById[id] ?? [Double](repeating: 0, count: cycleDays.count),
                monthly: monthlyById[id] ?? [Double](repeating: 0, count: months.count),
                monthlyUp: monthlyUpById[id] ?? [Double](repeating: 0, count: months.count)
            )
        }

        model = UsageModel(
            apps: apps,
            cycleDays: cycleDays,
            cycleStartDay: cycleStartDay,
            todayCycleIndex: todayCycleIndex,
            months: months
        )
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

    private struct LegacyAppRecord: Codable {
        var name: String
        var hourly: [Double]
        var hourlyUp: [Double]
    }

    private struct LegacyDayRecord: Codable {
        var date: String
        var apps: [String: LegacyAppRecord]
    }

    private func saveStore() {
        guard let data = try? JSONEncoder().encode(store) else { return }
        let url = Self.storageURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private func loadStore() {
        let todayKey = Self.dayFormatter.string(from: Date())

        if let data = try? Data(contentsOf: Self.storageURL),
           let loaded = try? JSONDecoder().decode(UsageStoreFile.self, from: data) {
            store = loaded
        } else if let legacyData = try? Data(contentsOf: Self.legacyTodayURL),
                  let legacy = try? JSONDecoder().decode(LegacyDayRecord.self, from: legacyData) {
            var hourlyMap: [String: UsageStoreFile.HourlyAppRecord] = [:]
            var dailyMap: [String: UsageStoreFile.DailyAppRecord] = [:]
            for (id, rec) in legacy.apps where rec.hourly.count == 24 && rec.hourlyUp.count == 24 {
                hourlyMap[id] = UsageStoreFile.HourlyAppRecord(name: rec.name, hourly: rec.hourly, hourlyUp: rec.hourlyUp)
                dailyMap[id] = UsageStoreFile.DailyAppRecord(
                    name: rec.name,
                    total: rec.hourly.reduce(0, +),
                    up: rec.hourlyUp.reduce(0, +)
                )
            }
            store.days[legacy.date] = dailyMap
            if legacy.date == todayKey {
                store.today = UsageStoreFile.TodayRecord(date: todayKey, apps: hourlyMap)
            }
            saveStore()
        }

        if let todayRec = store.today, todayRec.date != todayKey {
            var dayMap = store.days[todayRec.date] ?? [:]
            for (id, rec) in todayRec.apps {
                if dayMap[id] == nil {
                    dayMap[id] = UsageStoreFile.DailyAppRecord(
                        name: rec.name,
                        total: rec.hourly.reduce(0, +),
                        up: rec.hourlyUp.reduce(0, +),
                        meteredTotal: rec.meteredHourly.reduce(0, +),
                        meteredUp: rec.meteredHourlyUp.reduce(0, +),
                        tunTotal: rec.tunHourly.reduce(0, +),
                        tunUp: rec.tunHourlyUp.reduce(0, +),
                        meteredTunTotal: rec.meteredTunHourly.reduce(0, +),
                        meteredTunUp: rec.meteredTunHourlyUp.reduce(0, +)
                    )
                }
            }
            store.days[todayRec.date] = dayMap
            store.today = UsageStoreFile.TodayRecord(date: todayKey, apps: [:])
        }
    }
}
