import SwiftUI
import SwiftData


/// One element on the radar, independent of how it is drawn.
struct RadarItem: Identifiable, Hashable {
    let id: String
    let sel: Selection
    let title: String
    let time: String?
    let rho: Double        // 0 = centre (jetzt) … 1 = edge (später)
    let ang: Double
    let dated: Bool
    let running: Bool
    let repeats: Bool
    var ring: Int { Theme.ring(rho) }
}

/// stable pseudo-random angle per item
func radarAngle(_ uid: String) -> Double {
    var h: UInt64 = 1469598103934665603
    for b in uid.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
    return Double(h % 3600) / 3600 * 2 * .pi
}

@MainActor
func radarItems(tasks: [PlanTask], appts: [Appointment], area: Area, now: Date) -> [RadarItem] {
    let today = Day.key(now)
    var items: [RadarItem] = []
    for t in tasks where t.area == area && !t.done && t.inRadar {
        if let d = t.due {
            items.append(RadarItem(id: t.uid, sel: .task(t.uid), title: t.title, time: d == today ? t.dueTime : nil,
                                   rho: d < today ? 0.02 : radarRho(day: d, time: t.dueTime, now: now), ang: radarAngle(t.uid),
                                   dated: true, running: t.timerStart != nil, repeats: t.repeatRule != nil))
        } else if let x = t.posX, let y = t.posY {
            items.append(RadarItem(id: t.uid, sel: .task(t.uid), title: t.title, time: nil, rho: min(0.97, hypot(x, y)), ang: atan2(y, x),
                                   dated: false, running: t.timerStart != nil, repeats: false))
        } else {
            items.append(RadarItem(id: t.uid, sel: .task(t.uid), title: t.title, time: nil, rho: 0.87, ang: radarAngle(t.uid),
                                   dated: false, running: t.timerStart != nil, repeats: false))
        }
    }
    for a in appts where a.area == area && a.day >= today {
        let end = Day.at(a.day, a.time).addingTimeInterval(Double((a.duration ?? 60) * 60))
        if a.day == today && a.time != nil && end < now { continue }
        items.append(RadarItem(id: a.uid, sel: .appointment(a.uid), title: a.title, time: a.day == today ? a.time : nil,
                               rho: radarRho(day: a.day, time: a.time, now: now), ang: radarAngle(a.uid), dated: true, running: false, repeats: false))
    }
    return items.sorted { $0.rho < $1.rho }
}

/// Moves an undated task one ring inward (-1) or outward (+1), keeping its angle.
@MainActor
func shiftRing(_ uid: String, by step: Int, tasks: [PlanTask]) {
    guard let t = tasks.first(where: { $0.uid == uid }), t.due == nil else { return }
    let x = t.posX ?? cos(radarAngle(uid)) * 0.87, y = t.posY ?? sin(radarAngle(uid)) * 0.87
    let ring = max(0, min(3, Theme.ring(hypot(x, y)) + step))
    let mid = [0.13, 0.385, 0.635, 0.87][ring]
    let a = atan2(y, x)
    t.posX = cos(a) * mid; t.posY = sin(a) * mid
}

/// The four rings: soft depth inside each ring, a fine gap in the background colour between them
/// (as in the app icon), and a quiet shadow under the whole disk.
struct Rings: View {
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach((0..<4).reversed(), id: \.self) { i in
                    let d = side * Theme.ringMax[i]
                    Circle()
                        .fill(RadialGradient(colors: [Theme.ringColor[i].mix(.white, 0.10), Theme.ringColor[i]],
                                             center: .center, startRadius: 0, endRadius: d / 2))
                        .overlay(Circle().strokeBorder(.white.opacity(0.10), lineWidth: 1))
                        .frame(width: d, height: d)
                        .background(Circle().fill(Color.ringGap).frame(width: d + 4, height: d + 4).opacity(i == 3 ? 0 : 1))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .compositingGroup()
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

extension Color {
    /// The gap between the rings: the page background, so the rings read as separate bands.
    static var ringGap: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// Simple mix with another colour (0 = self, 1 = other).
    func mix(_ other: Color, _ t: Double) -> Color {
        #if os(iOS)
        let a = UIColor(self), b = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1); b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        #else
        guard let a = NSColor(self).usingColorSpace(.sRGB), let b = NSColor(other).usingColorSpace(.sRGB) else { return self }
        let r1 = a.redComponent, g1 = a.greenComponent, b1 = a.blueComponent, r2 = b.redComponent, g2 = b.greenComponent, b2 = b.blueComponent
        #endif
        let k = CGFloat(t)
        return Color(.sRGB, red: Double(r1 + (r2 - r1) * k), green: Double(g1 + (g2 - g1) * k), blue: Double(b1 + (b2 - b1) * k))
    }
}

/// Small coloured mark for a ring, used in list headers.
struct RingMark: View {
    let ring: Int
    var body: some View {
        Circle().fill(Theme.ringColor[ring]).frame(width: 10, height: 10)
            .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
    }
}

/// Native list of radar items, grouped by ring. Used below or beside the circle.
struct RingList: View {
    @Query private var tasks: [PlanTask]
    let items: [RadarItem]
    var only: Int? = nil
    var highlighted: String? = nil
    let select: (Selection) -> Void

