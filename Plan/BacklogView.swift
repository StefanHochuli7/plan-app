import SwiftUI
import SwiftData

/// The task list that replaces Todoist: a native list with search, filter menu,
/// swipe actions, one colour band per orbit, then "Irgendwann". Entries can be dragged within and between bands.
struct TaskListView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var tasks: [PlanTask]
    @Query private var views: [SavedView]
    let area: Area
    let select: (Selection) -> Void

    @State private var query = ""
    @AppStorage("bl.prio") private var prio = 0
    @AppStorage("bl.sort") private var sort = "prio"
    @AppStorage("bl.labels") private var labelsRaw = ""
    @State private var naming = false
    @State private var moved = 0
    @State private var refused = 0
    @State private var viewName = ""

    static let sorts = [("prio", "Priorität"), ("datum", "Datum"), ("neu", "Neueste zuerst"), ("az", "Titel")]

    var chosen: [String] { labelsRaw.split(separator: "\u{1F}").map(String.init) }
    var open: [PlanTask] { tasks.filter { $0.area == area && !$0.done } }
    var allLabels: [String] { Array(Set(open.flatMap(\.labels))).sorted { $0.localizedCompare($1) == .orderedAscending } }
    var filtering: Bool { prio != 0 || !chosen.isEmpty }

    var filtered: [PlanTask] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return open.filter { t in
            (prio == 0 || t.prio == prio)
            && chosen.allSatisfy { t.labels.contains($0) }
            && (q.isEmpty || t.title.lowercased().contains(q) || t.body.lowercased().contains(q) || t.labels.contains { $0.lowercased().contains(q) })
        }
        .sorted(by: order)
    }

    func order(_ a: PlanTask, _ b: PlanTask) -> Bool {
        switch sort {
        case "datum":
            let da = (a.due ?? "9999") + (a.dueTime ?? "99"), db = (b.due ?? "9999") + (b.dueTime ?? "99")
            return da == db ? a.prio < b.prio : da < db
        case "neu": return a.created > b.created
        case "az": return a.title.localizedCompare(b.title) == .orderedAscending
        default:
            if a.prio != b.prio { return a.prio < b.prio }
            return (a.due ?? "9999") < (b.due ?? "9999")
        }
    }

    var body: some View {
        let list = filtered
        let radar = list.filter { $0.inCircle || $0.repeatRule != nil }
        let later = list.filter { !$0.inCircle && $0.repeatRule == nil }
        List {
            if filtering {
                Section {
                    HStack {
                        Label(filterText, systemImage: "line.3.horizontal.decrease.circle.fill")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Zurücksetzen") { prio = 0; labelsRaw = "" }
                    }
                    .font(.subheadline)
                }
            }
            let rows = listRows(radar: radar, later: later)
            Section {
                ForEach(rows) { row in rowView(row) }
                    .onMove { from, to in move(rows, from: from, to: to) }
                    .environment(\.rowMovable, true)
            }
            .listSectionSeparator(.hidden)
        }
        .sensoryFeedback(.success, trigger: moved)
        .sensoryFeedback(.warning, trigger: refused)
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)   // the thin colour strips that open each band
        .overlay {
            if list.isEmpty {
                if query.isEmpty { ContentUnavailableView("Keine Aufgaben", systemImage: "checklist", description: Text("Mit + legst du eine neue an.")) }
                else { ContentUnavailableView.search(text: query) }
            }
        }
        .searchable(text: $query, prompt: "Aufgaben durchsuchen")
        .navigationTitle("Aufgaben")
        .toolbar {
            ToolbarItem(placement: .automatic) { filterMenu }
        }
        .alert("Ansicht speichern", isPresented: $naming) {
            TextField("Name", text: $viewName)
            Button("Abbrechen", role: .cancel) { viewName = "" }
            Button("Sichern", action: saveView)
        } message: { Text("Speichert Priorität, Labels und Sortierung.") }
    }

    // MARK: bands and moving (Stefan, 9.12.2026)

    /// One flat list so entries can be dragged across bands: a thin colour strip opens each band
    /// (also when it is empty, so one can drop into it), then "Irgendwann".
    enum ListRow: Identifiable {
        case band(Int)
        case task(PlanTask, ring: Int?)      // ring nil = Irgendwann
        case later
        var id: String {
            switch self {
            case .band(let r): return "band-\(r)"
            case .task(let t, let r): return t.uid + "-" + (r.map(String.init) ?? "l")   // new id after a band change, so the row redraws in its new colour
            case .later: return "later"
            }
        }
    }

    func listRows(radar: [PlanTask], later: [PlanTask]) -> [ListRow] {
        let rings = Dictionary(radarItems(tasks: radar, appts: [], area: area, now: .now).map { ($0.id, $0.ring) },
                               uniquingKeysWith: { a, _ in a })
        var rows: [ListRow] = []
        for r in 0..<4 {
            let part = radar.filter { (rings[$0.uid] ?? 3) == r }.sorted { a, b in
                if a.order != b.order { return a.order < b.order }
                return r == 3 ? a.created > b.created : order(a, b)    // outermost: newest first
            }
            rows.append(.band(r))
            rows += part.map { .task($0, ring: r) }
        }
        rows.append(.later)
        rows += later.sorted { a, b in a.order != b.order ? a.order < b.order : order(a, b) }.map { .task($0, ring: nil) }
        return rows
    }

    @ViewBuilder func rowView(_ row: ListRow) -> some View {
        switch row {
        case .band(let r):
            Color.clear.frame(height: 6)
                .listRowBackground(OrbitTint.pure[r])
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())
                .moveDisabled(true)
                .accessibilityHidden(true)
        case .task(let t, let r?):
            TaskRow(task: t, select: select)
                .environment(\.bandInk, OrbitTint.ink[r])
                .listRowBackground(OrbitTint.pure[r])
                .listRowSeparatorTint(OrbitTint.ink[r].opacity(0.22))
                .accessibilityHint(Theme.ringName[r])
        case .task(let t, nil):
            TaskRow(task: t, select: select)
        case .later:
            Label("Irgendwann", systemImage: "tray")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 14)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
        }
    }

    /// Dropped: the band is the one of the row above. Dated tasks keep their band (as in the orbit)
    /// but can be reordered inside it. The new order is written for the whole target band.
    func move(_ rows: [ListRow], from: IndexSet, to: Int) {
        guard let i = from.first, case .task(let t, let oldRing) = rows[i] else { return }
        var next = rows
        next.move(fromOffsets: from, toOffset: to)
        guard let j = next.firstIndex(where: { if case .task(let x, _) = $0 { return x === t } else { return false } }) else { return }
        var target: Int? = 0
        if j > 0 {
            switch next[j - 1] {
            case .band(let r): target = r
            case .later: target = nil
            case .task(_, let r): target = r
            }
        }
        if target != oldRing {
            if target == nil {
                guard t.repeatRule == nil else { refused += 1; return }
                Actions.setRadar(t, false)
            } else if oldRing == nil {
                Actions.setRadar(t, true)
                if t.due == nil { moveToRing(t.uid, ring: target!, tasks: tasks) }
            } else {
                guard t.due == nil else { refused += 1; return }     // dated tasks move by themselves
                moveToRing(t.uid, ring: target!, tasks: tasks)
            }
        }
        // renumber the target band in its new order
        var n = 0.0
        var inBand = false
        for row in next {
            switch row {
            case .band(let r): inBand = (r == target)
            case .later: inBand = (target == nil)
            case .task(let x, _):
                if inBand { x.order = n; n += 1 }
            }
        }
        try? ctx.save()
        moved += 1
    }

    private var filterText: String {
        var p: [String] = []
        if prio != 0 { p.append("Priorität \(prio)") }
        p += chosen.map { "@" + $0 }
        return p.joined(separator: ", ")
    }

    private var filterMenu: some View {
        Menu {
            Picker("Sortieren nach", selection: $sort) {
                ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) }
            }
            Picker("Priorität", selection: $prio) {
                Text("Alle Prioritäten").tag(0)
                ForEach(1...4, id: \.self) { Text("Priorität \($0)").tag($0) }
            }
            if !allLabels.isEmpty {
                Menu("Labels") {
                    ForEach(allLabels, id: \.self) { l in
                        Toggle("@" + l, isOn: Binding(get: { chosen.contains(l) }, set: { _ in toggleLabel(l) }))
                    }
                }
            }
            let mine = views.filter { $0.areaRaw == area.rawValue }
            if !mine.isEmpty {
                Section("Gespeicherte Ansichten") {
                    ForEach(mine) { v in
                        Button(v.name) { prio = v.prio; sort = v.sort; labelsRaw = v.labels.joined(separator: "\u{1F}") }
                    }
                }
            }
            Section {
                Button("Ansicht speichern …") { naming = true }
                if filtering { Button("Filter zurücksetzen") { prio = 0; labelsRaw = "" } }
                if let v = mine.first(where: { $0.labels == chosen && $0.prio == prio }) {
                    Button("Ansicht «\(v.name)» löschen", role: .destructive) { ctx.delete(v) }
                }
            }
        } label: {
            Label("Filtern und sortieren", systemImage: filtering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
    }

    private func toggleLabel(_ l: String) {
        var c = chosen
        if let i = c.firstIndex(of: l) { c.remove(at: i) } else { c.append(l) }
        labelsRaw = c.joined(separator: "\u{1F}")
    }

    private func saveView() {
        let n = viewName.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { ctx.insert(SavedView(name: String(n.prefix(40)), area: area, labels: chosen, prio: prio, sort: sort)) }
        viewName = ""
    }
}

