import SwiftUI
import SwiftData

/// Binding helpers: dates are stored as "yyyy-MM-dd" and times as "HH:mm".
extension Binding where Value == String? {
    func dayDate(default d: String = Day.today()) -> Binding<Date> {
        Binding<Date>(get: { Day.date(wrappedValue ?? d) }, set: { wrappedValue = Day.key($0) })
    }
    func timeDate(on day: String?) -> Binding<Date> {
        Binding<Date>(get: { Day.at(day ?? Day.today(), wrappedValue ?? "09:00") }, set: {
            let c = Day.cal.dateComponents([.hour, .minute], from: $0)
            wrappedValue = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        })
    }
    func isSet(default v: String) -> Binding<Bool> {
        Binding<Bool>(get: { wrappedValue != nil }, set: { wrappedValue = $0 ? v : nil })
    }
}

/// Erinnern picker value: -1 = off, else minutes before.
private func remindBinding(off: Binding<Bool>, before: Binding<Int>) -> Binding<Int> {
    Binding<Int>(get: { off.wrappedValue ? -1 : before.wrappedValue }, set: {
        if $0 < 0 { off.wrappedValue = true } else { off.wrappedValue = false; before.wrappedValue = $0 }
    })
}

private struct Field<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(Theme.small()).foregroundStyle(Theme.muted).frame(width: 96, alignment: .leading)
            content.font(Theme.small())
            Spacer(minLength: 0)
        }
    }
}

