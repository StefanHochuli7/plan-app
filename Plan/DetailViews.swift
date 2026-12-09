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
        NavigationStack {
            if let t = all.first(where: { $0.uid == uid }) {
                form(t)
            } else {
                ContentUnavailableView("Diese Aufgabe gibt es nicht mehr.", systemImage: "questionmark.circle")
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 480)
        #endif
    }

    private func finish(_ t: PlanTask) {
        if let e = Dur.parse(estText) { t.estimate = e } else if estText.trimmingCharacters(in: .whitespaces).isEmpty { t.estimate = nil }
        Notifications.reschedule(ctx)
        close()
    }

    @ViewBuilder private func form(_ t: PlanTask) -> some View {
        @Bindable var t = t
        Form {
            Section {
                TextField("Titel", text: $t.title, axis: .vertical)
                    .font(.title3.weight(.semibold))
                TextField("Notizen", text: $t.body, axis: .vertical)
                    .lineLimit(3...12)
            }

            Section {
                let ring = t.inCircle || t.repeatRule != nil
                    ? radarItems(tasks: [t], appts: [], area: t.area, now: .now).first?.ring : nil
                OrbitDots(selected: ring, disabled: t.due != nil) { r in
                    withAnimation { Actions.place(t, ring: r, in: ctx) }
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Bahn")
            } footer: {
                if t.due != nil { Text("Mit Datum wandert die Aufgabe von selbst.") }
            }

            Section("Planen") {
                Picker("Priorität", selection: $t.prio) {
                    Text("Keine").tag(4)
                    Text("Niedrig").tag(3)
                    Text("Mittel").tag(2)
                    Text("Hoch").tag(1)
                }
                Toggle("Datum", isOn: $t.due.isSet(default: Day.today()))
                if t.due != nil {
                    DatePicker("Tag", selection: $t.due.dayDate(), displayedComponents: .date)
                    Toggle("Uhrzeit", isOn: $t.dueTime.isSet(default: "09:00"))
                    if t.dueTime != nil {
                        DatePicker("Zeit", selection: $t.dueTime.timeDate(on: t.due), displayedComponents: .hourAndMinute)
                        Picker("Erinnern", selection: remindBinding(off: $t.remindOff, before: $t.remindBefore)) {
                            ForEach(Notifications.choices) { Text($0.title).tag($0.id) }
                        }
                    }
                }
                Toggle("Spätestens", isOn: $t.latest.isSet(default: Day.add(Day.today(), 7)))
                if t.latest != nil {
                    DatePicker("Bis", selection: $t.latest.dayDate(), displayedComponents: .date)
                }
                Picker("Wiederholen", selection: Binding<String>(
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
                }
                if t.repeatRule?.kind == .weekly {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { d in
                            Toggle(Repeats.wd[d - 1], isOn: Binding(
                                get: { t.repeatRule?.weekdays.contains(d) == true },
                                set: { _ in
                                    guard var r = t.repeatRule else { return }
                                    if let i = r.weekdays.firstIndex(of: d) { r.weekdays.remove(at: i) } else { r.weekdays.append(d) }
                                    t.repeatRule = r
                                    t.due = Repeats.first(from: Day.today(), r)
                                }))
                            .toggleStyle(.button)
                        }
                    }
                }
            }

            Section("Labels") {
                ForEach(t.labels, id: \.self) { l in
                    Label("@" + l, systemImage: "tag").foregroundStyle(Theme.area(t.area))
                        .swipeActions { Button("Entfernen", role: .destructive) { t.labels.removeAll { $0 == l } } }
                        .contextMenu { Button("Entfernen", role: .destructive) { t.labels.removeAll { $0 == l } } }
                }
                TextField("Label hinzufügen", text: $newLabel)
                    .onSubmit {
                        let l = newLabel.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
                        if !l.isEmpty && !t.labels.contains(l) && t.labels.count < 12 { t.labels.append(String(l.prefix(30))) }
                        newLabel = ""
                    }
            }

            Section("Schritte") {
                ForEach(t.steps) { s in
                    HStack(spacing: 12) {
                        Button {
                            if let i = t.steps.firstIndex(where: { $0.id == s.id }) { t.steps[i].done.toggle() }
                        } label: {
                            Image(systemName: s.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(s.done ? Theme.area(t.area) : Color.secondary)
                        }
                        .buttonStyle(.borderless)
                        Text(s.text).foregroundStyle(s.done ? .secondary : .primary)
                    }
                    .swipeActions { Button("Löschen", role: .destructive) { t.steps.removeAll { $0.id == s.id } } }
                    .contextMenu { Button("Löschen", role: .destructive) { t.steps.removeAll { $0.id == s.id } } }
                }
                TextField("Neuer Schritt", text: $newStep)
                    .onSubmit {
                        let s = newStep.trimmingCharacters(in: .whitespaces)
                        if !s.isEmpty { t.steps.append(Step(text: String(s.prefix(200)))) }
                        newStep = ""
                    }
            }

            Section("Zeit") {
                LabeledContent("Geschätzt") {
                    TextField("z. B. 45 oder 1:30", text: $estText)
                        .multilineTextAlignment(.trailing)
                        .onAppear { estText = Dur.field(t.estimate) }
                        .onSubmit { t.estimate = Dur.parse(estText); estText = Dur.field(t.estimate) }
                }
                LabeledContent(t.repeatRule != nil ? "Gebraucht (diese Runde)" : "Gebraucht") {
                    Text(Dur.text(Actions.spent(t, in: ctx))).monospacedDigit()
                }
                if !t.done {
                    if t.timerStart != nil {
                        Button { Actions.stopTimer(t, in: ctx) } label: { Label("Stoppuhr anhalten", systemImage: "stop.circle") }
                            .foregroundStyle(Theme.ember)
                    } else {
                        Button { Actions.startTimer(t, all: all, in: ctx) } label: { Label("Stoppuhr starten", systemImage: "stopwatch") }
                    }
                }
                DatePicker("Nachtragen am", selection: $manualDay, displayedComponents: .date)
                HStack {
                    TextField("Dauer, z. B. 45 oder 1:30", text: $manual)
                    Button("Eintragen") {
                        if let m = Dur.parse(manual) { Actions.logManual(t, day: Day.key(manualDay), minutes: m, in: ctx) }
                        manual = ""
                    }
                    .disabled(Dur.parse(manual) == nil)
                }
            }

            Section {
                Button { Actions.toggle(t, in: ctx); close() } label: {
                    Label(t.done ? "Wieder öffnen" : "Als erledigt markieren", systemImage: t.done ? "arrow.uturn.backward.circle" : "checkmark.circle")
                }
                if !t.done && t.repeatRule == nil {
                    Button { Actions.setRadar(t, !t.inCircle) } label: {
                        Label(t.inCircle ? "Nach Irgendwann" : "In den Kreis holen", systemImage: t.inCircle ? "tray" : "circle.circle")
                    }
                }
                Menu {
                    ForEach(Actions.Postpone.allCases) { p in
                        if p != .skip || t.repeatRule != nil { Button(p.rawValue) { Actions.postpone(t, p, in: ctx) } }
                    }
                } label: { Label("Verschieben", systemImage: "calendar.badge.clock") }
                Button { Actions.move(t); close() } label: {
                    Label("Nach \(t.area.other.title)", systemImage: t.area.other.symbol)
                }
            }
            Section {
                Button(role: .destructive) { Actions.delete(t, in: ctx); close() } label: {
                    Label("Aufgabe löschen", systemImage: "trash")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Aufgabe")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Fertig") { finish(t) } }
        }
    }
}

struct AppointmentDetailView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var all: [Appointment]
    let uid: String
    let close: () -> Void
    @State private var durText = ""

    var body: some View {
        NavigationStack {
            if let a = all.first(where: { $0.uid == uid }) {
                form(a)
            } else {
                ContentUnavailableView("Diesen Termin gibt es nicht mehr.", systemImage: "questionmark.circle")
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 380)
        #endif
    }

    @ViewBuilder private func form(_ a: Appointment) -> some View {
        @Bindable var a = a
        Form {
            Section {
                TextField("Titel", text: $a.title, axis: .vertical).font(.title3.weight(.semibold))
                TextField("Notizen", text: $a.body, axis: .vertical).lineLimit(3...12)
            }
            Section {
                DatePicker("Tag", selection: Binding<Date>(get: { Day.date(a.day) }, set: { a.day = Day.key($0) }), displayedComponents: .date)
                Toggle("Uhrzeit", isOn: $a.time.isSet(default: "09:00"))
                if a.time != nil {
                    DatePicker("Beginn", selection: $a.time.timeDate(on: a.day), displayedComponents: .hourAndMinute)
                    Picker("Erinnern", selection: remindBinding(off: $a.remindOff, before: $a.remindBefore)) {
                        ForEach(Notifications.choices) { Text($0.title).tag($0.id) }
                    }
                }
                LabeledContent("Dauer") {
                    TextField("z. B. 60 oder 1:30", text: $durText)
                        .multilineTextAlignment(.trailing)
                        .onAppear { durText = Dur.field(a.duration) }
                        .onSubmit { a.duration = Dur.parse(durText) }
                }
            }
            Section {
                Button { Actions.move(a); close() } label: { Label("Nach \(a.area.other.title)", systemImage: a.area.other.symbol) }
            }
            Section {
                Button(role: .destructive) { Actions.delete(a, in: ctx); close() } label: { Label("Termin löschen", systemImage: "trash") }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Termin")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Fertig") { a.duration = Dur.parse(durText); Notifications.reschedule(ctx); close() }
            }
        }
    }
}
