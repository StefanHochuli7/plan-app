import SwiftUI
import SwiftData

enum Selection: Identifiable, Equatable, Hashable {
    case task(String), appointment(String)
    var id: String { switch self { case .task(let u): return "t" + u; case .appointment(let u): return "a" + u } }
}

/// Default area like the web version: weekdays 7–18 Arbeit, else Privat.
func defaultArea() -> Area {
    let c = Day.cal.dateComponents([.weekday, .hour], from: Date())
    let wd = c.weekday ?? 1, hr = c.hour ?? 12
    return (2...6).contains(wd) && (7..<18).contains(hr) ? .arbeit : .privat
}

/// The places of the app. Mac and iPad: sidebar. iPhone: tabs.
enum Pane: String, CaseIterable, Identifiable, Hashable {
    case kreis, heute, aufgaben, erledigt, zeit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .kreis: return "Kreis"
        case .heute: return "Heute"
        case .aufgaben: return "Aufgaben"
        case .erledigt: return "Erledigt"
        case .zeit: return "Zeit"
        }
    }
    var symbol: String {
        switch self {
        case .kreis: return "circle.circle"
        case .heute: return "calendar.day.timeline.left"
        case .aufgaben: return "checklist"
        case .erledigt: return "checkmark.circle"
        case .zeit: return "stopwatch"
        }
    }
}

