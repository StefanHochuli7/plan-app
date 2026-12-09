import SwiftUI
import SwiftData
import Charts

/// "Zeit": tracked time as charts (Stefan, 9.12.2026).
/// Total on top, then the time per day (week, month) or per task (today), then per task as bars.
struct TimeView: View {
    @Query private var entries: [TimeEntry]
    @Query private var tasks: [PlanTask]
    let area: Area
    @AppStorage("timeRange") private var range = 0
    @State private var picked: String?
    @State private var labelPick: String?

    static let noLabel = "Ohne Label"
    /// label colours: orbit colours without the berry (no violet), then lighter
    static let labelColors: [Color] = [Theme.ember, Theme.sun, Color(hex: 0x9AA3BD), Theme.ink,
                                       Theme.ember.opacity(0.55), Theme.sun.opacity(0.55), Color(hex: 0x9AA3BD).opacity(0.55), Theme.ink.opacity(0.55)]

    struct Row: Identifiable { let id: String; let title: String; let min: Int }
    struct LabelRow: Identifiable { let id: String; let min: Int; let color: Color }
    struct DayRow: Identifiable { let id: String; let label: String; let min: Int }

    static let bar = Theme.ember

    private var from: String {
        let t = Day.today()
        switch range {
        case 1: var d = t; while Day.isoWeekday(d) != 1 { d = Day.add(d, -1) }; return d
        case 2: return String(t.prefix(8)) + "01"
        default: return t
        }
    }

    /// every day of the range, also the ones still to come (zero)
    private var days: [String] {
        switch range {
        case 1: return (0..<7).map { Day.add(from, $0) }
        case 2:
            let n = Day.cal.range(of: .day, in: .month, for: Day.date(from))?.count ?? 30
            return (0..<n).map { Day.add(from, $0) }
        default: return [from]
        }
    }