/// One task, like a row in Apple's Reminders: round check, title, quiet details below.
struct TaskRow: View {
    @Environment(\.modelContext) private var ctx
    /// set on an orbit band: all text and marks in this one colour
    @Environment(\.bandInk) private var band
    /// set in the task list: hold and drag moves the row, so no context menu there
    @Environment(\.rowMovable) private var movable
    let task: PlanTask
    let select: (Selection) -> Void

    var meta: String {
        var m: [String] = []
        if let d = task.due { m.append(Day.text(d) + (task.dueTime.map { ", " + $0 } ?? "")) }
        if task.repeatRule != nil { m.append(Repeats.text(task.repeatRule)) }
        if let l = task.latest { m.append("spätestens " + Day.text(l)) }
        if let e = task.estimate { m.append(Dur.text(e)) }
        return m.joined(separator: " · ")
    }

    var late: Bool { !task.done && (task.due.map { $0 < Day.today() } ?? false) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { withAnimation { Actions.toggle(task, in: ctx) } } label: {
                Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(band.map { AnyShapeStyle($0) } ?? AnyShapeStyle(task.done ? Theme.area(task.area) : (task.prio < 4 ? Theme.prio(task.prio) : Color.secondary)))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.done ? "Wieder öffnen" : "Erledigt")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if task.prio < 4 {
                        Text(String(repeating: "!", count: 4 - task.prio)).fontWeight(.bold).foregroundStyle(band ?? Theme.prio(task.prio))
                    }
                    Text(task.title)
                        .foregroundStyle(band.map { AnyShapeStyle($0) } ?? AnyShapeStyle(task.done ? .secondary : .primary))
                }
                if !meta.isEmpty {
                    Text(meta).font(.subheadline)
                        .fontWeight(band != nil && late ? .semibold : nil)
                        .foregroundStyle(band.map { AnyShapeStyle($0.opacity(0.78)) } ?? AnyShapeStyle(late ? Theme.ember : .secondary))
                }
                if !task.labels.isEmpty {
                    Text(task.labels.map { "@" + $0 }.joined(separator: " ")).font(.subheadline).foregroundStyle(band?.opacity(0.78) ?? Theme.area(task.area))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { select(.task(task.uid)) }

            if task.timerStart != nil {
                Image(systemName: "stopwatch").foregroundStyle(band ?? Theme.ember)
            }
            if !task.done && task.inCircle && task.repeatRule == nil {
                Image(systemName: "circle.circle.fill").font(.footnote).foregroundStyle((band ?? Theme.area(task.area)).opacity(0.6))
                    .accessibilityLabel("Im Kreis")
            }
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { Actions.toggle(task, in: ctx) } label: {
                Label(task.done ? "Öffnen" : "Erledigt", systemImage: task.done ? "arrow.uturn.backward" : "checkmark")
            }
            .tint(.green)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { Actions.delete(task, in: ctx) } label: { Label("Löschen", systemImage: "trash") }
            if !task.done && task.repeatRule == nil {
                Button { Actions.setRadar(task, !task.inCircle) } label: {
                    Label(task.inCircle ? "Irgendwann" : "In den Kreis", systemImage: task.inCircle ? "tray" : "circle.circle")
                }
                .tint(Theme.berry)
            }
        }
        #if os(iOS)
        .contextMenu(movable ? nil : ContextMenu { menu })   // in the task list on iOS, holding starts the drag instead
        #else
        .contextMenu { menu }                                 // Mac: right click; dragging is separate
        #endif
    }

    @ViewBuilder private var menu: some View {
            Button(task.done ? "Wieder öffnen" : "Erledigt") { Actions.toggle(task, in: ctx) }
            if !task.done && task.repeatRule == nil {
                Button(task.inCircle ? "Nach Irgendwann" : "In den Kreis holen") { Actions.setRadar(task, !task.inCircle) }
            }
            Menu("Verschieben") {
                ForEach(Actions.Postpone.allCases) { p in
                    if p != .skip || task.repeatRule != nil { Button(p.rawValue) { Actions.postpone(task, p, in: ctx) } }
                }
            }
            Button("Nach \(task.area.other.title)") { Actions.move(task) }
            Divider()
            Button("Löschen", role: .destructive) { Actions.delete(task, in: ctx) }
    }
}