struct TaskDetailView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var all: [PlanTask]
    let uid: String
    let close: () -> Void
    @State private var newStep = ""
    @State private var newLabel = ""
    @State private var estText = ""
    @State private var manual = ""
    @State private var manualDay = Date()

    var body: some View {
        if let t = all.first(where: { $0.uid == uid }) {
            content(t)
        } else {
            Text("Diese Aufgabe gibt es nicht mehr.").padding(40).onTapGesture(perform: close)
        }
    }

    @ViewBuilder private func content(_ t: PlanTask) -> some View {
        @Bindable var t = t
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("Titel", text: $t.title, axis: .vertical)
                        .font(Theme.display(22)).textFieldStyle(.plain)
                    TextField("Notiz", text: $t.body, axis: .vertical)
                        .font(Theme.body()).textFieldStyle(.plain).lineLimit(2...12)
                        .foregroundStyle(Theme.text)

                    Eyebrow("Planen")
                    Field(label: "Prio") {
                        Picker("", selection: $t.prio) { ForEach(1...4, id: \.self) { Text("P\($0)").tag($0) } }
                            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 220)
                    }
                    Field(label: "Labels") {
                        HStack(spacing: 6) {
                            ForEach(t.labels, id: \.self) { l in
                                Pill(text: "@" + l + "  ×").onTapGesture { t.labels.removeAll { $0 == l } }
                            }
                            TextField("+ Label", text: $newLabel).textFieldStyle(.plain).frame(width: 90)
                                .onSubmit {
                                    let l = newLabel.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
                                    if !l.isEmpty && !t.labels.contains(l) && t.labels.count < 12 { t.labels.append(String(l.prefix(30))) }
                                    newLabel = ""
                                }
                        }
                    }
                    Field(label: "Wann") {
                        Toggle("", isOn: $t.due.isSet(default: Day.today())).labelsHidden()
                        if t.due != nil {
                            DatePicker("", selection: $t.due.dayDate(), displayedComponents: .date).labelsHidden()
                            Toggle("Zeit", isOn: $t.dueTime.isSet(default: "09:00")).toggleStyle(.button)
                            if t.dueTime != nil { DatePicker("", selection: $t.dueTime.timeDate(on: t.due), displayedComponents: .hourAndMinute).labelsHidden() }
                        }
                    }
                    Field(label: "Spätestens") {
                        Toggle("", isOn: $t.latest.isSet(default: Day.add(Day.today(), 7))).labelsHidden()
                        if t.latest != nil { DatePicker("", selection: $t.latest.dayDate(), displayedComponents: .date).labelsHidden() }
                    }
                    if t.dueTime != nil {
                        Field(label: "Erinnern") {
                            Picker("", selection: remindBinding(off: $t.remindOff, before: $t.remindBefore)) {
                                ForEach(Notifications.choices) { Text($0.title).tag($0.id) }
                            }.labelsHidden()
                        }
                    }
                    Field(label: "Wiederholen") {
                        Picker("", selection: Binding<String>(
                            get: { t.repeatRule?.kind.rawValue ?? "" },
                            set: { v in
                                if let k = RepeatKind(rawValue: v) {
                                    var r = RepeatRule(kind: k)
                                    let d = Repeats.first(from: t.due ?? Day.today(), r)
                                    if k == .monthly || k == .yearly { r.dayOfMonth = Day.cal.component(.day, from: Day.date(d)) }
                                    t.repeatRule = r; t.due = d
                                } else { t.repeatRule = nil }
                            })) {
                            Text("Nie").tag("")
                            ForEach(RepeatKind.allCases) { Text($0.title).tag($0.rawValue) }
                        }.labelsHidden()
                    }
                    if t.repeatRule?.kind == .weekly {
                        Field(label: "") {
                            HStack(spacing: 4) {
                                ForEach(1...7, id: \.self) { d in
                                    Pill(text: Repeats.wd[d - 1], active: t.repeatRule?.weekdays.contains(d) == true, tint: Theme.area(t.area))
                                        .onTapGesture {
                                            guard var r = t.repeatRule else { return }
                                            if let i = r.weekdays.firstIndex(of: d) { r.weekdays.remove(at: i) } else { r.weekdays.append(d) }
                                            t.repeatRule = r
                                            t.due = Repeats.first(from: Day.today(), r)
                                        }
                                }
                            }
                        }
                    }

                    Eyebrow("Schritte")
                    ForEach(t.steps) { s in
                        HStack(spacing: 10) {
                            CheckRing(done: s.done, prio: 4).onTapGesture {
                                if let i = t.steps.firstIndex(where: { $0.id == s.id }) { t.steps[i].done.toggle() }
                            }
                            Text(s.text).font(Theme.small()).strikethrough(s.done, color: Theme.muted)
                            Spacer()
                            Button { t.steps.removeAll { $0.id == s.id } } label: { Image(systemName: "xmark").font(.system(size: 10)) }
                                .buttonStyle(.plain).foregroundStyle(Theme.muted)
                        }
                    }
                    TextField("+ Schritt", text: $newStep).textFieldStyle(.plain).font(Theme.small())
                        .onSubmit {
                            let s = newStep.trimmingCharacters(in: .whitespaces)
                            if !s.isEmpty { t.steps.append(Step(text: String(s.prefix(200)))) }
                            newStep = ""
                        }

                    Eyebrow("Zeit")
                    Field(label: "Geschätzt") {
                        TextField("45 oder 1:30", text: $estText).textFieldStyle(.roundedBorder).frame(width: 110)
                            .onAppear { estText = Dur.field(t.estimate) }
                            .onSubmit { t.estimate = Dur.parse(estText); estText = Dur.field(t.estimate) }
                    }
                    Field(label: "Gebraucht") {
                        Text(Dur.text(Actions.spent(t, in: ctx)))
                        if t.repeatRule != nil { Text("diese Runde").foregroundStyle(Theme.muted) }
                    }
                    if !t.done {
                        Field(label: "Stoppuhr") {
                            if t.timerStart != nil {
                                Button("Stopp") { Actions.stopTimer(t, in: ctx) }
                            } else {
                                Button("Start") { Actions.startTimer(t, all: all, in: ctx) }
                            }
                        }
                    }
                    Field(label: "Nachtragen") {
                        DatePicker("", selection: $manualDay, displayedComponents: .date).labelsHidden()
                        TextField("45 oder 1:30", text: $manual).textFieldStyle(.roundedBorder).frame(width: 100)
                        Button("Eintragen") {
                            if let m = Dur.parse(manual) { Actions.logManual(t, day: Day.key(manualDay), minutes: m, in: ctx) }
                            manual = ""
                        }.disabled(Dur.parse(manual) == nil)
                    }

                    Eyebrow("Aktionen")
                    FlowButtons(t: t, ctx: ctx, close: close)
                }
                .padding(24)
            }
            .background(Theme.paper)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") {
                        if let e = Dur.parse(estText) { t.estimate = e } else if estText.isEmpty { t.estimate = nil }
                        Notifications.reschedule(ctx)
                        close()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
        #endif
    }
}

