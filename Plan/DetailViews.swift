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
                TitleField(text: $t.title)
                NotesEditor(text: $t.body).id(t.uid)    // closed again for every task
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

            // done / open again, between the colours and the stopwatch (Stefan, 9.12.2026)
            Section {
                DoneButton(done: t.done, doneOn: t.doneOn, tint: Theme.area(t.area)) {
                    let title = t.title
                    if let u = Actions.toggle(t, in: ctx) { UndoDone.shared.show(uid: u, title: title) }
                    close()
                }
            }

            if !t.done {   // the stopwatch right under the colours (Stefan, 9.12.2026)
                Section { StopwatchButton(task: t, all: all) }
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
                TitleField(text: $a.title)
                NotesEditor(text: $a.body).id(a.uid)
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

/// Title of a task or appointment: left-aligned, full width, no row label (Mac forms otherwise put
/// "Titel" on the left and the text on the right). Stefan, 9.12.2026.
struct TitleField: View {
    @Binding var text: String
    var body: some View {
        TextField("Titel", text: $text, prompt: Text("Titel"), axis: .vertical)
            .labelsHidden()
            .textFieldStyle(.plain)
            .font(.title3.weight(.semibold))
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Titel")
    }
}

/// Notes as a real writing field: left-aligned, full width, about six lines high, grows with the text,
/// Return makes a new line.
struct NotesEditor: View {
    @Binding var text: String
    /// closed when the details open (Stefan, 9.12.2026); the caller resets it per task with .id
    @State private var open = false
    @FocusState private var writing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { open.toggle() }
                if open { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { writing = true } }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "note.text")
                        .foregroundStyle(.secondary)
                    if open {
                        Text("Notizen").foregroundStyle(.secondary)
                    } else {
                        Text(preview ?? "Notizen")
                            .foregroundStyle(preview == nil ? .tertiary : .secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .font(.body)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Notizen")
            .accessibilityValue(open ? "aufgeklappt" : (preview ?? "leer"))
            .accessibilityHint(open ? "Zuklappen" : "Aufklappen")
            if open { editor.transition(.opacity) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// first non-empty line of the notes
    private var preview: String? {
        // without a leading list mark ("- ", "• ", "* ")
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "-•* ")) }
            .first { !$0.isEmpty }
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .scrollDisabled(true)                    // grows with the text instead of scrolling inside
                .frame(minHeight: 132, alignment: .topLeading)
                .padding(.horizontal, editorInset)
                .focused($writing)
            if text.isEmpty {
                Text("Notizen")
                    .font(.body)
                    .foregroundStyle(.tertiary)
                    .padding(.top, placeholderTop)
                    .padding(.leading, placeholderLeading)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #if os(macOS)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.10)))
        #endif
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Notizen")
    }

    // TextEditor has its own text inset: line the placeholder up with the first character
    #if os(macOS)
    private let editorInset: CGFloat = 0
    private let placeholderTop: CGFloat = 0
    private let placeholderLeading: CGFloat = 5
    #else
    private let editorInset: CGFloat = -5
    private let placeholderTop: CGFloat = 8
    private let placeholderLeading: CGFloat = 0
    #endif
}

/// Details: the stopwatch as symbols only (Stefan, 9.12.2026): ▶ start; running ⏸ and ⏹; paused ▶ (go on) and ⏹.
/// The time is the whole time spent on the task, like on the lock screen.
struct StopwatchButton: View {
    @Environment(\.modelContext) private var ctx
    @Bindable var task: PlanTask
    let all: [PlanTask]
    @AppStorage("pausedUID") private var pausedUID = ""
    @AppStorage("pausedSeconds") private var pausedSeconds = 0.0

    var body: some View {
        let start = task.timerStart
        let paused = start == nil && pausedUID == task.uid
        let running = start != nil
        HStack(spacing: 12) {
            // the stopwatch symbol says what this row is, without words
            Image(systemName: "stopwatch")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ember.opacity(running ? 1 : 0.55))
                .symbolEffect(.pulse, options: .repeating, isActive: running)
                .frame(width: 30)
                .accessibilityHidden(true)
            Group {
                if running, let since = Actions.focusSince(task, in: ctx) {
                    Text(timerInterval: since...Date.distantFuture, countsDown: false)
                        .foregroundStyle(Theme.ember)
                } else if paused {
                    Text(Self.clock(pausedSeconds))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("pausiert, \(Self.clock(pausedSeconds))")
                } else {
                    // at rest: the time booked so far, dimmed (0:00 when none)
                    Text(Self.clock(Double(Actions.spent(task, in: ctx) * 60)))
                        .foregroundStyle(.tertiary)
                }
            }
            .font(.title3.weight(.semibold).monospacedDigit())
            Spacer(minLength: 8)
            if running || paused {
                symbol("Stopp", "stop.fill") { Actions.endTimer(task, in: ctx) }
            }
            if running {
                symbol("Pause", "pause.fill") { Actions.pauseTimer(task, in: ctx) }
            } else {
                symbol(paused ? "Weiter" : "Start", "play.fill") { Actions.startTimer(task, all: all, in: ctx) }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Capsule().fill(Theme.ember.opacity(running ? 0.12 : 0.07)))
        .overlay(Capsule().strokeBorder(Theme.ember.opacity(running ? 0.45 : 0.22), lineWidth: 1))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Stoppuhr")
        .animation(.snappy, value: start)
        .animation(.snappy, value: paused)
    }

    private func symbol(_ name: String, _ image: String, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { act() } } label: {
            Image(systemName: image)
                .font(.title2)
                .foregroundStyle(Theme.ember)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.ember.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    static func clock(_ sec: Double) -> String {
        let s = Int(sec)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Mark done, as an action with a verb (Stefan, 9.12.2026: «verwirrlich»). Open: a filled button
/// «Als erledigt markieren». Done: a status line «Erledigt heute» (not a button) and a quiet
/// «Wieder öffnen» below it.
struct DoneButton: View {
    let done: Bool
    let doneOn: String?
    let tint: Color
    let act: () -> Void
    @State private var ticked = false

    var body: some View {
        if done { doneState } else { openState }
    }

    private var openState: some View {
        Button {
            guard !ticked else { return }
            withAnimation(.snappy) { ticked = true }      // the tick fills first, then the details close
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { act() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: ticked ? "checkmark.circle.fill" : "checkmark")
                    .font(.body.weight(.bold))
                    .contentTransition(.symbolEffect(.replace))
                Text("Als erledigt markieren")
                    .font(.body.weight(.semibold))
            }
            .foregroundStyle(Color(light: 0xFFFFFF, dark: 0x1B1F2B))   // white on the dark tint, ink on the light dark-mode tint (contrast ≥ 4.5:1)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Capsule().fill(tint))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: ticked) { _, now in now }
        .accessibilityLabel("Als erledigt markieren")
    }

    private var doneState: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(tint)
                Text(Self.status(doneOn))
                    .font(.body.weight(.semibold))
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Button(action: act) {
                Text("Wieder öffnen")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().strokeBorder(tint.opacity(0.5), lineWidth: 1))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Die Aufgabe ist danach wieder offen.")
        }
    }

    /// «Erledigt heute», «Erledigt gestern», «Erledigt am Mo 7.12.»
    static func status(_ day: String?) -> String {
        guard let d = day else { return "Erledigt" }
        let t = Day.text(d)
        return t == "Heute" || t == "Gestern" ? "Erledigt " + t.lowercased() : "Erledigt am " + t
    }
}

/// After «Als erledigt markieren»: a short note with «Rückgängig» (6 s), on every device.
@MainActor @Observable
final class UndoDone {
    static let shared = UndoDone()
    struct Item: Equatable { let uid: String; let title: String; let id = UUID() }
    var item: Item?

    func show(uid: String, title: String) {
        let it = Item(uid: uid, title: title)
        withAnimation(.snappy) { item = it }
        var secs = 6.0
        #if DEBUG
        if UserDefaults.standard.double(forKey: "undoSeconds") > 0 { secs = UserDefaults.standard.double(forKey: "undoSeconds") }
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + secs) { [weak self] in
            if self?.item == it { withAnimation(.snappy) { self?.item = nil } }
        }
    }

    func undo(in ctx: ModelContext) {
        guard let it = item else { return }
        if let t = Actions.task(uid: it.uid, in: ctx), t.done { Actions.toggle(t, in: ctx) }
        withAnimation(.snappy) { item = nil }
    }
}

struct UndoDoneToast: View {
    @Environment(\.modelContext) private var ctx
    let tint: Color
    var undo = UndoDone.shared
    var body: some View {
        if let it = undo.item {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(tint)
                Text("Erledigt: \(it.title)").lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Button("Rückgängig") { undo.undo(in: ctx) }
                    .font(.body.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .frame(maxWidth: 460)
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
        }
    }
}
