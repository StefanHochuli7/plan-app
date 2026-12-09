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
    shot(NewEntrySheet(area: .privat), "mac-neu.png", NSSize(width: 440, height: 320))
}
MainActor.assumeIsolated { run() }
