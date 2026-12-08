import SwiftUI
import SwiftData

@main
struct PlanApp: App {
    let container: ModelContainer

    init() {
        let schema = Schema([PlanTask.self, Appointment.self, TimeEntry.self, SavedView.self])
        // Private iCloud database: the data syncs between Stefan's iPhone and Mac.
        let config = ModelConfiguration(schema: schema, cloudKitDatabase: .private("iCloud.ch.stefanhochuli.plan"))
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Datenspeicher konnte nicht geöffnet werden: \(error)")
        }
        Notifications.requestPermission()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1280, height: 860)
        #endif
    }
}
