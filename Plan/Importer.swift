import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Takes over the data of the web version of Plan (its saved state as JSON:
/// { tasks, appts, log, views }). Items that already exist (same id) are skipped,
/// so importing twice does no harm.
@MainActor
enum Importer {
    struct Result { var tasks = 0, appts = 0, entries = 0, views = 0 }

    static func run(_ data: Data, in ctx: ModelContext) throws -> Result {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // the db document may wrap the state
        let s = (root["tasks"] != nil ? root : (root["data"] as? [String: Any]) ?? root)
        var res = Result()
        let haveT = Set(((try? ctx.fetch(FetchDescriptor<PlanTask>())) ?? []).map(\.uid))
        let haveA = Set(((try? ctx.fetch(FetchDescriptor<Appointment>())) ?? []).map(\.uid))
        let haveE = Set(((try? ctx.fetch(FetchDescriptor<TimeEntry>())) ?? []).map(\.uid))
        let haveV = Set(((try? ctx.fetch(FetchDescriptor<SavedView>())) ?? []).map(\.uid))
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        func str(_ o: [String: Any], _ k: String) -> String? { (o[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        func int(_ o: [String: Any], _ k: String) -> Int? { (o[k] as? NSNumber)?.intValue }
        func area(_ o: [String: Any]) -> Area { str(o, "mode") == "privat" ? .privat : .arbeit }
        func remind(_ o: [String: Any]) -> (Bool, Int) {
            if o.keys.contains("remind") && o["remind"] is NSNull { return (true, 0) }
            return (false, int(o, "remind") ?? 0)
        }

        for o in (s["tasks"] as? [[String: Any]]) ?? [] {
            guard let id = str(o, "id"), let title = o["title"] as? String, !haveT.contains(id) else { continue }
            let t = PlanTask(title: title, area: area(o))
            t.uid = id
            t.body = str(o, "body") ?? ""
            t.done = o["done"] as? Bool ?? false
            t.doneOn = str(o, "doneOn")
            if let c = str(o, "created"), let d = iso.date(from: c) { t.created = d }
            t.inCircle = o["inCircle"] as? Bool ?? true
            if let p = o["pos"] as? [String: Any], let x = (p["x"] as? NSNumber)?.doubleValue, let y = (p["y"] as? NSNumber)?.doubleValue { t.posX = x; t.posY = y }
            t.labels = (o["labels"] as? [String]) ?? []
            t.prio = int(o, "prio").flatMap { (1...4).contains($0) ? $0 : nil } ?? 4
            t.due = str(o, "due"); t.dueTime = str(o, "dueTime"); t.latest = str(o, "latest")
            t.estimate = int(o, "est")
            (t.remindOff, t.remindBefore) = remind(o)
            t.steps = ((o["steps"] as? [[String: Any]]) ?? []).compactMap { s in
                guard let text = (s["t"] as? String) ?? (s["text"] as? String) else { return nil }
                return Step(text: text, done: s["done"] as? Bool ?? false)
            }
            if let r = o["repeat"] as? [String: Any], let k = (r["k"] as? String).flatMap(RepeatKind.init(rawValue:)) {
                t.repeatRule = RepeatRule(kind: k, weekdays: (r["days"] as? [NSNumber])?.map(\.intValue) ?? [], dayOfMonth: (r["dom"] as? NSNumber)?.intValue)
            }
            t.cycleFrom = str(o, "cycleFrom"); t.originUID = str(o, "origin")
            t.prevDue = str(o, "prevDue"); t.prevCycle = str(o, "prevCycle"); t.spent = int(o, "spent")
            ctx.insert(t); res.tasks += 1
        }
        for o in (s["appts"] as? [[String: Any]]) ?? [] {
            guard let id = str(o, "id"), let day = str(o, "date"), !haveA.contains(id) else { continue }
            let a = Appointment(title: (o["title"] as? String) ?? "", area: area(o), day: day, time: str(o, "time"))
            a.uid = id
            a.body = str(o, "body") ?? ""
            a.duration = int(o, "dur")
            (a.remindOff, a.remindBefore) = remind(o)
            ctx.insert(a); res.appts += 1
        }
        for o in (s["log"] as? [[String: Any]]) ?? [] {
            guard let id = str(o, "id"), let task = str(o, "task"), let d = str(o, "d"), let m = int(o, "min"), !haveE.contains(id) else { continue }
            let e = TimeEntry(taskUID: task, title: (o["title"] as? String) ?? "", area: area(o), day: d, minutes: m, how: str(o, "how") ?? "hand")
            e.uid = id
            ctx.insert(e); res.entries += 1
        }
        for o in (s["views"] as? [[String: Any]]) ?? [] {
            guard let id = str(o, "id"), let name = str(o, "name"), !haveV.contains(id) else { continue }
            let v = SavedView(name: name, area: area(o), labels: (o["labels"] as? [String]) ?? [], prio: int(o, "prio") ?? 0, sort: str(o, "sort") ?? "prio")
            v.uid = id
            ctx.insert(v); res.views += 1
        }
        Notifications.reschedule(ctx)
        try? ctx.save()
        return res
    }
}

/// File picker for the web data, shown from the toolbar menu.
struct ImportSheet: ViewModifier {
    @Environment(\.modelContext) private var ctx
    @Binding var isPresented: Bool
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.json]) { r in
                switch r {
                case .success(let url):
                    let ok = url.startAccessingSecurityScopedResource()
                    defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let res = try Importer.run(try Data(contentsOf: url), in: ctx)
                        message = "\(res.tasks) Aufgaben, \(res.appts) Termine, \(res.entries) Zeiteinträge und \(res.views) Ansichten übernommen."
                    } catch {
                        message = "Das ging nicht: \(error.localizedDescription)"
                    }
                case .failure(let e): message = "Das ging nicht: \(e.localizedDescription)"
                }
            }
            .alert("Daten übernehmen", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
    }
}
