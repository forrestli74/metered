import SwiftUI

/// Selection state that outlives the panel being closed and reopened.
final class PanelState: ObservableObject {
    @Published var range: RangeMode = .today
    @Published var focus: String?
    @Published var bucket: Int?
    @Published var byUsage = true
    @Published var showSettings = false
}

struct PanelView: View {
    @ObservedObject var recorder: UsageRecorder
    @ObservedObject var state: PanelState
    @ObservedObject var network: NetworkMonitor

    @State private var hoverRow: String?
    @State private var hoverBar: Int?

    static let maxVisibleRows = 8
    private let contentWidth: CGFloat = 340

    /// Height of the whole panel for a given number of rows (rows beyond 8 scroll).
    static func panelHeight(rowCount: Int, showSettings: Bool = false, hasCustomExcluded: Bool = false) -> CGFloat {
        if showSettings {
            return hasCustomExcluded ? 656 : 628
        }
        return 371 + 33 * CGFloat(min(rowCount, maxVisibleRows))
    }

    init(recorder: UsageRecorder, state: PanelState = PanelState(), network: NetworkMonitor = NetworkMonitor(preview: true)) {
        self.recorder = recorder
        self.state = state
        self.network = network
    }

    private var model: UsageModel { recorder.model }
    private var series: Series { model.series(range: state.range, focus: state.focus) }
    private var focused: UsageApp? { model.app(state.focus) }
    private var accent: Color { focused?.color ?? Palette.accentTop }

    private func value(_ app: UsageApp, bucket index: Int?) -> Double {
        guard let index else { return model.total(app, range: state.range) }
        switch state.range {
        case .today:
            return index < app.hourly.count ? app.hourly[index] : 0
        case .cycle:
            return index < app.daily.count ? app.daily[index] : 0
        case .history:
            return index < app.monthly.count ? app.monthly[index] : 0
        }
    }

    private var sortedApps: [UsageApp] {
        if state.byUsage {
            return model.apps.sorted { value($0, bucket: state.bucket) > value($1, bucket: state.bucket) }
        }
        return model.apps.sorted { $0.name < $1.name }
    }

    private var rowMax: Double {
        max(model.apps.map { value($0, bucket: state.bucket) }.max() ?? 1, 1)
    }

    private func caption(_ s: Series) -> String {
        let scope = recorder.meteredOnly ? " · metered" : ""
        if let index = state.bucket, index < s.labels.count { return s.labels[index] + scope }
        let base: String
        switch state.range {
        case .today: base = "today"
        case .cycle: base = model.cycleRangeCaption()
        case .history: base = model.historyRangeCaption()
        }
        if let focused { return "\(focused.name) · \(base)\(scope)" }
        return base + scope
    }

