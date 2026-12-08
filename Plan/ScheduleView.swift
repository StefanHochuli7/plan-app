import SwiftUI
import SwiftData

/// Day schedule: appointments in an ember wash, tasks in the area wash, now line in ember.
/// Overlapping entries share the width in lanes; short ones show only their title.
struct ScheduleView: View {
    @Query private var tasks: [PlanTask]
    @Query private var appts: [Appointment]
    let area: Area
    let select: (Selection) -> Void
    @State private var day = Day.today()

    let startHour = 6, endHour = 23
    let hourHeight: CGFloat = 44

    struct Ev: Identifiable {
        let id: String; let sel: Selection; let title: String; let time: String?
        let start: Int; let dur: Int; let appt: Bool; let late: Bool
        var lane = 0; var lanes = 1
    }

    var events: [Ev] {
        let td = Day.today()
        var list: [Ev] = []
        for a in appts where a.area == area && a.day == day {
            list.append(Ev(id: a.uid, sel: .appointment(a.uid), title: a.title, time: a.time, start: Day.minutes(a.time) ?? -1, dur: a.duration ?? 60, appt: true, late: false))
        }
        for t in tasks where t.area == area && !t.done {
            guard let d = t.due, d == day || (day == td && d < td) else { continue }
            let timed = d == day ? Day.minutes(t.dueTime) : nil
            list.append(Ev(id: t.uid, sel: .task(t.uid), title: t.title, time: d == day ? t.dueTime : nil, start: timed ?? -1, dur: t.estimate ?? 30, appt: false, late: d < td))
        }
        // lanes for overlapping timed entries
        var timed = list.filter { $0.start >= 0 }.sorted { $0.start < $1.start }
        var group: [Int] = []
        var groupEnd = -1
        var laneEnds: [Int] = []
        func close() { for i in group { timed[i].lanes = laneEnds.count } ; group = []; laneEnds = [] }
        for i in timed.indices {
            let s = timed[i].start, e = s + max(timed[i].dur, 20)
            if s >= groupEnd { close(); groupEnd = -1 }
            if let l = laneEnds.firstIndex(where: { $0 <= s }) { timed[i].lane = l; laneEnds[l] = e } else { timed[i].lane = laneEnds.count; laneEnds.append(e) }
            group.append(i); groupEnd = max(groupEnd, e)
        }
        close()
        return list.filter { $0.start < 0 } + timed
    }

    var body: some View {
        let evs = events
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    Text(Day.date(day).formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    Text(Day.date(day).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    Text(Day.date(day).formatted(.dateTime.day().month(.abbreviated)))
                }
                .font(.headline).lineLimit(1)
                Spacer()
                ControlGroup {
                    Button { day = Day.add(day, -1) } label: { Label("Vortag", systemImage: "chevron.left") }
                    Button("Heute") { day = Day.today() }.disabled(day == Day.today())
                    Button { day = Day.add(day, 1) } label: { Label("Folgetag", systemImage: "chevron.right") }
                }
                .fixedSize()
            }
            let untimed = evs.filter { $0.start < 0 }
            if !untimed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ganztägig").font(.caption).foregroundStyle(.secondary)
                    ForEach(untimed) { e in block(e, height: 28).onTapGesture { select(e.sel) } }
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    TimelineView(.periodic(from: .now, by: 60)) { tl in
                        GeometryReader { geo in
                            let w = geo.size.width - 42
                            ZStack(alignment: .topLeading) {
                                ForEach(startHour...endHour, id: \.self) { h in
                                    HStack(spacing: 4) {
                                        Text(String(format: "%02d:00", h)).font(.caption2).monospacedDigit().foregroundStyle(.tertiary).frame(width: 34, alignment: .trailing)
                                        Rectangle().fill(Color.secondary.opacity(0.15)).frame(height: 0.5)
                                    }
                                    .offset(y: CGFloat(h - startHour) * hourHeight - 7)
                                    .id(h)
                                }
                                ForEach(evs.filter { $0.start >= 0 }) { e in
                                    let y = CGFloat(e.start - startHour * 60) / 60 * hourHeight
                                    let hgt = max(22, CGFloat(e.dur) / 60 * hourHeight - 2)
                                    let lw = w / CGFloat(e.lanes)
                                    block(e, height: hgt)
                                        .frame(width: lw - 2)
                                        .offset(x: 42 + CGFloat(e.lane) * lw, y: y)
                                        .onTapGesture { select(e.sel) }
                                }
                                if day == Day.key(tl.date) {
                                    let m = Day.cal.component(.hour, from: tl.date) * 60 + Day.cal.component(.minute, from: tl.date)
                                    Rectangle().fill(Theme.ember).frame(width: w, height: 1.5)
                                        .overlay(alignment: .leading) { Circle().fill(Theme.ember).frame(width: 8, height: 8).offset(x: -4) }
                                        .offset(x: 42, y: CGFloat(m - startHour * 60) / 60 * hourHeight)
                                }
                            }
                        }
                        .frame(height: CGFloat(endHour - startHour + 1) * hourHeight)
                    }
                }
                .onAppear { proxy.scrollTo(max(startHour, Day.cal.component(.hour, from: Date()) - 1), anchor: .top) }
            }
        }
        .padding(16)
    }

    private func block(_ e: Ev, height: CGFloat) -> some View {
        let tint = e.appt ? Theme.ember : Theme.area(area)
        let tall = height >= 40
        return VStack(alignment: .leading, spacing: 1) {
            Text(e.title + (e.late ? " · überfällig" : "")).lineLimit(tall ? 2 : 1)
            if tall, let t = e.time { Text(t + " · " + Dur.text(e.dur)).foregroundStyle(Theme.muted) }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Theme.text)
        .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.14)))
        .overlay(alignment: .leading) { Capsule().fill(tint).frame(width: 3).padding(.vertical, 4).padding(.leading, 3) }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