    var body: some View {
        let t = Day.today()
        let list = entries.filter { $0.areaRaw == area.rawValue && $0.day >= from && $0.day <= t }
        let labelsOf = Dictionary(tasks.map { ($0.uid, $0.labels) }, uniquingKeysWith: { a, _ in a })
        func labels(_ uid: String) -> [String] {
            let l = labelsOf[uid] ?? []
            return l.isEmpty ? [Self.noLabel] : Array(Set(l))
        }
        var perLabel: [String: Int] = [:]
        for e in list { for l in labels(e.taskUID) { perLabel[l, default: 0] += e.minutes } }
        let labelOrder = perLabel.sorted { $0.key == Self.noLabel ? false : $1.key == Self.noLabel ? true : $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        let labelRows = labelOrder.enumerated().map { i, kv in
            LabelRow(id: kv.key, min: kv.value,
                     color: kv.key == Self.noLabel ? Color.secondary.opacity(0.35) : Self.labelColors[i % Self.labelColors.count])
        }
        let shown = labelPick.flatMap { p in perLabel[p] == nil ? nil : p }
        let taskList = shown == nil ? list : list.filter { labels($0.taskUID).contains(shown!) }
        let byTask = Dictionary(grouping: taskList, by: \.taskUID)
            .map { Row(id: $0.key, title: $0.value.first?.title ?? "", min: $0.value.reduce(0) { $0 + $1.minutes }) }
            .sorted { $0.min > $1.min }
        let perDay = Dictionary(grouping: list, by: \.day).mapValues { $0.reduce(0) { $0 + $1.minutes } }
        let dayRows = days.map { d in
            DayRow(id: d, label: range == 1 ? Repeats.wd[Day.isoWeekday(d) - 1] : String(Int(d.suffix(2)) ?? 0),
                   min: perDay[d] ?? 0)
        }
        let total = list.reduce(0) { $0 + $1.minutes }
        return List {
            Section {
                Picker("Zeitraum", selection: $range) {
                    Text("Heute").tag(0); Text("Woche").tag(1); Text("Monat").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .listRowBackground(Color.clear)

            Section {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Total").font(.subheadline).foregroundStyle(.secondary)
                        Text(Dur.text(total))
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .accessibilityElement(children: .combine)
                    if range > 0 { dayChart(dayRows) }
                }
                .padding(.vertical, 6)
            }

            if !labelRows.isEmpty {
                Section {
                    labelChart(labelRows, total: total, shown: shown)
                } header: {
                    Text("Nach Label")
                } footer: {
                    Text("Mehrere Labels zählen bei jedem Label. Antippen filtert.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section {
                if byTask.isEmpty {
                    Text("Keine Zeit erfasst.").foregroundStyle(.secondary)
                } else {
                    taskChart(byTask)
                }
            } header: {
                HStack {
                    Text("Nach Aufgabe")
                    if let l = shown {
                        Spacer()
                        Button { withAnimation(.snappy) { labelPick = nil } } label: {
                            Label(l == Self.noLabel ? l : "@\(l)", systemImage: "xmark.circle.fill")
                                .labelStyle(.titleAndIcon).font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Filter \(l) aufheben")
                    }
                }
            }
        }
        .animation(.snappy, value: range)
        .navigationTitle("Zeit")
    }

    // MARK: charts

    /// Week: Mo–So, month: every day. Tap or hover shows the value.
    private func dayChart(_ rows: [DayRow]) -> some View {
        let today = Day.today()
        let maxMin = max(60, rows.map(\.min).max() ?? 0)
        return Chart(rows) { r in
            BarMark(x: .value("Tag", r.id), y: .value("Minuten", r.min), width: .ratio(range == 1 ? 0.55 : 0.7))
                .cornerRadius(range == 1 ? 6 : 3)
                .foregroundStyle(r.id > today ? Self.bar.opacity(0.15) : (picked == nil || picked == r.id ? Self.bar : Self.bar.opacity(0.35)))
                .accessibilityLabel(Day.longText(r.id))
                .accessibilityValue(Dur.text(r.min))
            if picked == r.id {
                RuleMark(x: .value("Tag", r.id))
                    .foregroundStyle(.clear)
                    .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 1) {
                            Text(Day.text(r.id)).font(.caption2).foregroundStyle(.secondary)
                            Text(Dur.text(r.min)).font(.caption.weight(.semibold)).monospacedDigit()
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.regularMaterial))
                    }
            }
        }
        .chartXSelection(value: $picked)
        .chartXAxis {
            AxisMarks(values: rows.map(\.id)) { v in
                if let d = v.as(String.self), let r = rows.first(where: { $0.id == d }),
                   range == 1 || [1, 8, 15, 22, 29].contains(Int(r.label) ?? 0) {
                    AxisValueLabel { Text(r.label).font(.caption2) }
                }
            }
        }
        .chartYScale(domain: 0...Double(maxMin) * 1.15)
        .chartYAxis {
            AxisMarks(position: .leading, values: Array(stride(from: 0, through: Int(Double(maxMin) * 1.15), by: step(maxMin)))) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                AxisValueLabel { if let m = v.as(Int.self) { Text(axisText(m)).font(.caption2) } }
            }
        }
        .frame(height: 170)
    }

    /// Donut with the total in the middle, beside it the labels (tap filters "Nach Aufgabe").
    private func labelChart(_ rows: [LabelRow], total: Int, shown: String?) -> some View {
        let donut = Chart(rows) { r in
            SectorMark(angle: .value("Minuten", r.min), innerRadius: .ratio(0.62), angularInset: 1.5)
                .cornerRadius(4)
                .foregroundStyle(r.color)
                .opacity(shown == nil || shown == r.id ? 1 : 0.3)
                .accessibilityLabel(r.id)
                .accessibilityValue(Dur.text(r.min))
        }
        .chartLegend(.hidden)
        .chartBackground { _ in
            VStack(spacing: 0) {
                Text(Dur.text(shown.flatMap { s in rows.first { $0.id == s }?.min } ?? total))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                if let s = shown { Text(s == Self.noLabel ? s : "@\(s)").font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(.horizontal, 20)
        }
        .frame(width: 150, height: 150)
        let legend = VStack(alignment: .leading, spacing: 2) {
            ForEach(rows) { r in
                Button {
                    withAnimation(.snappy) { labelPick = labelPick == r.id ? nil : r.id }
                } label: {
                    HStack(spacing: 8) {
                        Circle().fill(r.color).frame(width: 10, height: 10)
                        Text(r.id == Self.noLabel ? r.id : "@\(r.id)").lineLimit(1)
                            .foregroundStyle(r.id == Self.noLabel ? .secondary : .primary)
                        Spacer(minLength: 8)
                        Text(Dur.text(r.min)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline.weight(shown == r.id ? .semibold : .regular))
                    .padding(.vertical, 5).padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(shown == r.id ? r.color.opacity(0.18) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(shown == r.id ? .isSelected : [])
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 20) { donut; legend.frame(minWidth: 170) }
            VStack(spacing: 14) { donut; legend }
        }
        .padding(.vertical, 6)
    }

    /// One horizontal bar per task, longest first, with the time at its end.
    private func taskChart(_ rows: [Row]) -> some View {
        let maxMin = rows.first?.min ?? 1
        return Chart(rows) { r in
            BarMark(x: .value("Minuten", r.min), y: .value("Aufgabe", r.id), height: .fixed(14))
                .cornerRadius(7)
                .foregroundStyle(Self.bar.gradient)
                .annotation(position: .trailing, alignment: .leading, spacing: 6) {
                    Text(Dur.text(r.min)).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                }
                .accessibilityLabel(r.title)
                .accessibilityValue(Dur.text(r.min))
        }
        .chartXScale(domain: 0...Double(maxMin) * 1.35)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks { v in
                AxisValueLabel(horizontalSpacing: 8) {
                    if let id = v.as(String.self) {
                        Text(rows.first { $0.id == id }?.title ?? "").font(.subheadline).foregroundStyle(.primary).lineLimit(1)
                    }
                }
            }
        }
        .frame(height: CGFloat(rows.count) * 34 + 8)
        .padding(.vertical, 4)
    }

    /// grid lines at whole or half hours
    private func step(_ maxMin: Int) -> Int {
        maxMin <= 90 ? 30 : max(60, Int((Double(maxMin) / 3 / 60).rounded(.up)) * 60)
    }

    private func axisText(_ m: Int) -> String {
        if m == 0 { return "0" }
        if m % 60 == 0 { return "\(m / 60) Std" }
        return m < 60 ? "\(m) Min" : String(format: "%.1f Std", Double(m) / 60)
    }
}
