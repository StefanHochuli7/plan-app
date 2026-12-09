import SwiftUI
import SwiftData
import Charts

/// "Zeit": tracked time as charts (Stefan, 9.12.2026).
/// Total on top, then the time per day (week, month) or per task (today), then per task as bars.
struct TimeView: View {
    @Query private var entries: [TimeEntry]
    let area: Area
    @AppStorage("timeRange") private var range = 0
    @State private var picked: String?

    struct Row: Identifiable { let id: String; let title: String; let min: Int }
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
        let byTask = Dictionary(grouping: list, by: \.taskUID)
            .map { Row(id: $0.key, title: $0.value.first?.title ?? "", min: $0.value.reduce(0) { $0 + $1.minutes }) }
            .sorted { $0.min > $1.min }
        let perDay = Dictionary(grouping: list, by: \.day).mapValues { $0.reduce(0) { $0 + $1.minutes } }
        let dayRows = days.map { d in
            DayRow(id: d, label: range == 1 ? Repeats.wd[Day.isoWeekday(d) - 1] : String(Int(d.suffix(2)) ?? 0),
                   min: perDay[d] ?? 0)
        }
        let total = list.reduce(0) { $0 + $1.minutes }
        List {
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

            Section("Nach Aufgabe") {
                if byTask.isEmpty {
                    Text("Keine Zeit erfasst.").foregroundStyle(.secondary)
                } else {
                    taskChart(byTask)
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
