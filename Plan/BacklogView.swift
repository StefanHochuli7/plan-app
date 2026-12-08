import SwiftUI
import SwiftData

/// The list that replaces Todoist: search, labels, prio, sort, saved views,
/// two folding groups "Auf dem Radar" and "Irgendwann".
struct BacklogView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var tasks: [PlanTask]
    @Query private var views: [SavedView]
    let area: Area
    let select: (Selection) -> Void

    @State private var query = ""
    @AppStorage("bl.prio") private var prio = 0
    @AppStorage("bl.sort") private var sort = "prio"
    @AppStorage("bl.labels") private var labelsRaw = ""
    @AppStorage("bl.radarOpen") private var radarOpen = true
    @AppStorage("bl.laterOpen") private var laterOpen = false
    @State private var naming = false
    @State private var viewName = ""

    static let sorts = [("prio", "Prio"), ("datum", "Datum"), ("neu", "Neueste"), ("az", "A–Z")]

    var chosen: [String] { labelsRaw.split(separator: "\u{1F}").map(String.init) }
    var open: [PlanTask] { tasks.filter { $0.area == area && !$0.done } }
    var allLabels: [String] { Array(Set(open.flatMap(\.labels))).sorted { $0.localizedCompare($1) == .orderedAscending } }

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
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Aufgaben")
            TextField("Suchen", text: $query)
                .textFieldStyle(.plain).font(Theme.small())
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hair))
            HStack(spacing: 8) {
                Picker("Prio", selection: $prio) {
                    Text("Alle Prios").tag(0)
                    ForEach(1...4, id: \.self) { Text("P\($0)").tag($0) }
                }
                Picker("Sortieren", selection: $sort) {
                    ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) }
                }
                Spacer()
                viewsMenu
            }
            .labelsHidden().font(Theme.small()).pickerStyle(.menu)
            if !allLabels.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(allLabels, id: \.self) { l in
                            Pill(text: "@" + l, active: chosen.contains(l), tint: Theme.area(area))
                                .onTapGesture { toggleLabel(l) }
                        }
                    }
                }
            }
            if naming {
                TextField("Name der Ansicht", text: $viewName).textFieldStyle(.roundedBorder).font(Theme.small()).onSubmit(saveView)
            }
            let list = filtered
            group("Auf dem Radar", list.filter { $0.inCircle || $0.repeatRule != nil }, $radarOpen)
            group("Irgendwann", list.filter { !$0.inCircle && $0.repeatRule == nil }, $laterOpen)
        }
    }

    private var viewsMenu: some View {
        Menu {
            ForEach(views.filter { $0.areaRaw == area.rawValue }) { v in
                Button(v.name) { prio = v.prio; sort = v.sort; labelsRaw = v.labels.joined(separator: "\u{1F}") }
            }
            Divider()
            Button("Ansicht speichern …") { naming = true }
            Button("Filter zurücksetzen") { prio = 0; labelsRaw = ""; query = "" }
            if let v = views.first(where: { $0.areaRaw == area.rawValue && $0.labels == chosen && $0.prio == prio }) {
                Button("Ansicht «\(v.name)» löschen", role: .destructive) { ctx.delete(v) }
            }
        } label: { Image(systemName: "line.3.horizontal.decrease").foregroundStyle(Theme.muted) }
        .fixedSize()
    }

    private func toggleLabel(_ l: String) {
        var c = chosen
        if let i = c.firstIndex(of: l) { c.remove(at: i) } else { c.append(l) }
        labelsRaw = c.joined(separator: "\u{1F}")
    }

    private func saveView() {
        let n = viewName.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { ctx.insert(SavedView(name: String(n.prefix(40)), area: area, labels: chosen, prio: prio, sort: sort)) }
        naming = false; viewName = ""
    }

    private func group(_ title: String, _ items: [PlanTask], _ open: Binding<Bool>) -> some View {
        DisclosureGroup(isExpanded: open) {
            VStack(spacing: 0) {
                ForEach(items) { t in
                    TaskRow(task: t, select: select)
                    Divider().overlay(Theme.hair)
                }
                if items.isEmpty { Text("Nichts hier.").font(Theme.small()).foregroundStyle(Theme.muted).padding(.vertical, 6) }
            }
        } label: {
            HStack { Eyebrow(title); Text("\(items.count)").font(Theme.tiny()).foregroundStyle(Theme.muted) }
        }
    }
}

