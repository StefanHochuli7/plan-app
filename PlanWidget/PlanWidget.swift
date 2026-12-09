// Widget extension: Live Activity «Fokus» on the lock screen and in the Dynamic Island.
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct PlanWidgetBundle: WidgetBundle {
    var body: some Widget {
        FocusActivityWidget()
    }
}

private let ink = Color(red: 0x1F / 255, green: 0x2A / 255, blue: 0x44 / 255)
private let sun = Color(red: 0xFF / 255, green: 0xC9 / 255, blue: 0x3C / 255)

struct FocusActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlanActivityAttributes.self) { ctx in
            FocusCard(state: ctx.state, taskID: ctx.attributes.taskID)
                .activityBackgroundTint(ink)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RingsSymbol(size: 26).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Eyebrow()
                                Text(ctx.state.title).font(.headline).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            ElapsedText(state: ctx.state).font(.title3.monospacedDigit().weight(.semibold))
                                .foregroundStyle(sun).frame(width: 84, alignment: .trailing)
                        }
                        Progress(state: ctx.state)
                        Buttons(state: ctx.state, taskID: ctx.attributes.taskID, small: true)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                RingsSymbol(size: 20)
            } compactTrailing: {
                ElapsedText(state: ctx.state).font(.callout.monospacedDigit().weight(.semibold))
                    .foregroundStyle(sun).frame(maxWidth: 56)
            } minimal: {
                RingsSymbol(size: 20)
            }
            .keylineTint(sun)
        }
    }
}

private struct Eyebrow: View {
    var body: some View {
        Text("PLAN · JETZT").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(.white.opacity(0.6))
    }
}

/// Running time; paused: the frozen value.
private struct ElapsedText: View {
    let state: PlanActivityAttributes.ContentState
    var body: some View {
        if let p = state.pausedAt {
            Text(Duration.seconds(p).formatted(p >= 3600 ? .time(pattern: .hourMinuteSecond) : .time(pattern: .minuteSecond)))
                .multilineTextAlignment(.trailing)
        } else {
            Text(timerInterval: state.since...Date.distantFuture, countsDown: false)
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct Progress: View {
    let state: PlanActivityAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let est = state.estimateMin, est > 0 {
                let end = state.since.addingTimeInterval(Double(est * 60))
                Group {
                    if let p = state.pausedAt {
                        ProgressView(value: min(1, p / Double(est * 60)))
                    } else {
                        ProgressView(timerInterval: state.since...max(end, state.since.addingTimeInterval(1)), countsDown: false) {
                            EmptyView()
                        } currentValueLabel: { EmptyView() }
                    }
                }
                .progressViewStyle(.linear)
                .tint(sun)
            }
            HStack(spacing: 6) {
                if let est = state.estimateMin, est > 0 { Text("geschätzt \(est) Min") }
                if state.estimateMin != nil && state.next != nil { Text("·") }
                if let n = state.next { Text("danach: \(n)").lineLimit(1) }
                if state.pausedAt != nil { Spacer(); Text("pausiert").foregroundStyle(sun) }
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.65))
        }
    }
}

private struct Buttons: View {
    let state: PlanActivityAttributes.ContentState
    let taskID: String
    var small = false
    var body: some View {
        HStack(spacing: 8) {
            Button(intent: PlanDoneIntent(taskID: taskID)) {
                Label("Erledigt", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .tint(sun)
            .foregroundStyle(ink)
            Button(intent: PlanPauseIntent(taskID: taskID, resume: state.pausedAt != nil)) {
                Label(state.pausedAt != nil ? "Weiter" : "Pause", systemImage: state.pausedAt != nil ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(.white.opacity(0.18))
            .foregroundStyle(.white)
            Button(intent: PlanLaterIntent(taskID: taskID)) {
                Label("Später", systemImage: "arrow.uturn.forward").frame(maxWidth: .infinity)
            }
            .tint(.white.opacity(0.18))
            .foregroundStyle(.white)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .font((small ? Font.footnote : Font.subheadline).weight(.semibold))
        .controlSize(small ? .small : .regular)
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
    }
}

private struct FocusCard: View {
    let state: PlanActivityAttributes.ContentState
    let taskID: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                RingsSymbol(size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow()
                    Text(state.title).font(.headline).foregroundStyle(.white).lineLimit(2)
                }
                Spacer(minLength: 8)
                ElapsedText(state: state).font(.title2.monospacedDigit().weight(.semibold)).foregroundStyle(sun)
                    .frame(width: 96, alignment: .trailing)
            }
            Progress(state: state)
            Buttons(state: state, taskID: taskID)
        }
        .padding(16)
    }
}
