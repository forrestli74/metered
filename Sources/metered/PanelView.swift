import SwiftUI

struct PanelView: View {
    let model: UsageModel

    @State private var range: RangeMode
    @State private var focus: String?
    @State private var byUsage = true
    @State private var hoverRow: String?
    @State private var hoverBar: Int?

    private let contentWidth: CGFloat = 340

    init(model: UsageModel, range: RangeMode = .today, focus: String? = nil) {
        self.model = model
        _range = State(initialValue: range)
        _focus = State(initialValue: focus)
    }

    private var series: Series { model.series(range: range, focus: focus) }
    private var focused: UsageApp? { model.app(focus) }
    private var accent: Color { focused?.color ?? Palette.accentTop }

    private var sortedApps: [UsageApp] {
        if byUsage {
            return model.apps.sorted { model.total($0, range: range) > model.total($1, range: range) }
        }
        return model.apps.sorted { $0.name < $1.name }
    }

    private var rowMax: Double {
        max(model.apps.map { model.total($0, range: range) }.max() ?? 1, 1)
    }

    private var caption: String {
        let base = range == .today ? "today" : "last 30 days"
        if let focused { return "\(focused.name) · \(base)" }
        return base
    }

    var body: some View {
        let s = series

        VStack(alignment: .leading, spacing: 0) {
            header
            segmented.padding(.top, 12)
            totalRow(s).padding(.top, 13)
            metaRow.padding(.top, 12)
            chart(s).padding(.top, 7)
            listHeader.padding(.top, 13)
            rows.padding(.top, 4)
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
        }
    }

    // MARK: range switch

    private var segmented: some View {
        HStack(spacing: 2) {
            ForEach(RangeMode.allCases) { mode in
                Button {
                    range = mode
                } label: {
                    Text(mode.title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(range == mode ? Palette.text : Palette.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(range == mode ? 0.10 : 0)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
    }

    // MARK: totals

    private func totalRow(_ s: Series) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 5) {
                Text(fmtBytes(s.total))
                    .font(.system(size: 31, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(Palette.text)
                Text(caption.uppercased())
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.6)
                    .foregroundColor(Palette.faint)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text("↓ \(fmtBytes(s.downTotal))")
                Text("↑ \(fmtBytes(s.upTotal))")
            }
            .font(.system(size: 10.5))
            .monospacedDigit()
            .foregroundColor(Palette.muted)
        }
    }

    private var metaRow: some View {
        HStack(spacing: 8) {
            if let app = focused {
                chip(app)
            } else {
                Text(range == .today ? "PER HOUR" : "PER DAY")
                    .font(.system(size: 10, weight: .medium))
                    .tracking(0.6)
                    .foregroundColor(Palette.faint)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 19)
    }

    private func chip(_ app: UsageApp) -> some View {
        Button {
            focus = nil
        } label: {
            HStack(spacing: 6) {
                Circle().fill(app.color).frame(width: 6, height: 6)
                Text(app.name)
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
            let n = s.values.count
            let gap: CGFloat = n > 24 ? 3 : 2.5
            let width = geo.size.width
            let barWidth = max(1, (width - gap * CGFloat(n - 1)) / CGFloat(n))
            let maxValue = max(s.values.max() ?? 1, 1) * 1.1
            let barArea: CGFloat = 86

            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(width: width, height: 1)
                    .offset(y: barArea)

                ForEach(0..<n, id: \.self) { i in
                    let value = s.values[i]
                    let height = value > 0 ? max(1.5, CGFloat(value / maxValue) * barArea) : 0
                    let x = CGFloat(i) * (barWidth + gap)

                    if height > 0 {
                        RoundedRectangle(cornerRadius: min(2.5, barWidth / 2.2))
                            .fill(
                                LinearGradient(
                                    colors: [accent.opacity(0.95), accent.opacity(0.26)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: barWidth, height: height)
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

                    if let label = s.axis[i] {
                        Text(label)
                            .font(.system(size: 9.5))
                            .monospacedDigit()
                            .foregroundColor(Palette.faint)
                            .frame(width: 44)
                            .offset(x: min(max(0, x + barWidth / 2 - 22), width - 44), y: barArea + 5)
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
                            x: min(max(0, x - 70), width - 140),
                            y: max(0, barArea - height - 52)
                        )
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 102)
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

    private var listHeader: some View {
        HStack {
            Text("APPS")
                .font(.system(size: 10, weight: .medium))
                .tracking(0.6)
                .foregroundColor(Palette.faint)
            Spacer(minLength: 8)
            Button {
                byUsage.toggle()
            } label: {
                Text(byUsage ? "by usage ↓" : "by name ↓")
                    .font(.system(size: 10.5))
                    .foregroundColor(Palette.faint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var rows: some View {
        VStack(spacing: 1) {
            ForEach(sortedApps) { app in
                row(app)
            }
        }
    }

    private func row(_ app: UsageApp) -> some View {
        let total = model.total(app, range: range)
        let share = total / rowMax
        let selected = focus == app.id
        let hovered = hoverRow == app.id

        return Button {
            focus = selected ? nil : app.id
        } label: {
            HStack(spacing: 8) {
                Text(app.initial)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(app.color)
                    .frame(width: 20, height: 20)
                    .background(RoundedRectangle(cornerRadius: 6).fill(app.color.opacity(0.17)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(app.color.opacity(0.30), lineWidth: 1))

                Text(app.name)
                    .font(.system(size: 12.5))
                    .foregroundColor(Palette.text)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(fmtBytes(total))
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
                    .fill(Color.white.opacity(selected ? 0.075 : (hovered ? 0.045 : 0)))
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
    }

    // MARK: footer

    private var footer: some View {
        VStack(spacing: 9) {
            Rectangle()
                .fill(Color.white.opacity(0.055))
                .frame(height: 1)

            HStack {
                HStack(spacing: 6) {
                    Circle().fill(Palette.green).frame(width: 5, height: 5)
                    Text("Metered connection")
                }
                Spacer(minLength: 8)
                Text("3 paused")
            }
            .font(.system(size: 10.5))
            .foregroundColor(Palette.faint)
        }
    }
}
