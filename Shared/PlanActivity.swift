// Shared by the app and the widget extension (iPhone only):
// the Live Activity «Fokus» for the task whose stopwatch is running, and its buttons.
#if os(iOS)
import ActivityKit
import AppIntents
import SwiftUI

struct PlanActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var title: String
        /// start of the shown time: timer start minus the time spent before, so the clock shows the total
        var since: Date
        /// shown time while paused, in seconds
        var pausedAt: Double?
        var estimateMin: Int?
        var next: String?
        var ring: Int
    }
    var taskID: String
}

/// What the buttons on the lock screen ask the app to do.
enum PlanActivityCommand: String {
    case done, pause, resume, later
}

/// The app sets `handler` when it starts; Live Activity intents run in the app's process.
@MainActor
enum PlanActivityBridge {
    static var handler: ((PlanActivityCommand, String) -> Void)?
    static func run(_ c: PlanActivityCommand, _ id: String) { handler?(c, id) }
}

struct PlanDoneIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Erledigt"
    @Parameter(title: "Aufgabe") var taskID: String
    init() {}
    init(taskID: String) { self.taskID = taskID }
    func perform() async throws -> some IntentResult {
        await PlanActivityBridge.run(.done, taskID)
        return .result()
    }
}

struct PlanPauseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause"
    @Parameter(title: "Aufgabe") var taskID: String
    @Parameter(title: "Weiter") var resume: Bool
    init() {}
    init(taskID: String, resume: Bool) { self.taskID = taskID; self.resume = resume }
    func perform() async throws -> some IntentResult {
        await PlanActivityBridge.run(resume ? .resume : .pause, taskID)
        return .result()
    }
}

struct PlanLaterIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Später"
    @Parameter(title: "Aufgabe") var taskID: String
    init() {}
    init(taskID: String) { self.taskID = taskID }
    func perform() async throws -> some IntentResult {
        await PlanActivityBridge.run(.later, taskID)
        return .result()
    }
}

/// The four rings as a small symbol (Tinte, Beere, Glut, Sonne).
struct RingsSymbol: View {
    var size: CGFloat = 22
    var body: some View {
        ZStack {
            Circle().fill(Color(red: 0x1F / 255, green: 0x2A / 255, blue: 0x44 / 255))
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
            Circle().fill(Color(red: 0x8E / 255, green: 0x3B / 255, blue: 0x66 / 255)).frame(width: size * 0.76, height: size * 0.76)
            Circle().fill(Color(red: 0xE0 / 255, green: 0x6F / 255, blue: 0x35 / 255)).frame(width: size * 0.51, height: size * 0.51)
            Circle().fill(Color(red: 0xFF / 255, green: 0xC9 / 255, blue: 0x3C / 255)).frame(width: size * 0.26, height: size * 0.26)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
#endif