struct TaskRow: View {
    @Environment(\.modelContext) private var ctx
    let task: PlanTask
    let select: (Selection) -> Void

    var meta: String {
        var m: [String] = []
        if let d = task.due { m.append(Day.text(d) + (task.dueTime.map { " " + $0 } ?? "")) }
        if task.repeatRule != nil { m.append("↻ " + Repeats.text(task.repeatRule)) }
        if let l = task.latest { m.append("spätestens " + Day.text(l)) }
        if let e = task.estimate { m.append("~" + Dur.text(e)) }
        m += task.labels.map { "@" + $0 }
        return m.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CheckRing(done: task.done, prio: task.prio)
                .onTapGesture { Actions.toggle(task, in: ctx) }
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(Theme.small()).foregroundStyle(task.done ? Theme.muted : Theme.text)
                    .strikethrough(task.done, color: Theme.muted)
                if !meta.isEmpty { Text(meta).font(Theme.tiny()).foregroundStyle(Theme.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { select(.task(task.uid)) }
            if !task.done && task.repeatRule == nil {
                Button { Actions.setRadar(task, !task.inCircle) } label: {
                    Circle()
                        .fill(task.inCircle ? Theme.area(task.area) : .clear)
                        .overlay(Circle().strokeBorder(Theme.area(task.area).opacity(0.5), lineWidth: 1))
                        .frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.inCircle ? "Aus dem Kreis nehmen" : "In den Kreis holen")
            }
        }
        .padding(.vertical, 7)
    }
}

/// Folding list of what was done in the last 14 days.
struct DoneList: View {
    @Query(filter: #Predicate<PlanTask> { $0.done }) private var done: [PlanTask]
    let area: Area
    let select: (Selection) -> Void
    @AppStorage("doneOpen") private var open = false

    var body: some View {
        let items = done.filter { $0.area == area }.sorted { ($0.doneOn ?? "") > ($1.doneOn ?? "") }
        DisclosureGroup(isExpanded: $open) {
            VStack(spacing: 0) {
                ForEach(items) { TaskRow(task: $0, select: select) }
            }
        } label: { HStack { Eyebrow("Erledigt"); Text("\(items.count)").font(Theme.tiny()).foregroundStyle(Theme.muted) } }
    }
}

/// "Zeit": tracked time per task for today, this week, this month.
struct TimeSummary: View {
    @Query private var entries: [TimeEntry]
    let area: Area
    @AppStorage("timeOpen") private var open = false
    @State private var range = 0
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
        let byTask = Dictionary(grouping: list, by: \.taskUID).map { Row(id: $0.key, title: $0.value.first?.title ?? "", min: $0.value.reduce(0) { $0 + $1.minutes }) }.sorted { $0.min > $1.min }
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 6) {
                Picker("", selection: $range) { Text("Heute").tag(0); Text("Woche").tag(1); Text("Monat").tag(2) }
                    .pickerStyle(.segmented).labelsHidden()
                ForEach(byTask) { e in
                    HStack { Text(e.title).lineLimit(1); Spacer(); Text(Dur.text(e.min)).monospacedDigit() }.font(Theme.small())
                }
                HStack { Text("Total").foregroundStyle(Theme.muted); Spacer(); Text(Dur.text(list.reduce(0) { $0 + $1.minutes })).monospacedDigit() }.font(Theme.small())
            }
        } label: { Eyebrow("Zeit") }
    }
}
