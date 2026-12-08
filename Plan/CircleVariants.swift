import SwiftUI
import SwiftData

// Three ways to show the circle. Chosen with @AppStorage("circleStyle"): "A", "B" or "C".
// Rules for all: nothing overlaps, nothing leaves the circle, text is never broken
// inside a word, type size inside the circle is capped.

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
                    HStack(spacing: 8) {
                        RingMark(ring: ring)
                        Text(Theme.ringName[ring])
                        Spacer()
                        Text("\(list.count)").monospacedDigit()
                    }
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

// MARK: - A: Punkte

/// Every element is a small dot on its ring. Touching or scrubbing shows its title in the centre.
struct DotsCircle: View {
    @Query private var tasks: [PlanTask]
    let items: [RadarItem]
    @Binding var highlighted: String?
    let select: (Selection) -> Void
    @State private var drag: (id: String, at: CGPoint)?

    struct Dot { let item: RadarItem; let p: CGPoint }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let r = side / 2
            let mid = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let dots = place(r: r, mid: mid)
            ZStack {
                Rings()
                ForEach(dots, id: \.item.id) { d in
                    let on = highlighted == d.item.id
                    let p = drag?.id == d.item.id ? drag!.at : d.p
                    Circle()
                        .fill(d.item.ring >= 2 ? Theme.paper : Theme.ink)
                        .frame(width: on ? 16 : 9, height: on ? 16 : 9)
                        .overlay(Circle().strokeBorder(d.item.ring >= 2 ? Theme.ink.opacity(0.0) : Theme.paper.opacity(0.9), lineWidth: on ? 3 : 1.5))
                        .shadow(color: .black.opacity(on ? 0.25 : 0), radius: 3, y: 1)
                        .position(p)
                        .accessibilityElement()
                        .accessibilityLabel(d.item.title)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { select(d.item.sel) }
                }
                if let h = highlighted, let it = items.first(where: { $0.id == h }) {
                    Button { select(it.sel) } label: {
                        VStack(spacing: 2) {
                            Text(Theme.ringName[it.ring].uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            Text(it.title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).lineLimit(3)
                            if let t = it.time { Text(t).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .frame(maxWidth: side * 0.46)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .position(mid)
                }
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard let near = nearest(v.startLocation, dots) else { return }
                    if drag == nil { highlighted = near.item.id }
                    // a dot of an undated task follows the finger after a short move
                    if !near.item.dated && hypot(v.translation.width, v.translation.height) > 8 {
                        drag = (near.item.id, CGPoint(x: near.p.x + v.translation.width, y: near.p.y + v.translation.height))
                    }
                }
                .onEnded { v in
                    if let d = drag, let t = tasks.first(where: { $0.uid == d.id }) {
                        var x = (d.at.x - mid.x) / r, y = (d.at.y - mid.y) / r
                        let len = hypot(x, y); if len > 0.95 { x *= 0.95 / len; y *= 0.95 / len }
                        t.posX = Double(x); t.posY = Double(y)
                    }
                    drag = nil
                })
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func nearest(_ p: CGPoint, _ dots: [Dot]) -> Dot? {
        dots.min { hypot($0.p.x - p.x, $0.p.y - p.y) < hypot($1.p.x - p.x, $1.p.y - p.y) }
            .flatMap { hypot($0.p.x - p.x, $0.p.y - p.y) < 30 ? $0 : nil }
    }

    /// Dots keep their distance to the centre (their time) and move along the ring until they have room.
    private func place(r: CGFloat, mid: CGPoint) -> [Dot] {
        var out: [Dot] = []
        for it in items {
            let rr = CGFloat(min(0.95, max(0.06, it.rho))) * r
            var best = CGPoint.zero
            for k in 0..<48 {
                let a = it.ang + Double(k % 2 == 0 ? k / 2 : -(k + 1) / 2) * (12.0 / Double(max(rr, 1)))
                let p = CGPoint(x: mid.x + rr * cos(a), y: mid.y + rr * sin(a))
                if k == 0 { best = p }
                if !out.contains(where: { hypot($0.p.x - p.x, $0.p.y - p.y) < 12 }) { best = p; break }
            }
            out.append(Dot(item: it, p: best))
        }
        return out
    }
}

// MARK: - B: Fokus

/// Only the few most urgent items, short and never overlapping; the outer rings show a count.
/// Tapping a ring filters the list.
struct FocusCircle: View {
    let items: [RadarItem]
    @Binding var ring: Int?
    let select: (Selection) -> Void

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let r = side / 2
            let mid = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let near = items.filter { $0.ring <= 1 }
            let focus = Array(near.prefix(5))
            let more = near.count - focus.count
            ZStack {
                Rings()
                    .opacity(1)
                // counts on the two outer rings, at the top of their band
                ForEach([2, 3], id: \.self) { i in
                    let n = items.filter { $0.ring == i }.count
                    let y = mid.y - r * CGFloat((Theme.ringMax[i - 1] + Theme.ringMax[i]) / 2)
                    Text(n == 0 ? Theme.ringName[i] : "\(n) · \(Theme.ringName[i])")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Theme.lightInk)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(.black.opacity(ring == i ? 0.25 : 0)))
                        .position(x: mid.x, y: y)
                }
                // the focus list in the warm centre
                VStack(spacing: 6) {
                    ForEach(focus) { it in
                        Button { select(it.sel) } label: {
                            HStack(spacing: 6) {
                                if let t = it.time { Text(t).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.7)) }
                                Text(it.title).lineLimit(1).truncationMode(.tail)
                            }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Theme.paper.opacity(it.ring == 0 ? 0.85 : 0.7)))
                        }
                        .buttonStyle(.plain)
                    }
                    if more > 0 {
                        Text("+ \(more) weitere").font(.caption2.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.75))
                    }
                    if focus.isEmpty {
                        Text("Nichts dringend").font(.footnote.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.7))
                    }
                }
                .frame(maxWidth: side * 0.46)
                .position(mid)
            }
            .contentShape(Circle())
            .onTapGesture { p in
                let d = hypot(p.x - mid.x, p.y - mid.y) / r
                guard d <= 1 else { return }
                let i = Theme.ring(Double(d))
                ring = ring == i ? nil : i
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - C: Zoom

/// Normal: every item is a dot on its ring (like A). Tapping a ring zooms into it:
/// the ring fills the whole circle and only its items appear as readable titles that never overlap.
/// Back with a tap in the middle.
struct ZoomCircle: View {
    let items: [RadarItem]
    @Binding var ring: Int?
    let select: (Selection) -> Void

    struct Chip { let item: RadarItem; let p: CGPoint; let w: CGFloat }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let r = side / 2
            let mid = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                if let i = ring {
                    zoomed(i, r: r, mid: mid, side: side)
                        .transition(.scale(scale: Theme.ringMax[i] * 0.9).combined(with: .opacity))
                } else {
                    overview(r: r, mid: mid)
                        .transition(.opacity)
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: ring)
        }
        .aspectRatio(1, contentMode: .fit)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func overview(r: CGFloat, mid: CGPoint) -> some View {
        let labels = labelRects(r: r, mid: mid)
        let dots = placeDots(r: r, mid: mid, avoid: labels.map(\.rect))
        return ZStack {
            Rings()
            ForEach(dots, id: \.0.id) { it, p in
                Circle().fill(it.ring >= 2 ? Theme.paper : Theme.ink)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder((it.ring >= 2 ? Theme.ink : Theme.paper).opacity(0.35), lineWidth: 1))
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .position(p)
            }
            // the ring names, quiet, in each band at the top; dots keep away from them
            ForEach(labels, id: \.ring) { l in
                Text(l.text)
                    .font(.system(size: 10, weight: .semibold)).tracking(1.1)
                    .foregroundStyle(l.ring >= 2 ? Theme.lightInk.opacity(0.75) : Theme.ink.opacity(0.65))
                    .fixedSize()
                    .position(x: l.rect.midX, y: l.rect.midY)
            }
        }
        .contentShape(Circle())
        .onTapGesture { p in
            let d = hypot(p.x - mid.x, p.y - mid.y) / r
            guard d <= 1 else { return }
            ring = Theme.ring(Double(d))
        }
    }

    struct RingLabel { let ring: Int; let text: String; let rect: CGRect }

    private func labelRects(r: CGFloat, mid: CGPoint) -> [RingLabel] {
        (0..<4).map { i in
            let inner = i == 0 ? 0 : Theme.ringMax[i - 1]
            let band = CGFloat((inner + Theme.ringMax[i]) / 2) * r
            let text = Theme.ringName[i].uppercased()
            let w = CGFloat(text.count) * 7.6 + 6, h: CGFloat = 16
            let y = i == 0 ? mid.y : mid.y - band
            return RingLabel(ring: i, text: text, rect: CGRect(x: mid.x - w / 2, y: y - h / 2, width: w, height: h))
        }
    }

    /// Dots stay in their ring band, move along it until they touch neither another dot nor a label.
    private func placeDots(r: CGFloat, mid: CGPoint, avoid: [CGRect]) -> [(RadarItem, CGPoint)] {
        var out: [(RadarItem, CGPoint)] = []
        let blocked = avoid.map { $0.insetBy(dx: -6, dy: -6) }
        for it in items {
            let inner = CGFloat(it.ring == 0 ? 0 : Theme.ringMax[it.ring - 1]) * r
            let outer = CGFloat(Theme.ringMax[it.ring]) * r
            let want = min(outer - 7, max(inner + 7, CGFloat(it.rho) * r))
            var best: CGPoint?
            search: for dr in [0, 6, -6, 12, -12, 18, -18] as [CGFloat] {
                let rr = min(outer - 7, max(inner + 7, want + dr))
                guard rr > 0 else { continue }
                for k in 0..<60 {
                    let a = it.ang + Double(k % 2 == 0 ? k / 2 : -(k + 1) / 2) * (11.0 / Double(rr))
                    let p = CGPoint(x: mid.x + rr * cos(a), y: mid.y + rr * sin(a))
                    if blocked.contains(where: { $0.contains(p) }) { continue }
                    if out.contains(where: { hypot($0.1.x - p.x, $0.1.y - p.y) < 12 }) { continue }
                    best = p; break search
                }
            }
            out.append((it, best ?? CGPoint(x: mid.x + want * cos(it.ang), y: mid.y + want * sin(it.ang))))
        }
        return out
    }

    private func zoomed(_ i: Int, r: CGFloat, mid: CGPoint, side: CGFloat) -> some View {
        let list = items.filter { $0.ring == i }
        let (chips, hidden) = place(list, ring: i, r: r, mid: mid)
        let light = i >= 2
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [Theme.ringColor[i].mix(.white, 0.10), Theme.ringColor[i]], center: .center, startRadius: 0, endRadius: r))
                .overlay(Circle().strokeBorder(.white.opacity(0.10), lineWidth: 1))
            ForEach(chips, id: \.item.id) { c in
                Button { select(c.item.sel) } label: {
                    HStack(spacing: 5) {
                        if let t = c.item.time { Text(t).monospacedDigit().opacity(0.7) }
                        Text(c.item.title).lineLimit(1).truncationMode(.tail)
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(light ? Theme.lightInk : Theme.ink)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .frame(width: c.w)
                    .fixedSize(horizontal: false, vertical: true)
                    .appleGlass(light: light)
                }
                .buttonStyle(.plain)
                .position(c.p)
            }
            Button { ring = nil } label: {
                VStack(spacing: 2) {
                    Image(systemName: "chevron.backward.circle.fill").font(.title2)
                    Text(Theme.ringName[i]).font(.caption.weight(.semibold))
                    if hidden > 0 { Text("+ \(hidden) in der Liste").font(.caption2) }
                }
                .foregroundStyle(light ? Theme.lightInk : Theme.ink)
                .padding(8)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.escape, modifiers: [])
            .position(mid)
            .accessibilityLabel("Zurück zum ganzen Kreis")
        }
        .frame(width: side, height: side)
        .position(mid)
    }

    /// Titles in rows across the disk, most urgent at the top. Each row is as wide as the circle there,
    /// so nothing leaves the circle; a row takes as many titles as fit side by side, nothing overlaps.
    private func place(_ list: [RadarItem], ring i: Int, r: CGFloat, mid: CGPoint) -> ([Chip], Int) {
        let h: CGFloat = 28, gap: CGFloat = 8, rowStep: CGFloat = 34
        let usable = r * 0.93
        var ys: [CGFloat] = []
        // rows in pairs above and below the back button, which owns the middle
        var y = 40 + h / 2 + 3
        while y + h / 2 <= usable - 6 { ys.append(-y); ys.append(y); y += rowStep }
        func width(_ it: RadarItem) -> CGFloat {
            CGFloat(it.title.count) * 7.4 + 24 + (it.time == nil ? 0 : 44)
        }
        // the rows near the middle are the widest: use as many of them as needed, then read them top to bottom
        let wide = ys.sorted { abs($0) < abs($1) }
        let need = fill(list, rows: wide, usable: usable, h: h, gap: gap, width: width).used
        let rows = Array(wide.prefix(max(need, 1))).sorted()
        let (chips, hidden, _) = fill(list, rows: rows, usable: usable, h: h, gap: gap, width: width, mid: mid)
        return (chips, hidden)
    }

    private func fill(_ list: [RadarItem], rows ys: [CGFloat], usable: CGFloat, h: CGFloat, gap: CGFloat,
                      width: (RadarItem) -> CGFloat, mid: CGPoint = .zero) -> (chips: [Chip], hidden: Int, used: Int) {
        var chips: [Chip] = []
        var rest = list
        var usedRows = 0
        for y in ys where !rest.isEmpty {
            let edge = abs(y) + h / 2
            let half = sqrt(max(0, usable * usable - edge * edge)) - 6
            guard half > 50 else { continue }
            var row: [(RadarItem, CGFloat)] = []
            var used: CGFloat = 0
            // whole titles first, in order of urgency; a title that does not fit waits for a wider row
            var k = 0
            while k < rest.count {
                let w = width(rest[k])
                let need = used + (row.isEmpty ? 0 : gap) + w
                if need <= 2 * half { row.append((rest[k], w)); used = need; rest.remove(at: k) } else { k += 1 }
            }
            if row.isEmpty && 2 * half >= 120 {
                // a very long title: take the full row and end it with …
                row.append((rest.removeFirst(), 2 * half)); used = 2 * half
            }
            if !row.isEmpty { usedRows = ys.firstIndex(of: y)! + 1 }
            var x = mid.x - used / 2
            for (it, w) in row {
                chips.append(Chip(item: it, p: CGPoint(x: x + w / 2, y: mid.y + y), w: w))
                x += w + gap
            }
        }
        return (chips, rest.count, usedRows)
    }
}

