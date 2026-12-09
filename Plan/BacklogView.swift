import SwiftUI
import SwiftData

/// The task list that replaces Todoist: a native list with search, filter menu,
/// swipe actions, one section per orbit (Jetzt, Heute, Woche, Später, in the orbit colours) and "Irgendwann".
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
            let rings = Dictionary(radarItems(tasks: radar, appts: [], area: area, now: .now).map { ($0.id, $0.ring) },
                                   uniquingKeysWith: { a, _ in a })
            ForEach(0..<4, id: \.self) { r in
                // outermost section: newest first, whatever the sort (Stefan, 9.12.2026)
                let part = r == 3 ? radar.filter { (rings[$0.uid] ?? 3) == 3 }.sorted { $0.created > $1.created }
                                  : radar.filter { (rings[$0.uid] ?? 3) == r }
                if !part.isEmpty {
                    Section {
                        ForEach(part) {
                            TaskRow(task: $0, select: select)
                                .listRowBackground(OrbitTint.row(r))
                        }
                    } header: {
                        OrbitTint.header(r, count: part.count)
                    }
                }
            }
            Section {
                ForEach(later) { TaskRow(task: $0, select: select) }
            } header: {
                Label("Irgendwann", systemImage: "tray")
            }
        }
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
                    .foregroundStyle(task.done ? Theme.area(task.area) : (task.prio < 4 ? Theme.prio(task.prio) : Color.secondary))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(task.done ? "Wieder öffnen" : "Erledigt")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if task.prio < 4 {
                        Text(String(repeating: "!", count: 4 - task.prio)).fontWeight(.semibold).foregroundStyle(Theme.prio(task.prio))
                    }
                    Text(task.title)
                        .foregroundStyle(task.done ? .secondary : .primary)
                }
                if !meta.isEmpty {
                    Text(meta).font(.subheadline).foregroundStyle(late ? Theme.ember : .secondary)
                }
                if !task.labels.isEmpty {
                    Text(task.labels.map { "@" + $0 }.joined(separator: " ")).font(.subheadline).foregroundStyle(Theme.area(task.area))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { select(.task(task.uid)) }

            if task.timerStart != nil {
                Image(systemName: "stopwatch").foregroundStyle(Theme.ember)
            }
            if !task.done && task.inCircle && task.repeatRule == nil {
                Image(systemName: "circle.circle.fill").font(.footnote).foregroundStyle(Theme.area(task.area).opacity(0.6))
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
        .contextMenu {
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

/// The colours of the orbits (OrbitView) for the task list: a planet dot and title per section,
/// a faint veil of the orbit colour behind its rows. Text colours are darkened in light mode,
/// so sun yellow is never text on a light ground.
enum OrbitTint {
    static let names = ["Jetzt", "Heute", "Diese Woche", "Später"]
    /// the pure orbit colours, as in the orbit view
    static let pure: [Color] = [Theme.sun, Theme.ember, Theme.berry, Color(hex: 0x9AA3BD)]
    /// readable as text: light mode / dark mode
    static let text: [Color] = [Color(light: 0x8A6400, dark: 0xFFC93C), Color(light: 0xB8521F, dark: 0xF0915E),
                                Color(light: 0x8E3B66, dark: 0xDE9DBE), Color(light: 0x56607E, dark: 0xB4BCD3)]

    static func header(_ r: Int, count: Int) -> some View {
        HStack(spacing: 7) {
            Circle().fill(pure[r])
                .frame(width: 9, height: 9)
                .shadow(color: pure[r].opacity(0.6), radius: r == 0 ? 3 : 0)
            Text("\(count)").foregroundStyle(text[r]).monospacedDigit()   // no ring names on screen (Stefan, 9.12.2026)
        }
        .font(.subheadline.weight(.semibold))
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(names[r]), \(count) Aufgaben")
    }

    static func row(_ r: Int) -> some View {
        ZStack {
            #if os(iOS)
            Color(uiColor: .secondarySystemGroupedBackground)
            #else
            Color(nsColor: .controlBackgroundColor)
            #endif
            pure[r].opacity(r == 0 ? 0.14 : 0.11)
        }
    }
}
