import SwiftUI
import SwiftData

enum Selection: Identifiable, Equatable {
    case task(String), appointment(String)
    var id: String { switch self { case .task(let u): return "t" + u; case .appointment(let u): return "a" + u } }
}

/// Default area like the web version: weekdays 7–18 Arbeit, else Privat.
func defaultArea() -> Area {
    let c = Day.cal.dateComponents([.weekday, .hour], from: Date())
    let wd = c.weekday ?? 1, hr = c.hour ?? 12
    return (2...6).contains(wd) && (7..<18).contains(hr) ? .arbeit : .privat
}

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var phase
    @AppStorage("area") private var areaRaw = defaultArea().rawValue
    @State private var selection: Selection?

    var area: Area { Area(rawValue: areaRaw) ?? .arbeit }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 900
            Group {
                if wide { desktop(geo.size) } else { phone(geo.size) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.paper.ignoresSafeArea())
        }
        .foregroundStyle(Theme.text)
        .tint(Theme.ink)
        .sheet(item: $selection) { sel in
            switch sel {
            case .task(let uid): TaskDetailView(uid: uid, close: { selection = nil })
            case .appointment(let uid): AppointmentDetailView(uid: uid, close: { selection = nil })
            }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Actions.tidy(in: ctx); Notifications.reschedule(ctx) }
        }
        .onAppear { Actions.tidy(in: ctx); Notifications.reschedule(ctx) }
    }

    private var areaSwitch: some View {
        Picker("Bereich", selection: $areaRaw) {
            ForEach(Area.allCases) { Text($0.title).tag($0.rawValue) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: 220)
    }

    /// Mac and large iPad: circle left, almost full height; schedule and helper column on the right.
    private func desktop(_ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 24) {
            CircleView(area: area, select: { selection = $0 })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            if size.width >= 1280 {
                ScheduleView(area: area, select: { selection = $0 })
                    .frame(width: 230)
                    .padding(.vertical, 24)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    areaSwitch
                    helpers
                }
                .padding(.vertical, 24)
            }
            .frame(width: 310)
            .padding(.trailing, 20)
        }
    }

    /// iPhone: one column, circle first and as large as possible.
    private func phone(_ size: CGSize) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack { Spacer(); areaSwitch; Spacer() }
                CircleView(area: area, select: { selection = $0 })
                    .frame(width: size.width - 24, height: size.width - 24)
                helpers
                ScheduleView(area: area, select: { selection = $0 })
                    .frame(height: 520)
            }
            .padding(12)
        }
    }

    @ViewBuilder private var helpers: some View {
        QuickEntry(area: area, select: { selection = $0 })
        RunningTimer(select: { selection = $0 })
        BacklogView(area: area, select: { selection = $0 })
        DoneList(area: area, select: { selection = $0 })
        TimeSummary(area: area)
        ImportButton()
    }
}

/// Entry field with Todoist-like quick syntax, plus a small appointment form.
struct QuickEntry: View {
    @Environment(\.modelContext) private var ctx
    let area: Area
    let select: (Selection) -> Void
    @State private var text = ""
    @State private var apptTitle = ""
    @State private var apptDate = Date()
    @State private var apptTime = Date()
    @State private var apptHasTime = true
    @State private var showAppt = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Was geht dir durch den Kopf?", text: $text)
                .textFieldStyle(.plain)
                .font(Theme.body())
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hair))
                .onSubmit(add)
                .submitLabel(.done)
            Text(note ?? "z.B. Bericht @büro p1 ~45 morgen 14:00 · bis 12.12. · montags")
                .font(Theme.tiny()).foregroundStyle(Theme.muted)
            DisclosureGroup(isExpanded: $showAppt) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Neuer Termin", text: $apptTitle).textFieldStyle(.roundedBorder)
                    HStack {
                        DatePicker("", selection: $apptDate, displayedComponents: .date).labelsHidden()
                        Toggle("Zeit", isOn: $apptHasTime).toggleStyle(.button).font(Theme.tiny())
                        if apptHasTime { DatePicker("", selection: $apptTime, displayedComponents: .hourAndMinute).labelsHidden() }
                    }
                    Button("Termin eintragen", action: addAppt).disabled(apptTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.top, 6)
            } label: { Eyebrow("Termin") }
        }
    }

    private func add() {
        let t = Actions.addTask(text, area: area, in: ctx)
        text = ""
        note = t.map { "«\($0.title)» liegt jetzt auf dem Radar." }
    }

    private func addAppt() {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        Actions.addAppointment(title: String(apptTitle.prefix(200)), day: Day.key(apptDate), time: apptHasTime ? f.string(from: apptTime) : nil, area: area, in: ctx)
        apptTitle = ""
    }
}

/// Strip that shows the running stopwatch.
struct RunningTimer: View {
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<PlanTask> { $0.timerStart != nil }) private var running: [PlanTask]
    let select: (Selection) -> Void

    var body: some View {
        if let t = running.first, let start = t.timerStart {
            TimelineView(.periodic(from: .now, by: 30)) { tl in
                HStack(spacing: 10) {
                    Circle().fill(Theme.ember).frame(width: 7, height: 7)
                    Button(t.title) { select(.task(t.uid)) }.buttonStyle(.plain).lineLimit(1)
                    Spacer()
                    Text(Dur.clock(tl.date.timeIntervalSince(start))).monospacedDigit().font(Theme.small())
                    Button("Stopp") { Actions.stopTimer(t, in: ctx) }.buttonStyle(.plain).font(Theme.small()).foregroundStyle(Theme.ember)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.ember.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ember.opacity(0.3)))
            }
        }
    }
}
