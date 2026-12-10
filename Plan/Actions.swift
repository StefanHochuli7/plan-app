import Foundation
import SwiftData

/// Everything that changes data, in one place (mirrors the web version's logic).
@MainActor
enum Actions {
    // MARK: entry

    /// Quick entry: new tasks land on the radar (outer ring, or by time when dated).
    @discardableResult
    static func addTask(_ text: String, area: Area, ring: Int? = nil, in ctx: ModelContext) -> PlanTask? {
        let p = ParsedEntry.parse(text)
        let title = String(p.title.prefix(200)).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        let t = PlanTask(title: title, area: area)
        t.labels = p.labels
        t.prio = p.prio
        t.estimate = p.estimate
        t.due = p.due
        t.dueTime = p.dueTime
        t.latest = p.latest
        t.repeatRule = p.repeatRule
        t.inCircle = true
        // on top of its band in the list (Stefan, 9.12.2026)
        let first = (try? ctx.fetch(FetchDescriptor<PlanTask>(sortBy: [SortDescriptor(\.order)])))?.first?.order ?? 0
        t.order = min(0, first) - 1
        ctx.insert(t)
        if let r = ring, t.due == nil { place(t, ring: r, in: ctx) }   // colour chosen at the input
        Notifications.reschedule(ctx)
        return t
    }

    static func addAppointment(title: String, day: String, time: String?, area: Area, in ctx: ModelContext) {
        let a = Appointment(title: title, area: area, day: day, time: time)
        ctx.insert(a)
        Notifications.reschedule(ctx)
    }

    // MARK: done / reopen

    /// Returns the uid of the item that is now done (the task, or the done copy of a repeating one), else nil.
    @discardableResult
    static func toggle(_ t: PlanTask, in ctx: ModelContext) -> String? {
        var doneUID: String?
        if !t.done, t.timerStart != nil { stopTimer(t, in: ctx) }
        if !t.done, let r = t.repeatRule {
            // keep a done copy for "Erledigt", move the task to its next day
            let prevDue = t.due ?? Day.today()
            let copy = PlanTask(title: t.title, area: t.area)
            copy.body = t.body
            copy.labels = t.labels
            copy.prio = t.prio
            copy.estimate = t.estimate
            copy.steps = t.steps
            copy.inCircle = false
            copy.done = true
            copy.doneOn = Day.today()
            copy.originUID = t.uid
            copy.prevDue = prevDue
            copy.prevCycle = t.cycleFrom
            copy.spent = minutes(of: t.uid, from: t.cycleFrom, in: ctx)
            ctx.insert(copy)
            doneUID = copy.uid
            t.due = Repeats.next(after: prevDue, r)
            t.cycleFrom = Day.add(Day.today(), 1)
            t.steps = t.steps.map { var s = $0; s.done = false; return s }
        } else if t.done, let origin = t.originUID {
            // reopening a done copy of a repeating task undoes that round
            if let o = task(uid: origin, in: ctx) {
                o.due = t.prevDue ?? o.due
                o.cycleFrom = t.prevCycle
            }
            ctx.delete(t)
        } else {
            t.done.toggle()
            t.doneOn = t.done ? Day.today() : nil
            if t.done { doneUID = t.uid }
        }
        Notifications.reschedule(ctx)
        try? ctx.save()     // at once, not only at the next autosave (an app closed right after would lose it)
        return doneUID
    }

    static func delete(_ t: PlanTask, in ctx: ModelContext) {
        ctx.delete(t)
        Notifications.reschedule(ctx)
    }

    static func delete(_ a: Appointment, in ctx: ModelContext) {
        ctx.delete(a)
        Notifications.reschedule(ctx)
    }

    // MARK: radar

    static func setRadar(_ t: PlanTask, _ on: Bool) {
        t.inCircle = on
        if !on { t.posX = nil; t.posY = nil }
    }

    static func move(_ t: PlanTask) { t.area = t.area.other }
    static func move(_ a: Appointment) { a.area = a.area.other }

    enum Postpone: String, CaseIterable, Identifiable {
        case tomorrow = "Morgen", nextWeek = "Nächste Woche", noDate = "Ohne Datum", skip = "Diesmal auslassen"
        var id: String { rawValue }
    }

    static func postpone(_ t: PlanTask, _ p: Postpone, in ctx: ModelContext) {
        switch p {
        case .tomorrow: t.due = Day.add(Day.today(), 1)
        case .nextWeek: t.due = Day.nextMonday()
        case .noDate: t.due = nil; t.dueTime = nil
        case .skip:
            if let r = t.repeatRule { t.due = Repeats.next(after: t.due ?? Day.today(), r) }
        }
        Notifications.reschedule(ctx)
    }

