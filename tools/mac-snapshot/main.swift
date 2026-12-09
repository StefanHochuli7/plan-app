import AppKit
import SwiftUI
import SwiftData

@MainActor func run() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let schema = Schema([PlanTask.self, Appointment.self, TimeEntry.self, SavedView.self])
    let c = try! ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
    let t = PlanTask(title: "Louis sachen bereitstellen", area: .privat)
    t.body = "- Trix\n- Seife\n- Zahnbürste"
    t.inCircle = true
    c.mainContext.insert(t)
    // a few weeks of tracked time for the "Zeit" charts
    let demo: [(String, [String], [Int])] = [
        ("Hypnose Protokoll Tool", ["hypnose", "dev"], [95, 40, 0, 120, 60, 30, 0]),
        ("Übersetzungen", ["hypnose"], [30, 0, 45, 0, 25, 0, 0]),
        ("Fotobuch gestalten", ["familie"], [0, 50, 0, 20, 0, 90, 40]),
        ("Einkauf planen", [], [15, 10, 20, 0, 15, 30, 10]),
    ]
    for (title, labels, mins) in demo {
        let d = PlanTask(title: title, area: .privat); d.labels = labels; c.mainContext.insert(d)
        for back in 0..<28 {
            let m = mins[back % 7]; guard m > 0 else { continue }
            c.mainContext.insert(TimeEntry(task: d, day: Day.add(Day.today(), -back), minutes: m - back % 3 * 5, how: "stoppuhr"))
        }
    }
    try? c.mainContext.save()
    func shot(_ v: some View, _ name: String, _ size: NSSize) {
        let host = NSHostingView(rootView: v.modelContainer(c).frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
    }
    shot(TaskDetailView(uid: t.uid, close: {}), "mac-details.png", NSSize(width: 400, height: 640))
    t.timerStart = Date().addingTimeInterval(-754); try? c.mainContext.save()
    shot(TaskDetailView(uid: t.uid, close: {}), "mac-details-stoppuhr.png", NSSize(width: 400, height: 640))
    t.timerStart = nil; try? c.mainContext.save()
    UserDefaults.standard.set(t.uid, forKey: "pausedUID"); UserDefaults.standard.set(754.0, forKey: "pausedSeconds")
    shot(TaskDetailView(uid: t.uid, close: {}), "mac-details-pause.png", NSSize(width: 400, height: 640))
    UserDefaults.standard.removeObject(forKey: "pausedUID")
    shot(NewEntrySheet(area: .privat), "mac-neu.png", NSSize(width: 440, height: 320))
    UserDefaults.standard.set(1, forKey: "timeRange")
    shot(NavigationStack { TimeView(area: .privat) }, "mac-zeit-woche.png", NSSize(width: 560, height: 1000))
    UserDefaults.standard.set(2, forKey: "timeRange")
    shot(NavigationStack { TimeView(area: .privat) }, "mac-zeit-monat.png", NSSize(width: 560, height: 1000))
}
MainActor.assumeIsolated { run() }
