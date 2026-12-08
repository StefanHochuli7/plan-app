import Foundation
import SwiftData
import UserNotifications

/// Local reminders. iOS keeps at most 64 pending ones per app, so only the next 60 are scheduled.
/// Each device schedules its own, after every change and when the app comes to the front.
@MainActor
enum Notifications {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    struct Choice: Identifiable { let id: Int; let title: String } // id -1 = off
    static let choices = [Choice(id: -1, title: "Aus"), Choice(id: 0, title: "Zur Zeit"), Choice(id: 5, title: "5 Min vorher"),
                          Choice(id: 15, title: "15 Min vorher"), Choice(id: 30, title: "30 Min vorher"), Choice(id: 60, title: "1 Std vorher")]

    struct Item { let id: String; let at: Date; let title: String; let time: String; let before: Int }

    static func reschedule(_ ctx: ModelContext) {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "noCloud") { return }
        #endif
        let now = Date()
        var items: [Item] = []
        for t in (try? ctx.fetch(FetchDescriptor<PlanTask>())) ?? [] where !t.done && !t.remindOff {
            guard let d = t.due, let tm = t.dueTime else { continue }
            let at = Day.at(d, tm).addingTimeInterval(Double(-t.remindBefore * 60))
            if at > now { items.append(Item(id: "t:\(t.uid):\(d):\(tm):\(t.remindBefore)", at: at, title: t.title, time: tm, before: t.remindBefore)) }
        }
        for a in (try? ctx.fetch(FetchDescriptor<Appointment>())) ?? [] where !a.remindOff {
            guard let tm = a.time else { continue }
            let at = Day.at(a.day, tm).addingTimeInterval(Double(-a.remindBefore * 60))
            if at > now { items.append(Item(id: "a:\(a.uid):\(a.day):\(tm):\(a.remindBefore)", at: at, title: a.title, time: tm, before: a.remindBefore)) }
        }
        items.sort { $0.at < $1.at }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for it in items.prefix(60) {
            let c = UNMutableNotificationContent()
            c.title = it.title
            c.body = it.before == 0 ? "Jetzt, \(it.time)" : "In \(Dur.text(it.before)), um \(it.time)"
            c.sound = .default
            let comps = Day.cal.dateComponents([.year, .month, .day, .hour, .minute], from: it.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            center.add(UNNotificationRequest(identifier: it.id, content: c, trigger: trigger))
        }
    }
}