extension Area {
    var symbol: String { self == .arbeit ? "briefcase" : "house" }
}

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var phase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @AppStorage("area") private var areaRaw = defaultArea().rawValue
    @AppStorage("pane") private var paneRaw = Pane.kreis.rawValue
    @State private var selection: Selection?
    @State private var adding = false
    @State private var importing = false

    var area: Area { Area(rawValue: areaRaw) ?? .arbeit }

    private var compact: Bool {
        #if os(iOS)
        return sizeClass == .compact
        #else
        return false
        #endif
    }

    var body: some View {
        Group {
            if compact { tabs } else { split }
        }
        .tint(Theme.area(area))
        // «… erledigt · Rückgängig» after marking done (above the tab bar and the orbit's input field)
        .overlay(alignment: .bottom) { UndoDoneToast(tint: Theme.area(area)).padding(.bottom, compact ? 150 : 24) }
        .sheet(isPresented: $adding) { NewEntrySheet(area: area) }
        .modifier(ImportSheet(isPresented: $importing))
        .onChange(of: phase) { _, p in
            if p == .active { Actions.tidy(in: ctx); Notifications.reschedule(ctx); FocusActivity.refresh(ctx) }
        }
        .onAppear { Actions.tidy(in: ctx); Notifications.reschedule(ctx); FocusActivity.refresh(ctx); FocusActivity.check(ctx) }
    }

    // MARK: Mac and iPad

    private var split: some View {
        NavigationSplitView {
            List(selection: Binding<Pane?>(get: { Pane(rawValue: paneRaw) }, set: { if let p = $0 { paneRaw = p.rawValue } })) {
                Section {
                    ForEach(Pane.allCases) { p in
                        Label(p.title, systemImage: p.symbol).tag(p)
                    }
                }
            }
            .navigationTitle("Plan")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            NavigationStack {
                paneView(Pane(rawValue: paneRaw) ?? .kreis)
                    .toolbar { toolbar(area: paneRaw != Pane.kreis.rawValue) }
                    .inspector(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
                        detail
                            .inspectorColumnWidth(min: 320, ideal: 380, max: 520)
                    }
            }
        }
    }

    // MARK: iPhone

    private var tabs: some View {
        TabView(selection: $paneRaw) {
            ForEach(Pane.allCases) { p in
                NavigationStack {
                    // Orbit brings its own header (area and date)
                    if p == .kreis { paneView(p) } else { paneView(p).toolbar { toolbar(area: true) } }
                }
                .tabItem { Label(p.title, systemImage: p.symbol) }
                .tag(p.rawValue)
            }
        }
        .sheet(item: $selection) { sel in
            detailView(sel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: shared

    @ViewBuilder private func paneView(_ p: Pane) -> some View {
        let select: (Selection) -> Void = { selection = $0 }
        switch p {
        case .kreis: CirclePane(area: area, select: select)
        case .heute: ScheduleView(area: area, select: select).navigationTitle("Heute")
        case .aufgaben: TaskListView(area: area, select: select)
        case .erledigt: DoneListView(area: area, select: select)
        case .zeit: TimeView(area: area)
        }
    }

    private var detail: some View { detailView(selection) }

    /// The sheet gets its item directly, so it never shows an empty state while opening.
    @ViewBuilder private func detailView(_ sel: Selection?) -> some View {
        switch sel {
        case .task(let uid): TaskDetailView(uid: uid, close: { selection = nil })
        case .appointment(let uid): AppointmentDetailView(uid: uid, close: { selection = nil })
        case nil: ContentUnavailableView("Nichts ausgewählt", systemImage: "circle.dashed")
        }
    }

    /// `area`: the area picker; the orbit has its own (the header capsule)
    @ToolbarContentBuilder private func toolbar(area showArea: Bool) -> some ToolbarContent {
        if showArea {
        ToolbarItem(placement: .principal) {
            Picker("Bereich", selection: $areaRaw) {
                ForEach(Area.allCases) { a in
                    Label(a.title, systemImage: a.symbol).labelStyle(.titleOnly).tag(a.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
        }
        ToolbarItem(placement: .primaryAction) {
            Button { adding = true } label: { Label("Neu", systemImage: "plus") }
                .keyboardShortcut("n")
                .help("Neue Aufgabe oder neuer Termin")
        }
        ToolbarItem(placement: .secondaryAction) {
            Button { importing = true } label: { Label("Daten aus Plan (Web) übernehmen …", systemImage: "square.and.arrow.down") }
        }
    }
}

/// New task (with quick syntax) or new appointment, as a native form.
struct NewEntrySheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let area: Area
    @State private var kind = 0
    @State private var text = ""
    @State private var apptDate = Date()
    @State private var apptTime = Date()
    @State private var apptHasTime = true
    @FocusState private var focused: Bool

    var canAdd: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Art", selection: $kind) {
                    Text("Aufgabe").tag(0)
                    Text("Termin").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.clear)

                if kind == 0 {
                    Section {
                        TextField("Aufgabe", text: $text, prompt: Text("Was geht dir durch den Kopf?"), axis: .vertical)
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.leading)
                            .focused($focused)
                            .onSubmit(add)
                    } footer: {
                        Text("Kürzel: @label  p1  ~45  morgen 14:00  bis 12.12.  montags")
                    }
                } else {
                    Section {
                        TextField("Titel", text: $text, prompt: Text("Titel"))
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.leading)
                            .focused($focused)
                        DatePicker("Datum", selection: $apptDate, displayedComponents: .date)
                        Toggle("Uhrzeit", isOn: $apptHasTime)
                        if apptHasTime { DatePicker("Beginn", selection: $apptTime, displayedComponents: .hourAndMinute) }
                    }
                }
                Section {
                    LabeledContent("Bereich") { Label(area.title, systemImage: area.symbol) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(kind == 0 ? "Neue Aufgabe" : "Neuer Termin")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Hinzufügen", action: add).disabled(!canAdd) }
            }
            .onAppear { focused = true }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 300)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }

    private func add() {
        guard canAdd else { return }
        if kind == 0 {
            Actions.addTask(text, area: area, in: ctx)
        } else {
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            Actions.addAppointment(title: String(text.prefix(200)), day: Day.key(apptDate), time: apptHasTime ? f.string(from: apptTime) : nil, area: area, in: ctx)
        }
        dismiss()
    }
}

/// Bar with the running stopwatch, on a material like Apple's mini players.
struct RunningTimer: View {
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<PlanTask> { $0.timerStart != nil }) private var running: [PlanTask]
    let select: (Selection) -> Void

    var body: some View {
        if let t = running.first, let start = Actions.focusSince(t, in: ctx) {
            TimelineView(.periodic(from: .now, by: 30)) { tl in
                HStack(spacing: 12) {
                    Image(systemName: "stopwatch").foregroundStyle(Theme.ember)
                    Button { select(.task(t.uid)) } label: {
                        Text(t.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    Text(Dur.clock(tl.date.timeIntervalSince(start))).monospacedDigit().foregroundStyle(.secondary)
                    Button { Actions.stopTimer(t, in: ctx) } label: { Image(systemName: "stop.circle.fill").font(.title2) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.ember)
                        .accessibilityLabel("Stoppuhr anhalten")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .timerBackground()
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
    }
}

extension View {
    /// Liquid Glass like Apple's mini player (iOS 26 / macOS 26), material before.
    @ViewBuilder func timerBackground() -> some View {
        if #available(iOS 26, macOS 26, *) {
            self.glassEffect(.regular, in: .capsule)
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