// MARK: - Pane

/// The circle pane: picks the variant and lays out circle and list for iPhone and Mac.
struct CirclePane: View {
    @Query private var tasks: [PlanTask]
    @Query private var appts: [Appointment]
    @AppStorage("circleStyle") private var style = "C"
    let area: Area
    let select: (Selection) -> Void
    @State private var highlighted: String?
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
        TimelineView(.periodic(from: .now, by: 60)) { tl in
            let items = radarItems(tasks: tasks, appts: appts, area: area, now: tl.date)
            Group {
                switch style {
                case "H": HorizonView(items: items, select: select)
                case "D": DialView(items: items, select: select)
                case "L": LensView(items: items, select: select)
                default: if wide { wideLayout(items) } else { narrowLayout(items) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { RunningTimer(select: select) }
        #if DEBUG
        .onAppear { if UserDefaults.standard.object(forKey: "zoomRing") != nil { ring = UserDefaults.standard.integer(forKey: "zoomRing") } }
        #endif
        .navigationTitle("Kreis")
        #if os(macOS)
        .navigationSubtitle(Day.longText(Day.today()))
        #else
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder private func circle(_ items: [RadarItem]) -> some View {
        switch style {
        case "B": FocusCircle(items: items, ring: $ring, select: select)
        case "C": ZoomCircle(items: items, ring: $ring, select: select)
        default: DotsCircle(items: items, highlighted: $highlighted, select: select)
        }
    }

    private var filterRing: Int? { style == "A" ? nil : ring }

    /// Native filter bar: the whole circle or one ring. Same state as tapping a ring.
    private var filterBar: some View {
        Picker("Ring", selection: Binding(get: { ring ?? -1 }, set: { v in
            withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { ring = v < 0 ? nil : v }
        })) {
            Text("Alle").tag(-1)
            Text("Jetzt").tag(0)
            Text("Heute").tag(1)
            Text("Woche").tag(2)
            Text("Später").tag(3)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private func narrowLayout(_ items: [RadarItem]) -> some View {
        List {
            Section {
                filterBar
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                circle(items)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            RingList(items: items, only: filterRing, highlighted: highlighted, select: select)
        }
        #if os(iOS)
        .listSectionSpacing(.compact)
        #endif
        .contentMargins(.top, 4, for: .scrollContent)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func wideLayout(_ items: [RadarItem]) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 20) {
                filterBar.frame(maxWidth: 520)
                circle(items)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(24)
            List {
                RingList(items: items, only: filterRing, highlighted: highlighted, select: select)
            }
            .frame(width: 340)
        }
    }
}

extension View {
    /// Apple's own Liquid Glass (iOS 26 / macOS 26), interactive like system buttons;
    /// on older systems a quiet capsule.
    @ViewBuilder func appleGlass(light: Bool) -> some View {
        if #available(iOS 26, macOS 26, *) {
            self.glassEffect(.regular.interactive(), in: .capsule)
                .environment(\.colorScheme, light ? .dark : .light) // the same glass on every chip of a ring
        } else {
            self.background(Capsule().fill((light ? Color.white : Theme.paper).opacity(light ? 0.14 : 0.7)))
        }
    }
}
