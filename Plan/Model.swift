import Foundation
import SwiftData

// All stored properties have defaults and there are no unique constraints,
// because SwiftData only syncs such models through CloudKit (iCloud).

enum Area: String, Codable, CaseIterable, Identifiable {
    case arbeit, privat
    var id: String { rawValue }
    var title: String { self == .arbeit ? "Arbeit" : "Privat" }
    var other: Area { self == .arbeit ? .privat : .arbeit }
}

struct Step: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var text: String
    var done: Bool = false
}

enum RepeatKind: String, Codable, CaseIterable, Identifiable {
    case daily, weekdays, weekly, biweekly, monthly, yearly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return "Täglich"
        case .weekdays: return "Werktags"
        case .weekly: return "Wöchentlich"
        case .biweekly: return "Alle 2 Wochen"
        case .monthly: return "Monatlich"
        case .yearly: return "Jährlich"
        }
    }
}

struct RepeatRule: Codable, Hashable {
    var kind: RepeatKind
    /// ISO weekdays, 1 = Monday … 7 = Sunday (only for weekly)
    var weekdays: [Int] = []
    var dayOfMonth: Int? = nil
}

@Model
final class PlanTask {
    var uid: String = UUID().uuidString
    var title: String = ""
    var body: String = ""
    var areaRaw: String = Area.arbeit.rawValue
    var created: Date = Date()
    /// own order within a band of the task list (smaller = higher); new entries get the smallest
    var order: Double = 0
    var done: Bool = false
    /// day key yyyy-MM-dd
    var doneOn: String? = nil
    var inCircle: Bool = true
    var posX: Double? = nil
    var posY: Double? = nil
    var labels: [String] = []
    /// 1 = highest … 4 = none
    var prio: Int = 4
    /// day key yyyy-MM-dd
    var due: String? = nil
    /// HH:mm
    var dueTime: String? = nil
    /// "Spätestens", day key
    var latest: String? = nil
    /// "Geschätzt" in minutes
    var estimate: Int? = nil
    var remindOff: Bool = false
    var remindBefore: Int = 0
    var steps: [Step] = []
    var repeatRule: RepeatRule? = nil
    /// for repeating tasks: time entries count from this day on ("Gebraucht" per round)
    var cycleFrom: String? = nil
    /// done copy of a repeating task
    var originUID: String? = nil
    var prevDue: String? = nil
    var prevCycle: String? = nil
    var spent: Int? = nil
    /// running stopwatch
    var timerStart: Date? = nil

    init(title: String, area: Area) {
        self.title = title
        self.areaRaw = area.rawValue
    }

    var area: Area {
        get { Area(rawValue: areaRaw) ?? .arbeit }
        set { areaRaw = newValue.rawValue }
    }

    /// On the radar (in the circle): repeating tasks only on their day.
    var inRadar: Bool {
        if repeatRule != nil, let d = due { return d <= Day.today() }
        if repeatRule != nil { return false }
        return inCircle
    }
}

@Model
final class Appointment {
    var uid: String = UUID().uuidString
    var title: String = ""
    var body: String = ""
    var areaRaw: String = Area.arbeit.rawValue
    var day: String = Day.today()
    var time: String? = nil
    var duration: Int? = nil
    var remindOff: Bool = false
    var remindBefore: Int = 0

    init(title: String, area: Area, day: String, time: String?) {
        self.title = title
        self.areaRaw = area.rawValue
        self.day = day
        self.time = time
    }

    var area: Area {
        get { Area(rawValue: areaRaw) ?? .arbeit }
        set { areaRaw = newValue.rawValue }
    }
}

@Model
final class TimeEntry {
    var uid: String = UUID().uuidString
    var taskUID: String = ""
    var title: String = ""
    var areaRaw: String = Area.arbeit.rawValue
    var day: String = Day.today()
    var minutes: Int = 0
    /// "stoppuhr" or "hand"
    var how: String = "hand"

    init(taskUID: String, title: String, area: Area, day: String, minutes: Int, how: String) {
        self.taskUID = taskUID
        self.title = title
        self.areaRaw = area.rawValue
        self.day = day
        self.minutes = minutes
        self.how = how
    }

    convenience init(task: PlanTask, day: String, minutes: Int, how: String) {
        self.init(taskUID: task.uid, title: task.title, area: task.area, day: day, minutes: minutes, how: how)
    }
}

@Model
final class SavedView {
    var uid: String = UUID().uuidString
    var name: String = ""
    var areaRaw: String = Area.arbeit.rawValue
    var labels: [String] = []
    var prio: Int = 0
    var sort: String = "prio"

    init(name: String, area: Area, labels: [String], prio: Int, sort: String) {
        self.name = name
        self.areaRaw = area.rawValue
        self.labels = labels
        self.prio = prio
        self.sort = sort
    }
}