    var body: some View {
        let s = series
        let total = state.bucket.flatMap { $0 < s.values.count ? s.values[$0] : nil } ?? s.total
        let up = state.bucket.flatMap { $0 < s.ups.count ? s.ups[$0] : nil } ?? s.upTotal

        VStack(alignment: .leading, spacing: 0) {
            header
            if state.showSettings {
                SettingsView(recorder: recorder, state: state)
                    .padding(.top, 14)
            } else {
                segmented.padding(.top, 12)
                totalRow(total: total, up: up, caption: caption(s)).padding(.top, 13)
                metaRow(s).padding(.top, 12)
                chart(s).padding(.top, 11)
                listHeader(s).padding(.top, 13)
                rows.padding(.top, 4)
            }
            footer.padding(.top, 9)
        }
        .padding(14)
        .frame(width: 368)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.bg))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.10), lineWidth: 1))
        .environment(\.colorScheme, .dark)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 8) {
            if state.showSettings {
                Button {
                    state.showSettings = false
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Palette.muted)
                            .frame(width: 23, height: 23)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.10), lineWidth: 1))

                        Text("Settings")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(Palette.text)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 8)
            } else {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Palette.accentTop)
                    .frame(width: 23, height: 23)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Palette.accentTop.opacity(0.16)))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.accentTop.opacity(0.28), lineWidth: 1))

                Text("metered")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Palette.text)

                Spacer(minLength: 8)

                Circle().fill(Palette.green).frame(width: 4, height: 4)
                Text("live")
                    .font(.system(size: 10.5))
                    .foregroundColor(Palette.muted)

                Button {
                    state.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(Palette.muted)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
        }
    }

    // MARK: range switch

    private var segmented: some View {
        HStack(spacing: 2) {
            ForEach(RangeMode.allCases) { mode in
                Button {
                    state.range = mode
                    state.bucket = nil
                    hoverBar = nil
                } label: {
                    Text(mode.title(cycleStartDay: model.cycleStartDay))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(state.range == mode ? Palette.text : Palette.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(state.range == mode ? 0.10 : 0)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
    }

    // MARK: totals

    private func totalRow(total: Double, up: Double, caption: String) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text(fmtBytes(total))
                    .font(.system(size: 31, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(Palette.text)
                Text(caption.uppercased())
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.6)
                    .foregroundColor(Palette.faint)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text("↓ \(fmtBytes(total - up))")
                Text("↑ \(fmtBytes(up))")
            }
            .font(.system(size: 10.5))
            .monospacedDigit()
            .foregroundColor(Palette.muted)
        }
    }

    private func metaRow(_ s: Series) -> some View {
        HStack(spacing: 8) {
            if let index = state.bucket, index < s.labels.count {
                chip(label: s.labels[index], color: nil) { state.bucket = nil }
            } else if let app = focused {
                chip(label: app.name, color: app.color) { state.focus = nil }
            } else {
                let unit: String = {
                    switch state.range {
                    case .today: return "PER HOUR"
                    case .cycle: return "PER DAY"
                    case .history: return "PER MONTH"
                    }
                }()
                Text(unit)
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.6)
                    .foregroundColor(Palette.faint)
            }
            Spacer(minLength: 8)
            meteredToggle
        }
        .frame(height: 22)
    }

    private var meteredToggle: some View {
        let metered = recorder.meteredOnly
        return HStack(spacing: 1) {
            Button {
                recorder.setMeteredOnly(false)
                state.bucket = nil
            } label: {
                Text("All")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(!metered ? Palette.text : Palette.faint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(!metered ? 0.11 : 0)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                recorder.setMeteredOnly(true)
                state.bucket = nil
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color(hex: 0xF0C069).opacity(metered ? 1 : 0.45))
                        .frame(width: 4.5, height: 4.5)
                    Text("Metered")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(metered ? Color(hex: 0xF0C069) : Palette.faint)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(metered ? Color(hex: 0xF0C069).opacity(0.16) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func chip(label: String, color: Color?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color {
                    Circle().fill(color).frame(width: 6, height: 6)
                }
                Text(label)
                    .font(.system(size: 10.5))
                    .foregroundColor(Palette.text)
                    .lineLimit(1)
                Text("×")
                    .font(.system(size: 11))
                    .foregroundColor(Palette.faint)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(Capsule().stroke(Color.white.opacity(0.13), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: chart

    private func chart(_ s: Series) -> some View {
        GeometryReader { geo in
            let n = max(s.values.count, 1)
            let gap: CGFloat = n <= 12 ? 6 : (n > 24 ? 3 : 2.5)
            let rawMax = s.values.max() ?? 0
            let yMax = niceByteCeiling(rawMax)
            let maxValue = max(yMax, 1)
            let yAxisWidth: CGFloat = 42
            let yAxisGap: CGFloat = 6
            let plotWidth = max(1, geo.size.width - yAxisWidth - yAxisGap)
            let barWidth = max(1, (plotWidth - gap * CGFloat(n - 1)) / CGFloat(n))
            let barArea: CGFloat = 86

            ZStack(alignment: .topLeading) {
                // Horizontal reference gridlines (top, mid, baseline)
                Rectangle()
                    .fill(Color.white.opacity(0.045))
                    .frame(width: plotWidth, height: 1)
                    .offset(y: 0)

                Rectangle()
                    .fill(Color.white.opacity(0.045))
                    .frame(width: plotWidth, height: 1)
                    .offset(y: barArea / 2)

                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: plotWidth, height: 1)
                    .offset(y: barArea)

                // Y-axis tick labels on the right
                if yMax > 0 {
                    Text(fmtAxisBytes(yMax))
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundColor(Palette.faint)
                        .lineLimit(1)
                        .frame(width: yAxisWidth, alignment: .trailing)
                        .offset(x: plotWidth + yAxisGap, y: -5)

                    Text(fmtAxisBytes(yMax / 2))
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundColor(Palette.faint)
                        .lineLimit(1)
                        .frame(width: yAxisWidth, alignment: .trailing)
                        .offset(x: plotWidth + yAxisGap, y: barArea / 2 - 5)
                }

                Text("0")
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundColor(Palette.faint)
                    .lineLimit(1)
                    .frame(width: yAxisWidth, alignment: .trailing)
                    .offset(x: plotWidth + yAxisGap, y: barArea - 5)

                ForEach(0..<s.values.count, id: \.self) { i in
                    let value = s.values[i]
                    let height = value > 0 ? max(1.5, CGFloat(value / maxValue) * barArea) : 0
                    let x = CGFloat(i) * (barWidth + gap)
                    let selected = state.bucket == i

                    if selected {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.white.opacity(0.55))
                            .frame(width: barWidth + 2, height: 2)
                            .offset(x: x - 1, y: barArea + 2)
                    }

                    if height > 0 {
                        let radius = min(2.5, barWidth / 2.2)
                        RoundedRectangle(cornerRadius: radius)
                            .fill(
                                LinearGradient(
                                    colors: [accent.opacity(0.95), accent.opacity(0.26)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: barWidth, height: height)
                            .overlay(
                                RoundedRectangle(cornerRadius: radius)
                                    .stroke(Color.white.opacity(selected ? 0.45 : 0), lineWidth: 0.8)
                            )
                            .offset(x: x, y: barArea - height)
                    }

                    if s.isNow[i] {
                        Rectangle()
                            .fill(Color.white.opacity(0.5))
                            .frame(width: 1, height: 6)
                            .offset(x: x + barWidth / 2, y: barArea - 3)
                    }

                    Rectangle()
                        .fill(Color.clear)
                        .frame(width: barWidth + gap, height: barArea)
                        .contentShape(Rectangle())
                        .offset(x: x - gap / 2)
                        .onHover { inside in
                            if inside {
                                hoverBar = i
                            } else if hoverBar == i {
                                hoverBar = nil
                            }
                        }
                        .onTapGesture {
                            selectBucket(i)
                        }

                    if let label = s.axis[i] {
                        Text(label)
                            .font(.system(size: 9.5))
                            .monospacedDigit()
                            .foregroundColor(Palette.faint)
                            .frame(width: 44)
                            .offset(x: min(max(0, x + barWidth / 2 - 22), plotWidth - 44), y: barArea + 5)
                    }
                }

                if let i = hoverBar, i < n, s.values[i] > 0 {
                    let x = CGFloat(i) * (barWidth + gap) + barWidth / 2
                    let height = max(1.5, CGFloat(s.values[i] / maxValue) * barArea)

                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 1, height: barArea)
                        .offset(x: x)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                        .offset(x: x - 2.5, y: barArea - height - 2.5)

                    tooltip(s, index: i)
                        .offset(
                            x: min(max(0, x - 70), plotWidth - 140),
                            y: max(0, barArea - height - 52)
                        )
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 102)
    }

    private func selectBucket(_ index: Int) {
        guard state.focus == nil else { return }
        let s = series
        guard s.values.indices.contains(index), s.values[index] > 0 else { return }
        state.bucket = state.bucket == index ? nil : index
    }

    private func tooltip(_ s: Series, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(s.labels[index])
                .font(.system(size: 10.5))
                .foregroundColor(Palette.faint)
            Text(fmtBytes(s.values[index]))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(Palette.text)
            Text("↓ \(fmtBytes(s.values[index] - s.ups[index]))  ·  ↑ \(fmtBytes(s.ups[index]))")
                .font(.system(size: 10.5))
                .foregroundColor(Palette.muted)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(width: 140, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(Palette.tipBG))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.13), lineWidth: 1))
    }

    // MARK: apps

    private func listHeader(_ s: Series) -> some View {
        HStack {
            Text(state.bucket.flatMap { $0 < s.labels.count ? "APPS · \(s.labels[$0].uppercased())" : nil } ?? "APPS")
                .font(.system(size: 10, weight: .medium))
                .tracking(0.6)
                .foregroundColor(Palette.faint)
            Spacer(minLength: 8)
            Button {
                state.byUsage.toggle()
            } label: {
                Text(state.byUsage ? "by usage ↓" : "by name ↓")
                    .font(.system(size: 10.5))
                    .foregroundColor(Palette.faint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var visibleRows: Int { min(sortedApps.count, Self.maxVisibleRows) }
    private var listHeight: CGFloat { max(0, CGFloat(visibleRows) * 33 - 1) }

    private var rows: some View {
        ScrollView(.vertical) {
            VStack(spacing: 1) {
                ForEach(sortedApps) { app in
                    row(app)
                }
            }
        }
        .scrollIndicators(.automatic)
        .frame(height: listHeight)
    }

    private func row(_ app: UsageApp) -> some View {
        let amount = value(app, bucket: state.bucket)
        let share = amount / rowMax
        let selected = state.focus == app.id
        let hovered = hoverRow == app.id

        return Button {
            guard state.bucket == nil else { return }
            state.focus = selected ? nil : app.id
        } label: {
            HStack(spacing: 8) {
                Group {
                    if let icon = app.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 20, height: 20)
                    } else {
                        Text(app.initial)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(app.color)
                            .frame(width: 20, height: 20)
                            .background(RoundedRectangle(cornerRadius: 6).fill(app.color.opacity(0.17)))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(app.color.opacity(0.30), lineWidth: 1))
                    }
                }
                .frame(width: 20, height: 20)

                Text(app.name)
                    .font(.system(size: 12.5))
                    .foregroundColor(Palette.text)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(fmtBytes(amount))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundColor(Palette.muted)
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(alignment: .leading) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: app.color.opacity(0.10), location: 0),
                                .init(color: app.color.opacity(0.015), location: 0.62),
                                .init(color: app.color.opacity(0), location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: contentWidth * CGFloat(max(0.02, share)))
            }
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.white.opacity(selected ? 0.075 : (hovered && state.bucket == nil ? 0.045 : 0)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.white.opacity(selected ? 0.09 : 0), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside {
                hoverRow = app.id
            } else if hoverRow == app.id {
                hoverRow = nil
            }
        }
        .contextMenu {
            Button("Treat as VPN / proxy (TUN dedup)") {
                recorder.excludeApp(id: app.id, name: app.name)
            }
        }
    }

    // MARK: footer

    private var footer: some View {
        VStack(spacing: 9) {
            Rectangle()
                .fill(Color.white.opacity(0.055))
                .frame(height: 1)

            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(network.metered ? Color(hex: 0xF0C069) : Palette.green)
                        .frame(width: 5, height: 5)
                    Text("\(network.label) · \(network.metered ? "metered" : "unmetered")")
                }
                Spacer(minLength: 8)
                Text("3 paused")
            }
            .font(.system(size: 10.5))
            .foregroundColor(Palette.faint)
        }
    }
}