/// What was done, grouped by day.
struct DoneListView: View {
    @Query(filter: #Predicate<PlanTask> { $0.done }) private var done: [PlanTask]
    let area: Area
    let select: (Selection) -> Void

    var body: some View {
        let items = done.filter { $0.area == area }
        let days = Dictionary(grouping: items, by: { $0.doneOn ?? "" }).sorted { $0.key > $1.key }
        List {
            ForEach(days, id: \.key) { day, list in
                Section(day.isEmpty ? "Ohne Datum" : Day.longText(day)) {
                    ForEach(list) { TaskRow(task: $0, select: select) }
                }
            }
        }
        .overlay {
            if items.isEmpty { ContentUnavailableView("Noch nichts erledigt", systemImage: "checkmark.circle") }
        }
        .navigationTitle("Erledigt")
    }
}

/// "Zeit": tracked time per task for today, this week, this month.
struct TimeView: View {
    @Query private var entries: [TimeEntry]
    let area: Area
    @AppStorage("timeRange") private var range = 0
    struct Row: Identifiable { let id: String; let title: String; let min: Int }

    var body: some View {
        let t = Day.today()
        let from: String = {
            switch range {
            case 1: var d = t; while Day.isoWeekday(d) != 1 { d = Day.add(d, -1) }; return d
            case 2: return String(t.prefix(8)) + "01"
            default: return t
            }
        }()
        let list = entries.filter { $0.areaRaw == area.rawValue && $0.day >= from && $0.day <= t }
        let byTask = Dictionary(grouping: list, by: \.taskUID)
            .map { Row(id: $0.key, title: $0.value.first?.title ?? "", min: $0.value.reduce(0) { $0 + $1.minutes }) }
            .sorted { $0.min > $1.min }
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
                LabeledContent("Total") { Text(Dur.text(total)).monospacedDigit().fontWeight(.semibold) }
            }
            Section("Nach Aufgabe") {
                ForEach(byTask) { e in
                    LabeledContent(e.title) { Text(Dur.text(e.min)).monospacedDigit() }
                }
                if byTask.isEmpty { Text("Keine Zeit erfasst.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Zeit")
    }
}

/// The colours of the orbits (OrbitView) for the task list: each orbit is a full band of its colour.
enum OrbitTint {
    /// the strong orbit colours, as in the orbit view
    static let pure: [Color] = [Theme.sun, Theme.ember, Theme.berry, Color(hex: 0x9AA3BD)]
    /// text on the band: ink on sun, ember and grey-blue, paper on berry
    static let ink: [Color] = [Theme.ink, Theme.ink, Theme.paper, Theme.ink]
}

private struct BandInkKey: EnvironmentKey { static let defaultValue: Color? = nil }
private struct RowMovableKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var rowMovable: Bool {
        get { self[RowMovableKey.self] }
        set { self[RowMovableKey.self] = newValue }
    }
    var bandInk: Color? {
        get { self[BandInkKey.self] }
        set { self[BandInkKey.self] = newValue }
    }
}

/// Four orbit colour dots to choose an orbit, without names (Stefan, 9.12.2026).
struct OrbitDots: View {
    let selected: Int?
    var disabled = false
    var size: CGFloat = 22
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: size * 0.6) {
            ForEach(0..<4, id: \.self) { r in
                Button { pick(r) } label: {
                    Circle().fill(OrbitTint.pure[r])
                        .frame(width: size, height: size)
                        .padding(4)
                        .overlay(Circle().strokeBorder(OrbitTint.pure[r], lineWidth: selected == r ? 2.5 : 0))
                        .shadow(color: selected == r ? OrbitTint.pure[r].opacity(0.7) : .clear, radius: 5)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Theme.ringName[r])
                .accessibilityAddTraits(selected == r ? .isSelected : [])
            }
        }
        .opacity(disabled ? 0.35 : 1)
        .disabled(disabled)
        .animation(.snappy, value: selected)
    }
}

extension Actions {
    /// Puts an undated task on an orbit (keeps its angle) and on top of that band in the list.
    @MainActor static func place(_ t: PlanTask, ring: Int, in ctx: ModelContext) {
        guard t.due == nil else { return }
        t.inCircle = true
        let x = t.posX ?? cos(radarAngle(t.uid)) * 0.87, y = t.posY ?? sin(radarAngle(t.uid)) * 0.87
        let a = atan2(y, x)
        let mid = [0.13, 0.385, 0.635, 0.87][max(0, min(3, ring))]
        t.posX = cos(a) * mid; t.posY = sin(a) * mid
        let first = (try? ctx.fetch(FetchDescriptor<PlanTask>(sortBy: [SortDescriptor(\.order)])))?.first?.order ?? 0
        t.order = min(0, first) - 1
    }
}
