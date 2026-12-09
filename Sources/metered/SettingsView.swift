import SwiftUI

struct SettingsView: View {
    @ObservedObject var recorder: UsageRecorder
    @ObservedObject var state: PanelState

    @State private var selectedDate: Date = Calendar.current.startOfDay(for: Date())
    @State private var displayedMonth: Date = CycleCalendar.startOfMonth(for: Date())
    @State private var confirmingClear = false
    @State private var justCleared = false
    @State private var launchAtLogin = LoginItem.isEnabled

    private let cal = Calendar.current
    private let weekdays = ["S", "M", "T", "W", "T", "F", "S"]

    private var today: Date {
        cal.startOfDay(for: Date())
    }

    private var currentMonth: Date {
        CycleCalendar.startOfMonth(for: today, calendar: cal)
    }

    private var cycleRangeText: String {
        let days = recorder.model.cycleDays
        guard let first = days.first, let last = days.last else { return "" }
        return "\(CycleCalendar.dayLabel(first)) – \(CycleCalendar.dayLabel(last))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            cycleSection
            proxySection
            startupSection
            cleanDataSection
        }
    }

    // MARK: startup

    private var startupSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("STARTUP")

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Launch at login")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Palette.text)
                    if LoginItem.needsApproval {
                        Text("Allow metered in System Settings → Login Items.")
                            .font(.system(size: 10))
                            .foregroundColor(Palette.muted)
                    }
                }

                Spacer(minLength: 6)

                customSwitch(isOn: launchAtLogin) {
                    LoginItem.setEnabled(!launchAtLogin)
                    launchAtLogin = LoginItem.isEnabled
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        // The panel is reused, so re-read in case System Settings changed it.
        .onAppear { launchAtLogin = LoginItem.isEnabled }
    }

    // MARK: proxy / VPN exclusion

    private var proxySection: some View {
        let customEntries = recorder.customExcluded.sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }

        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle("VPN / PROXY")

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Split proxy / TUN traffic")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Palette.text)
                        Text("Attributes proxied bytes to apps and deducts from proxy rows. Display only; raw data unchanged.")
                            .font(.system(size: 10))
                            .foregroundColor(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 6)

                    customSwitch(isOn: recorder.excludeProxies) {
                        recorder.setExcludeProxies(!recorder.excludeProxies)
                    }
                }

                if !customEntries.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(customEntries, id: \.key) { id, name in
                                Button {
                                    recorder.includeApp(id: id)
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(name)
                                            .font(.system(size: 10))
                                            .foregroundColor(Palette.text)
                                        Text("×")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(Palette.faint)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.white.opacity(0.06)))
                                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    // MARK: billing cycle

    private var cycleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("BILLING CYCLE")

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reset day of month")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Palette.text)
                        Text("Current cycle: \(cycleRangeText)")
                            .font(.system(size: 10.5))
                            .foregroundColor(Palette.muted)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 4) {
                        stepButton("−", disabled: recorder.cycleStartDay <= 1) {
                            recorder.setCycleStartDay(recorder.cycleStartDay - 1)
                            state.bucket = nil
                        }

                        Text(CycleCalendar.ordinal(recorder.cycleStartDay))
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(Palette.text)
                            .frame(width: 38)

                        stepButton("+", disabled: recorder.cycleStartDay >= 31) {
                            recorder.setCycleStartDay(recorder.cycleStartDay + 1)
                            state.bucket = nil
                        }
                    }
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    private func stepButton(_ label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(disabled ? Palette.faint.opacity(0.45) : Palette.text)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(disabled ? 0.03 : 0.08)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(disabled ? 0.04 : 0.12), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: clean data

    private var cleanDataSection: some View {
        let summary = recorder.dataSummary(through: selectedDate)
        let hasData = summary.bytes > 0

        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle("CLEAN DATA")

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("On or before day")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Palette.text)
                    Spacer(minLength: 8)
                    Text(CycleCalendar.fullDayLabel(selectedDate))
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(Palette.accentTop)
                }

                miniCalendar

                Text(summaryText(summary))
                    .font(.system(size: 10.5))
                    .foregroundColor(hasData ? Palette.muted : Palette.faint)
                    .lineLimit(2)

                actionRow(hasData: hasData, bytes: summary.bytes)
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }

    private func summaryText(_ summary: (bytes: Double, dayCount: Int)) -> String {
        if summary.bytes <= 0 {
            return "No recorded data on or before \(CycleCalendar.fullDayLabel(selectedDate))."
        }
        let dayWord = summary.dayCount == 1 ? "day" : "days"
        return "Will clear \(fmtBytes(summary.bytes)) across \(summary.dayCount) \(dayWord) (through \(CycleCalendar.dayLabel(selectedDate)))."
    }

    @ViewBuilder
    private func actionRow(hasData: Bool, bytes: Double) -> some View {
        if justCleared {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundColor(Palette.green)
                Text("Data cleared")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Palette.green)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7).fill(Palette.green.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.green.opacity(0.25), lineWidth: 1))
        } else if confirmingClear {
            HStack(spacing: 8) {
                Button {
                    confirmingClear = false
                } label: {
                    Text("Cancel")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(Palette.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    recorder.cleanData(through: selectedDate)
                    state.bucket = nil
                    if let focus = state.focus, recorder.model.app(focus) == nil {
                        state.focus = nil
                    }
                    confirmingClear = false
                    justCleared = true
                } label: {
                    Text("Confirm clear (\(fmtBytes(bytes)))")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(Color(hex: 0xFF9AA2))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0xF07178).opacity(0.22)))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: 0xF07178).opacity(0.45), lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } else {
            Button {
                confirmingClear = true
                justCleared = false
            } label: {
                Text("Clear data through \(CycleCalendar.dayLabel(selectedDate))")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(hasData ? Color(hex: 0xF79AA0) : Palette.faint)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(hasData ? Color(hex: 0xF07178).opacity(0.14) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(hasData ? Color(hex: 0xF07178).opacity(0.32) : Color.white.opacity(0.06), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!hasData)
        }
    }

    // MARK: inline mini calendar

    private var miniCalendar: some View {
        let canGoNext = displayedMonth < currentMonth
        let cells = calendarCells(for: displayedMonth)

        return VStack(spacing: 6) {
            HStack {
                Button {
                    if let prev = cal.date(byAdding: .month, value: -1, to: displayedMonth) {
                        displayedMonth = prev
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(Palette.muted)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Text(CycleCalendar.monthLabel(displayedMonth))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(Palette.text)

                Spacer()

                Button {
                    if canGoNext, let next = cal.date(byAdding: .month, value: 1, to: displayedMonth) {
                        displayedMonth = min(next, currentMonth)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(canGoNext ? Palette.muted : Palette.faint.opacity(0.35))
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canGoNext)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                ForEach(0..<7, id: \.self) { idx in
                    Text(weekdays[idx])
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(Palette.faint)
                        .frame(height: 16)
                }

                ForEach(0..<cells.count, id: \.self) { idx in
                    if let dayDate = cells[idx] {
                        dayCell(dayDate)
                    } else {
                        Color.clear.frame(height: 24)
                    }
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.06), lineWidth: 1))
    }

    private func dayCell(_ date: Date) -> some View {
        let isFuture = date > today
        let isSelected = cal.isDate(date, inSameDayAs: selectedDate)
        let isInRange = !isFuture && date <= selectedDate
        let isToday = cal.isDate(date, inSameDayAs: today)
        let dayNum = cal.component(.day, from: date)

        return Button {
            selectedDate = date
            confirmingClear = false
            justCleared = false
        } label: {
            Text("\(dayNum)")
                .font(.system(size: 11, weight: (isSelected || isToday) ? .semibold : .regular))
                .monospacedDigit()
                .foregroundColor(
                    isFuture
                        ? Palette.faint.opacity(0.35)
                        : (isSelected ? Palette.text : (isInRange ? Palette.text.opacity(0.92) : Palette.muted))
                )
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(
                            isSelected
                                ? Palette.accentTop.opacity(0.28)
                                : (isInRange ? Color(hex: 0xF07178).opacity(0.10) : Color.clear)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(
                            isSelected
                                ? Palette.accentTop.opacity(0.75)
                                : (isToday ? Color.white.opacity(0.18) : Color.clear),
                            lineWidth: 1
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }

    private func calendarCells(for monthStart: Date) -> [Date?] {
        let comps = cal.dateComponents([.year, .month], from: monthStart)
        guard let year = comps.year, let month = comps.month else { return [] }
        let daysCount = CycleCalendar.daysInMonth(year: year, month: month, calendar: cal)
        let firstWeekday = cal.component(.weekday, from: monthStart) // 1 = Sun ... 7 = Sat
        let leadingBlanks = max(0, firstWeekday - 1)

        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for d in 1...daysCount {
            cells.append(CycleCalendar.makeDate(year: year, month: month, day: d, calendar: cal))
        }
        while cells.count < 42 {
            cells.append(nil)
        }
        return cells
    }

    private func customSwitch(isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? Palette.accentBottom : Color.white.opacity(0.14))
                    .overlay(
                        Capsule()
                            .stroke(isOn ? Palette.accentTop.opacity(0.5) : Color.white.opacity(0.12), lineWidth: 1)
                    )
                    .frame(width: 30, height: 17)

                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                    .frame(width: 13, height: 13)
                    .padding(2)
            }
            .animation(.easeInOut(duration: 0.14), value: isOn)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .tracking(0.6)
            .foregroundColor(Palette.faint)
    }
}