    var body: some View {
        ForEach(0..<4) { ring in
            let list = items.filter { $0.ring == ring }
            if (only == nil || only == ring) && !list.isEmpty {
                Section {
                    ForEach(list) { it in row(it) }
                } header: {
                    HStack(spacing: 8) {     // rings are not named on screen (Stefan, 9.12.2026): colour only
                        RingMark(ring: ring)
                        Spacer()
                        Text("\(list.count)").monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Theme.ringName[ring]), \(list.count)")
                }
            }
        }
    }

    private func row(_ it: RadarItem) -> some View {
        Button { select(it.sel) } label: {
            HStack(spacing: 10) {
                Image(systemName: it.sel.isAppointment ? "calendar" : (it.running ? "stopwatch" : "circle"))
                    .foregroundStyle(it.running ? Theme.ember : Color.secondary)
                Text(it.title).foregroundStyle(.primary).lineLimit(2)
                Spacer(minLength: 8)
                if let t = it.time { Text(t).monospacedDigit().foregroundStyle(.secondary) }
                if it.repeats { Image(systemName: "repeat").font(.footnote).foregroundStyle(.secondary) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(highlighted == it.id ? Theme.ringColor[it.ring].opacity(0.18) : nil)
        .swipeActions(edge: .leading) {
            if !it.dated && it.ring > 0 {
                Button { shiftRing(it.id, by: -1, tasks: tasks) } label: { Label("Näher", systemImage: "arrow.down.forward.and.arrow.up.backward") }
                    .tint(Theme.ember)
            }
        }
        .swipeActions(edge: .trailing) {
            if !it.dated && it.ring < 3 {
                Button { shiftRing(it.id, by: 1, tasks: tasks) } label: { Label("Später", systemImage: "arrow.up.backward.and.arrow.down.forward") }
                    .tint(Theme.ink)
            }
        }
    }
}

extension Selection {
    var isAppointment: Bool { if case .appointment = self { return true } else { return false } }
}

// MARK: - Pane

/// The circle pane. iPhone: circle on top, the native list of its rings below.
/// Mac and iPad: circle on the left, list on the right.
struct CirclePane: View {
    @Query private var tasks: [PlanTask]
    @Query private var appts: [Appointment]
    let area: Area
    let select: (Selection) -> Void
    @State private var ring: Int?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var wide: Bool {
        #if os(iOS)
        return sizeClass == .regular
        #else
        return true
        #endif
    }

    var body: some View {
        #if os(iOS)
        if wide { lens } else { OrbitPane(select: select) }
        #else
        lens
        #endif
    }

    private var lens: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tl in
            let items = radarItems(tasks: tasks, appts: appts, area: area, now: tl.date)
            wideLayout(items)
        }
        .safeAreaInset(edge: .bottom) { RunningTimer(select: select) }
        .navigationTitle("Kreis")
        #if os(macOS)
        .navigationSubtitle(Day.longText(Day.today()))
        #else
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var hint: Text {
        #if os(macOS)
        Text("Mit der Maus über den Kreis fahren: die Lupe zeigt die Titel gross. Eine Aufgabe in einen anderen Ring ziehen, um sie zu verschieben.")
        #else
        Text("Finger auf den Kreis legen: die Lupe zeigt die Titel gross. Kurz stillhalten hebt eine Aufgabe an, dann in einen anderen Ring ziehen.")
        #endif
    }

    /// Filter bar for the list: all rings or one, as colour dots (rings are not named on screen).
    private var filterBar: some View {
        HStack(spacing: 10) {
            Button { withAnimation { ring = nil } } label: {
                Text("Alle").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(ring == nil ? Color.primary.opacity(0.12) : .clear))
            }
            .accessibilityAddTraits(ring == nil ? .isSelected : [])
            ForEach(0..<4, id: \.self) { r in
                Button { withAnimation { ring = r } } label: {
                    Circle().fill(Theme.ringColor[r])
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
                        .padding(6)
                        .background(Circle().strokeBorder(Theme.ringColor[r], lineWidth: ring == r ? 2 : 0))
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Theme.ringName[r])
                .accessibilityAddTraits(ring == r ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
    }

    private func wideLayout(_ items: [RadarItem]) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 16) {
                LensCircle(items: items, select: select)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                hint.font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 520)
            }
            .padding(24)
            List {
                Section { filterBar }
                RingList(items: items, only: ring, select: select)
            }
            .frame(width: 340)
        }
    }
}