    // MARK: time

    static func startTimer(_ t: PlanTask, all: [PlanTask], in ctx: ModelContext) {
        for o in all where o.timerStart != nil && o.uid != t.uid { stopTimer(o, in: ctx) }
        if t.timerStart == nil {
            // going on after a pause: the seconds not yet booked (under a minute, rounding) run on,
            // so the time goes on from where it stood instead of jumping back
            var carry = 0.0
            if FocusActivity.pausedUID == t.uid { carry = max(0, FocusActivity.pausedSeconds - Double(spent(t, in: ctx) * 60)) }
            t.timerStart = Date().addingTimeInterval(-min(carry, 59))
        }
        FocusActivity.pausedUID = nil
        // the started task is the sun (a task pulled into the sun earlier no longer comes first)
        UserDefaults.standard.set(t.uid, forKey: t.area == .arbeit ? "sunArbeit" : "sunPrivat")
        FocusActivity.refresh(ctx)
    }

    /// The one start point for every running-time display (sun, details, Live Activity):
    /// the task's whole time = booked minutes + this run (Stefan, 9.12.2026: sun and details showed different times).
    static func focusSince(_ t: PlanTask, in ctx: ModelContext) -> Date? {
        guard let start = t.timerStart else { return nil }
        return start.addingTimeInterval(-Double(spent(t, in: ctx) * 60))
    }

    /// Pause: the time so far is booked like a stop, the task stays the focus with its time frozen.
    static func pauseTimer(_ t: PlanTask, in ctx: ModelContext) {
        let before = Double(spent(t, in: ctx) * 60)
        let run = t.timerStart.map { Date().timeIntervalSince($0) } ?? 0
        FocusActivity.pausedSeconds = before + run
        FocusActivity.pausedUID = t.uid
        stopTimer(t, in: ctx)
    }

    /// Stop (also from a pause): ends the focus.
    static func endTimer(_ t: PlanTask, in ctx: ModelContext) {
        if FocusActivity.pausedUID == t.uid { FocusActivity.pausedUID = nil }
        if t.timerStart != nil { stopTimer(t, in: ctx) } else { FocusActivity.refresh(ctx) }
    }

    /// Returns the logged minutes (0 when under a minute, then nothing is logged).
    @discardableResult
    static func stopTimer(_ t: PlanTask, in ctx: ModelContext) -> Int {
        guard let start = t.timerStart else { return 0 }
        t.timerStart = nil
        defer { FocusActivity.refresh(ctx) }
        let min = Int((Date().timeIntervalSince(start) / 60).rounded())
        guard min >= 1 else { return 0 }
        ctx.insert(TimeEntry(task: t, day: Day.key(start), minutes: min, how: "stoppuhr"))
        return min
    }

    static func logManual(_ t: PlanTask, day: String, minutes: Int, in ctx: ModelContext) {
        guard minutes > 0 else { return }
        ctx.insert(TimeEntry(task: t, day: day, minutes: minutes, how: "hand"))
    }

    static func minutes(of uid: String, from: String?, in ctx: ModelContext) -> Int {
        let d = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.taskUID == uid })
        let all = (try? ctx.fetch(d)) ?? []
        return all.filter { from == nil || $0.day >= from! }.reduce(0) { $0 + $1.minutes }
    }

    /// "Gebraucht": for a repeating task only the current round.
    static func spent(_ t: PlanTask, in ctx: ModelContext) -> Int {
        if t.originUID != nil { return t.spent ?? 0 }
        return minutes(of: t.uid, from: t.repeatRule != nil ? t.cycleFrom : nil, in: ctx)
    }

    static func task(uid: String, in ctx: ModelContext) -> PlanTask? {
        let d = FetchDescriptor<PlanTask>(predicate: #Predicate { $0.uid == uid })
        return try? ctx.fetch(d).first
    }

    // MARK: housekeeping (same windows as the web version)

    static func tidy(in ctx: ModelContext) {
        let t14 = Day.add(Day.today(), -14), t2 = Day.add(Day.today(), -2), t120 = Day.add(Day.today(), -120)
        for t in (try? ctx.fetch(FetchDescriptor<PlanTask>())) ?? [] where t.done && (t.doneOn ?? "") < t14 { ctx.delete(t) }
        for a in (try? ctx.fetch(FetchDescriptor<Appointment>())) ?? [] where a.day < t2 { ctx.delete(a) }
        for e in (try? ctx.fetch(FetchDescriptor<TimeEntry>())) ?? [] where e.day < t120 { ctx.delete(e) }
    }
}