private struct FlowButtons: View {
    let t: PlanTask
    let ctx: ModelContext
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Button(t.done ? "Wieder öffnen" : "Erledigt") { Actions.toggle(t, in: ctx); close() }
                if !t.done && t.repeatRule == nil {
                    Button(t.inCircle ? "Nach Irgendwann" : "In den Kreis") { Actions.setRadar(t, !t.inCircle) }
                }
                Menu("Verschieben") {
                    ForEach(Actions.Postpone.allCases) { p in
                        if p != .skip || t.repeatRule != nil { Button(p.rawValue) { Actions.postpone(t, p, in: ctx) } }
                    }
                }.fixedSize()
            }
            HStack(spacing: 14) {
                Button("Nach \(t.area.other.title)") { Actions.move(t); close() }
                Button("Löschen", role: .destructive) { Actions.delete(t, in: ctx); close() }
            }
        }
        .font(Theme.small())
        .buttonStyle(.bordered)
    }
}

struct AppointmentDetailView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var all: [Appointment]
    let uid: String
    let close: () -> Void
    @State private var durText = ""

    var body: some View {
        if let a = all.first(where: { $0.uid == uid }) {
            content(a)
        } else {
            Text("Diesen Termin gibt es nicht mehr.").padding(40).onTapGesture(perform: close)
        }
    }

    @ViewBuilder private func content(_ a: Appointment) -> some View {
        @Bindable var a = a
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Titel", text: $a.title, axis: .vertical).font(Theme.display(22)).textFieldStyle(.plain)
                TextField("Notiz", text: $a.body, axis: .vertical).font(Theme.body()).textFieldStyle(.plain).lineLimit(2...12)
                Field(label: "Tag") {
                    DatePicker("", selection: Binding<Date>(get: { Day.date(a.day) }, set: { a.day = Day.key($0) }), displayedComponents: .date).labelsHidden()
                }
                Field(label: "Zeit") {
                    Toggle("", isOn: $a.time.isSet(default: "09:00")).labelsHidden()
                    if a.time != nil { DatePicker("", selection: $a.time.timeDate(on: a.day), displayedComponents: .hourAndMinute).labelsHidden() }
                }
                Field(label: "Dauer") {
                    TextField("60 oder 1:30", text: $durText).textFieldStyle(.roundedBorder).frame(width: 110)
                        .onAppear { durText = Dur.field(a.duration) }
                        .onSubmit { a.duration = Dur.parse(durText) }
                }
                if a.time != nil {
                    Field(label: "Erinnern") {
                        Picker("", selection: remindBinding(off: $a.remindOff, before: $a.remindBefore)) {
                            ForEach(Notifications.choices) { Text($0.title).tag($0.id) }
                        }.labelsHidden()
                    }
                }
                HStack(spacing: 14) {
                    Button("Nach \(a.area.other.title)") { Actions.move(a); close() }
                    Button("Löschen", role: .destructive) { Actions.delete(a, in: ctx); close() }
                }
                .font(Theme.small()).buttonStyle(.bordered)
                Spacer()
            }
            .padding(24)
            .background(Theme.paper)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { a.duration = Dur.parse(durText); Notifications.reschedule(ctx); close() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
        #endif
    }
}
