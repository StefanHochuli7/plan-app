// Keeps the Live Activity «Fokus» (lock screen, Dynamic Island) in step with the stopwatch.
// iPhone only; on the Mac every call does nothing.
import Foundation
import OSLog
import SwiftData
#if os(iOS)
import ActivityKit
#endif

@MainActor
enum FocusActivity {
    static let log = Logger(subsystem: "ch.stefanhochuli.plan", category: "FocusActivity")

    /// paused task (details or lock screen): its activity stays, with the time frozen.
    /// Kept in UserDefaults, so a pause survives quitting the app (Stefan, 9.12.2026).
    static var pausedUID: String? {
        get { UserDefaults.standard.string(forKey: "pausedUID") }
        set { UserDefaults.standard.set(newValue, forKey: "pausedUID") }
    }
    static var pausedSeconds: Double {
        get { UserDefaults.standard.double(forKey: "pausedSeconds") }
        set { UserDefaults.standard.set(newValue, forKey: "pausedSeconds") }
    }

    /// Called once at app start: the lock-screen buttons run here, in the app's process.
    static func install(_ container: ModelContainer) {
        #if os(iOS)
        PlanActivityBridge.handler = { cmd, id in handle(cmd, id, ctx: container.mainContext) }
        #endif
    }

    /// Start, update or end the activity to match the running stopwatch.
    static func refresh(_ ctx: ModelContext) {
        #if os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            log.notice("Live Activities sind in den Einstellungen ausgeschaltet")
            return
        }
        let running = (try? ctx.fetch(FetchDescriptor<PlanTask>(predicate: #Predicate { $0.timerStart != nil })))?.first
        let shown: PlanTask?
        var paused: Double?
        if let r = running {
            shown = r
            pausedUID = nil
        } else if let p = pausedUID, let t = Actions.task(uid: p, in: ctx), !t.done {
            shown = t
            paused = pausedSeconds
        } else {
            shown = nil
            pausedUID = nil
        }
        let current = Activity<PlanActivityAttributes>.activities
        guard let t = shown else {
            for a in current { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let state = content(t, paused: paused, ctx: ctx)
        var found = false
        for a in current {
            if a.attributes.taskID == t.uid && !found {
                found = true
                Task { await a.update(ActivityContent(state: state, staleDate: nil)) }
            } else {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
        }
        if !found {
            do {
                let a = try Activity.request(attributes: PlanActivityAttributes(taskID: t.uid),
                                             content: ActivityContent(state: state, staleDate: nil), pushType: nil)
                log.notice("Live Activity gestartet: \(a.id, privacy: .public)")
            } catch {
                log.error("Live Activity konnte nicht starten: \(String(describing: error), privacy: .public)")
            }
        }
        #endif
    }

    /// Debug: -activityCheck YES prints the state (for the device console); changes nothing.
    static func check(_ ctx: ModelContext) {
        #if os(iOS) && DEBUG
        guard UserDefaults.standard.bool(forKey: "activityCheck") else { return }
        let running = (try? ctx.fetch(FetchDescriptor<PlanTask>(predicate: #Predicate { $0.timerStart != nil }))) ?? []
        let info = ActivityAuthorizationInfo()
        print("FOKUS-CHECK enabled=\(info.areActivitiesEnabled) frequent=\(info.frequentPushesEnabled) laufend=\(running.count) activities=\(Activity<PlanActivityAttributes>.activities.count)")
        #endif
    }

    #if os(iOS)
    private static func content(_ t: PlanTask, paused: Double?, ctx: ModelContext) -> PlanActivityAttributes.ContentState {
        let before = Double(Actions.spent(t, in: ctx) * 60)
        let since = (t.timerStart ?? Date()).addingTimeInterval(-before)
        let all = (try? ctx.fetch(FetchDescriptor<PlanTask>(predicate: #Predicate { !$0.done }))) ?? []
        let items = radarItems(tasks: all, appts: [], area: t.area, now: Date())
        let next = items.first { $0.id != t.uid }?.title
        let ring = items.first { $0.id == t.uid }?.ring ?? 0
        return .init(title: t.title, since: since, pausedAt: paused, estimateMin: t.estimate, next: next, ring: ring)
    }

    private static func handle(_ cmd: PlanActivityCommand, _ id: String, ctx: ModelContext) {
        guard let t = Actions.task(uid: id, in: ctx) else { refresh(ctx); return }
        switch cmd {
        case .done:
            pausedUID = nil
            if !t.done { Actions.toggle(t, in: ctx) }
        case .pause:
            Actions.pauseTimer(t, in: ctx)
        case .resume:
            pausedUID = nil
            let all = (try? ctx.fetch(FetchDescriptor<PlanTask>())) ?? []
            Actions.startTimer(t, all: all, in: ctx)
        case .later:
            pausedUID = nil
            Actions.stopTimer(t, in: ctx)
            if t.due != nil {
                Actions.postpone(t, .tomorrow, in: ctx)
            } else {
                let all = (try? ctx.fetch(FetchDescriptor<PlanTask>())) ?? []
                shiftRing(t.uid, by: 1, tasks: all)
            }
        }
        try? ctx.save()
        refresh(ctx)
    }
    #endif
}
