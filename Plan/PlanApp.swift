import SwiftUI
import SwiftData

@main
struct PlanApp: App {
    let container: ModelContainer

    init() {
        let schema = Schema([PlanTask.self, Appointment.self, TimeEntry.self, SavedView.self])
        // Private iCloud database: the data syncs between Stefan's iPhone and Mac.
        var config = ModelConfiguration(schema: schema, cloudKitDatabase: .private("iCloud.ch.stefanhochuli.plan"))
        #if DEBUG
        // Für Bildschirmfotos im Simulator ohne Signierung: -noCloud YES (lokaler Speicher, kein iCloud)
        let noCloud = UserDefaults.standard.bool(forKey: "noCloud")
        if noCloud { config = ModelConfiguration("Vorschau", schema: schema, cloudKitDatabase: .none) }
        #endif
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Datenspeicher konnte nicht geöffnet werden: \(error)")
        }
        FocusActivity.install(container)
        #if DEBUG
        if !noCloud { Notifications.requestPermission() }
        #else
        Notifications.requestPermission()
        #endif
        #if DEBUG
        // Für Bildschirmfotos im Simulator: -importFile /pfad/zur/datei.json
        if let path = UserDefaults.standard.string(forKey: "importFile"), let data = FileManager.default.contents(atPath: path) {
            _ = try? Importer.run(data, in: container.mainContext)
            try? container.mainContext.save()
        }
        // Für Bildschirmfotos der Live Activity: -demoTimer <Teil des Titels> startet die Stoppuhr
        if let q = UserDefaults.standard.string(forKey: "demoTimer") {
            let ctx = container.mainContext
            let all = (try? ctx.fetch(FetchDescriptor<PlanTask>())) ?? []
            if let t = all.first(where: { !$0.done && $0.title.localizedCaseInsensitiveContains(q) }) {
                if t.estimate == nil { t.estimate = 20 }
                Actions.startTimer(t, all: all, in: ctx)
                try? ctx.save()
            }
        }
        // Neuer Eintrag wie über das Eingabefeld: -demoAdd <Text> (Bereich aus -area)
        if let q = UserDefaults.standard.string(forKey: "demoAdd") {
            let area = Area(rawValue: UserDefaults.standard.string(forKey: "area") ?? "") ?? .arbeit
            Actions.addTask(q, area: area, in: container.mainContext)
            try? container.mainContext.save()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1280, height: 860)
        .windowToolbarStyle(.unified)
        #endif
    }
}
