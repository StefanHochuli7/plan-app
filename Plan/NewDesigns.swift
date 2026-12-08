import SwiftUI
import SwiftData

// Three new directions for the circle (prototypes, switched with @AppStorage("circleStyle")):
// "H" Horizont, "D" Drehrad, "L" Lupe.
// In all three: press and hold a task, then drag it into another ring (haptics, the target ring lights up).
// Tasks with a date are placed by time and stay fixed.

// MARK: - shared

/// A lifted task while it is being dragged.
struct LiftState: Equatable {
    var id: String
    var title: String
    var loc: CGPoint
}

/// Puts an undated task into a ring, keeping its direction on the circle.
@MainActor
func moveToRing(_ uid: String, ring: Int, tasks: [PlanTask]) {
    guard let t = tasks.first(where: { $0.uid == uid }), t.due == nil else { return }
    let x = t.posX ?? cos(radarAngle(uid)) * 0.87, y = t.posY ?? sin(radarAngle(uid)) * 0.87
    let a = atan2(y, x)
    let mid = [0.13, 0.385, 0.635, 0.87][max(0, min(3, ring))]
    t.posX = cos(a) * mid; t.posY = sin(a) * mid
}

/// One placed title.
struct PlacedTitle: Identifiable {
    let item: RadarItem
    let rect: CGRect
    var id: String { item.id }
}

/// Lays titles out in horizontal rows inside a ring band (annulus) around `c`, clipped to `clip`.
/// Rows never leave the band, titles never overlap each other or `blocked`, words are never cut:
/// a title that is too long ends with "…" only if the row is at least `minW` wide.
func bandLayout(_ list: [RadarItem], c: CGPoint, inner: CGFloat, outer: CGFloat, clip: CGRect,
                upperOnly: Bool = false, rowH: CGFloat, step: CGFloat, gap: CGFloat, pad: CGFloat = 5,
                minW: CGFloat, width: (RadarItem) -> CGFloat, blocked: [CGRect] = []) -> (titles: [PlacedTitle], hidden: Int) {
    // candidate rows (screen y of the row centre)
    var ys: [CGFloat] = []
    var dy = -outer + rowH / 2 + pad
    let last = upperOnly ? -rowH / 2 - pad : outer - rowH / 2 - pad
    while dy <= last {
        let y = c.y + dy
        if y - rowH / 2 >= clip.minY && y + rowH / 2 <= clip.maxY { ys.append(y) }
        dy += step
    }
    // segments of each row that lie inside the band and the clip rect
    struct Seg { let y: CGFloat; let x0: CGFloat; let x1: CGFloat; var w: CGFloat { x1 - x0 } }
    var segs: [Seg] = []
    for y in ys {
        let d = abs(y - c.y)
        let far = d + rowH / 2, near = max(0, d - rowH / 2)
        guard far < outer else { continue }
        let xo = sqrt(outer * outer - far * far) - pad
        var parts: [(CGFloat, CGFloat)] = []
        if near >= inner { parts = [(-xo, xo)] } else {
            let xi = sqrt(inner * inner - near * near) + pad
            if xo > xi { parts = [(-xo, -xi), (xi, xo)] }
        }
        for (a, b) in parts {
            let x0 = max(c.x + a, clip.minX + pad), x1 = min(c.x + b, clip.maxX - pad)
            if x1 - x0 >= minW { segs.append(Seg(y: y, x0: x0, x1: x1)) }
        }
    }
    // widest segments first, so the most titles fit whole; then fill in order of urgency
    segs.sort { $0.w > $1.w }
    var rest = list
    var out: [PlacedTitle] = []
    for s in segs where !rest.isEmpty {
        var row: [(RadarItem, CGFloat)] = []
        var used: CGFloat = 0
        var k = 0
        while k < rest.count {
            let w = width(rest[k])
            let need = used + (row.isEmpty ? 0 : gap) + w
            if need <= s.w { row.append((rest[k], w)); used = need; rest.remove(at: k) } else { k += 1 }
        }
        if row.isEmpty { row.append((rest.removeFirst(), s.w)); used = s.w }
        var x = (s.x0 + s.x1) / 2 - used / 2
        for (it, w) in row {
            let r = CGRect(x: x, y: s.y - rowH / 2, width: w, height: rowH)
            if blocked.contains(where: { $0.intersects(r) }) { rest.insert(it, at: 0); continue }
            out.append(PlacedTitle(item: it, rect: r))
            x += w + gap
        }
    }
    return (out, rest.count)
}

/// The floating copy of a lifted task under the finger.
struct LiftedChip: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Capsule().fill(Theme.paper))
            .overlay(Capsule().strokeBorder(.white, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
            .scaleEffect(1.06)
            .frame(maxWidth: 260)
            .fixedSize()
    }
}

/// Gesture for one title: tap opens it, press-and-hold lifts it (undated only), drag moves it.
extension View {
    func liftable(_ it: RadarItem, space: String, lift: Binding<LiftState?>, onDrop: @escaping (RadarItem, CGPoint) -> Void,
                  onTap: @escaping () -> Void) -> some View {
        self
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .gesture(
                LongPressGesture(minimumDuration: 0.3)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(space)))
                    .onChanged { v in
                        guard !it.dated else { return }
                        if case .second(true, let d) = v {
                            if let d { lift.wrappedValue = LiftState(id: it.id, title: it.title, loc: d.location) }
                            else if lift.wrappedValue == nil { lift.wrappedValue = LiftState(id: it.id, title: it.title, loc: .zero) }
                        }
                    }
                    .onEnded { v in
                        if case .second(true, let d?) = v, !it.dated { onDrop(it, d.location) }
                        lift.wrappedValue = nil
                    }
            )
    }
}

/// Debug: show a lifted task above a target ring, for screenshots (-demoDrag <n> -demoDragTo <ring>).
@MainActor
func demoLift(_ items: [RadarItem], point: (Int) -> CGPoint) -> LiftState? {
    #if DEBUG
    let d = UserDefaults.standard
    guard d.object(forKey: "demoDrag") != nil else { return nil }
    let movable = items.filter { !$0.dated }
    guard !movable.isEmpty else { return nil }
    let it = movable[min(d.integer(forKey: "demoDrag"), movable.count - 1)]
    return LiftState(id: it.id, title: it.title, loc: point(d.integer(forKey: "demoDragTo")))
    #else
    return nil
    #endif
}

private func titleColor(_ ring: Int) -> Color { ring >= 2 ? Theme.lightInk : Theme.ink }

// MARK: - 1 Horizont

/// The rings rise like the sun from the bottom edge: Jetzt is the sun, Heute, Woche and Später are wide arcs above it.
/// Titles stand in readable rows inside their arc. Dragging up or down changes the ring. Made for the thumb.
struct HorizonView: View {
    @Query private var tasks: [PlanTask]
    let items: [RadarItem]
    let select: (Selection) -> Void
    @State private var lift: LiftState?
    @State private var drops = 0

    private let space = "horizont"

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let c = CGPoint(x: W / 2, y: H)
            let radii: [CGFloat] = [H * 0.31, H * 0.53, H * 0.74, max(W, H) * 2]
            let lay = layout(c: c, radii: radii, W: W, H: H)
            let target = lift.map { ringAt($0.loc, c: c, radii: radii) }
            ZStack(alignment: .topLeading) {
                arcs(c: c, radii: radii, W: W, H: H, target: target, hidden: lay.hidden)
                ForEach(lay.titles) { p in chip(p, c: c, radii: radii) }
                if let l = lift, l.loc != .zero {
                    LiftedChip(title: l.title).position(x: l.loc.x.clamped(to: min(140, W / 2)...max(W / 2, W - 140)), y: l.loc.y - 40)
                }
            }
            .coordinateSpace(name: space)
            .clipped()
            .onChange(of: geo.size, initial: true) { _, sz in
                guard sz.width > 0, lift == nil else { return }
                if let d = demoLift(items, point: { ring in
                    let inner = ring == 0 ? 0 : radii[ring - 1]
                    let outer = ring == 3 ? H : radii[ring]
                    return CGPoint(x: W * 0.58, y: H - (inner + outer) / 2)
                }) { lift = d }
            }
            .sensoryFeedback(.selection, trigger: target)
            .sensoryFeedback(.success, trigger: drops)
        }
    }

    private func ringAt(_ p: CGPoint, c: CGPoint, radii: [CGFloat]) -> Int {
        let d = hypot(p.x - c.x, p.y - c.y)
        return radii.firstIndex { d <= $0 } ?? 3
    }

    private func layout(c: CGPoint, radii: [CGFloat], W: CGFloat, H: CGFloat) -> (titles: [PlacedTitle], hidden: [Int]) {
        let clip = CGRect(x: 0, y: 26, width: W, height: H - 52)
        var all: [PlacedTitle] = []
        var hidden: [Int] = []
        for i in 0..<4 {
            let list = items.filter { $0.ring == i }
            let inner = i == 0 ? 0 : radii[i - 1]
            let (t, h) = bandLayout(list, c: c, inner: inner + 2, outer: radii[i] - 2, clip: clip, upperOnly: true,
                                    rowH: 30, step: 36, gap: 8, minW: 90,
                                    width: { CGFloat($0.title.count) * 7.4 + 28 + ($0.time == nil ? 0 : 42) + ($0.dated ? 17 : 0) })
            all += t; hidden.append(h)
        }
        return (all, hidden)
    }

    private func arcs(c: CGPoint, radii: [CGFloat], W: CGFloat, H: CGFloat, target: Int?, hidden: [Int]) -> some View {
        ZStack {
            ForEach((0..<4).reversed(), id: \.self) { i in
                let r = radii[i]
                Circle()
                    .fill(RadialGradient(colors: [Theme.ringColor[i].mix(.white, 0.12), Theme.ringColor[i]], center: .center,
                                         startRadius: i == 0 ? 0 : radii[i - 1], endRadius: min(r, H * 1.3)))
                    .overlay(Circle().fill(.white.opacity(target == i ? 0.16 : 0)))
                    .overlay(Circle().strokeBorder(.white.opacity(target == i ? 0.9 : 0), lineWidth: 2))
                    .frame(width: r * 2, height: r * 2)
                    .background(Circle().fill(Color.ringGap).frame(width: r * 2 + 4, height: r * 2 + 4).opacity(i == 3 ? 0 : 1))
                    .position(c)
            }
            // ring names on the horizon, left of the centre; Später at the top
            ForEach(0..<3, id: \.self) { i in
                let inner = i == 0 ? 0 : radii[i - 1]
                ringName(i, hidden: hidden[i]).position(x: c.x - (inner + radii[i]) / 2, y: H - 13)
            }
            ringName(3, hidden: hidden[3]).position(x: W / 2, y: 13)
        }
        .frame(width: W, height: H)
        .animation(.easeOut(duration: 0.15), value: target)
    }

    private func ringName(_ i: Int, hidden: Int) -> some View {
        Text(Theme.ringName[i].uppercased() + (hidden > 0 ? "  + \(hidden)" : ""))
            .font(.system(size: 10, weight: .semibold)).tracking(1.1)
            .foregroundStyle(titleColor(i).opacity(0.7))
            .fixedSize()
    }

    private func chip(_ p: PlacedTitle, c: CGPoint, radii: [CGFloat]) -> some View {
        let it = p.item
        return HStack(spacing: 5) {
            if it.dated { Image(systemName: it.sel.isAppointment ? "calendar" : "clock").font(.caption2).opacity(0.7) }
            if let t = it.time { Text(t).monospacedDigit().opacity(0.7) }
            Text(it.title).lineLimit(1).truncationMode(.tail)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(titleColor(it.ring))
        .padding(.horizontal, 12)
        .frame(width: p.rect.width, height: p.rect.height)
        .appleGlass(light: it.ring >= 2)
        .opacity(lift?.id == it.id ? 0.25 : 1)
        .liftable(it, space: space, lift: $lift, onDrop: { it, pt in drop(it, at: pt, c: c, radii: radii) }, onTap: { select(it.sel) })
        .position(x: p.rect.midX, y: p.rect.midY)
    }

    private func drop(_ it: RadarItem, at p: CGPoint, c: CGPoint, radii: [CGFloat]) {
        let r = ringAt(p, c: c, radii: radii)
        guard r != it.ring else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { moveToRing(it.id, ring: r, tasks: tasks) }
        drops += 1
    }
}

extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(max(self, r.lowerBound), r.upperBound) }
}

// MARK: - 2 Drehrad

/// A big dial, cut by the right edge, turned with the thumb. It has eight segments (the four rings twice),
/// so all four are always in reach. The segment at the marker shows its tasks on the left;
/// dragging a task onto another segment moves it there.
struct DialView: View {
    @Query private var tasks: [PlanTask]
    let items: [RadarItem]
    let select: (Selection) -> Void
    @State private var turn: Double = -22.5      // committed rotation in degrees (Jetzt at the marker)
    @State private var live: Double = 0          // rotation during the thumb gesture
    @State private var lift: LiftState?
    @State private var drops = 0

    private let space = "drehrad"
    private let seg = 45.0

    /// ring at the marker (pointing left, 180°)
    private func ringAt(angle deg: Double) -> Int {
        // segment k covers [k*45 + rot, (k+1)*45 + rot)
        let local = ((deg - (turn + live)).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Int(local / seg) % 4
    }
    private var selected: Int { ringAt(angle: 180) }

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let R = min(H * 0.47, W * 0.45)
            let c = CGPoint(x: W - R * 0.02, y: H / 2)
            let target: Int? = lift.flatMap { l in
                hypot(l.loc.x - c.x, l.loc.y - c.y) <= R ? ringAt(angle: Double(atan2(l.loc.y - c.y, l.loc.x - c.x)) * 180 / .pi) : nil
            }
            ZStack(alignment: .topLeading) {
                list(width: c.x - R - 12, H: H)
                wheel(c: c, R: R, target: target, W: W)
                // marker
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.ringColor[selected])
                    .position(x: c.x - R - 10, y: c.y)
                if let l = lift, l.loc != .zero {
                    LiftedChip(title: l.title).position(x: l.loc.x.clamped(to: min(140, W / 2)...max(W / 2, W - 140)), y: l.loc.y - 40)
                }
            }
            .coordinateSpace(name: space)
            .clipped()
            .onChange(of: geo.size, initial: true) { _, sz in
                guard sz.width > 0, lift == nil else { return }
                if let d = demoLift(items, point: { ring in
                    // middle of the visible segment of that ring nearest the marker
                    let a = nearestAngle(of: ring).clamped(to: 102...258) * .pi / 180
                    return CGPoint(x: c.x + R * 0.72 * cos(a), y: c.y + R * 0.72 * sin(a))
                }) { lift = d }
            }
            .onAppear { lastSize = geo.size }
            .onChange(of: geo.size) { _, n in lastSize = n }
            .sensoryFeedback(.selection, trigger: selected)
            .sensoryFeedback(.selection, trigger: target)
            .sensoryFeedback(.success, trigger: drops)
        }
    }

    /// The part of a segment (starting at `start` degrees) that is on screen (92°…268°, the left half);
    /// nil if less than 16° of it can be seen. Its labels sit in the middle of that part.
    private func visiblePart(_ start: Double) -> (mid: Double, width: Double)? {
        let a0 = (start.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        var best: (Double, Double)?
        for base in [a0 - 360, a0, a0 + 360] {
            let lo = max(base, 92), hi = min(base + seg, 268)
            if hi - lo >= 16 { best = ((lo + hi) / 2, hi - lo) }
        }
        return best.map { (mid: $0.0, width: $0.1) }
    }

    /// angle (deg) of the centre of the segment of `ring` closest to the marker
    private func nearestAngle(of ring: Int) -> Double {
        let rot = turn + live
        let candidates = (0..<8).filter { $0 % 4 == ring }.map { Double($0) * seg + seg / 2 + rot }
        return candidates.min { abs(angDiff($0, 180)) < abs(angDiff($1, 180)) } ?? 180
    }
    private func angDiff(_ a: Double, _ b: Double) -> Double { ((a - b + 540).truncatingRemainder(dividingBy: 360)) - 180 }

    private func wheel(c: CGPoint, R: CGFloat, target: Int?, W: CGFloat) -> some View {
        let rot = turn + live
        return ZStack {
            ForEach(0..<8, id: \.self) { k in
                let ring = k % 4
                let a0 = Angle(degrees: Double(k) * seg + rot), a1 = Angle(degrees: Double(k + 1) * seg + rot)
                Sector(a0: a0, a1: a1)
                    .fill(Theme.ringColor[ring])
                    .overlay(Sector(a0: a0, a1: a1).fill(.white.opacity(target == ring ? 0.2 : 0)))
                    .overlay(Sector(a0: a0, a1: a1).stroke(Color.ringGap, lineWidth: 3))
                let vis = visiblePart(Double(k) * seg + rot)
                let rad = (vis?.mid ?? 0) * .pi / 180
                let lr: CGFloat = (vis?.width ?? 45) < 40 ? 0.84 : 0.66 // a narrow visible part: further out, where it is wider
                let n = items.filter { $0.ring == ring }.count
                if vis != nil {
                VStack(spacing: 1) {
                    Text(["Jetzt", "Heute", "Woche", "Später"][ring].uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1)
                    Text("\(n)").font(.title3.weight(.semibold)).monospacedDigit()
                }
                .foregroundStyle(titleColor(ring).opacity(0.9))
                .fixedSize()
                .position(x: R + R * lr * CGFloat(cos(rad)), y: R + R * lr * CGFloat(sin(rad)))
                }
            }
            Circle().fill(Color.ringGap).frame(width: R * 0.36, height: R * 0.36)
            Circle().fill(.ultraThinMaterial).frame(width: R * 0.3, height: R * 0.3)
        }
        .frame(width: R * 2, height: R * 2)
        .position(c)
        .contentShape(Circle().path(in: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)))
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .named(space))
                .onChanged { v in
                    let a0 = atan2(v.startLocation.y - c.y, v.startLocation.x - c.x)
                    let a1 = atan2(v.location.y - c.y, v.location.x - c.x)
                    live = Double(a1 - a0) * 180 / .pi
                }
                .onEnded { _ in
                    let total = turn + live
                    // snap so a segment centre sits at the marker
                    let snapped = (round((total - seg / 2) / seg) * seg) + seg / 2
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { turn = snapped; live = 0 }
                }
        )
        .animation(.easeOut(duration: 0.15), value: target)
    }

    private func list(width: CGFloat, H: CGFloat) -> some View {
        let ring = selected
        let list = items.filter { $0.ring == ring }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RingMark(ring: ring)
                Text(Theme.ringName[ring]).font(.title3.weight(.semibold))
            }
            .padding(.horizontal, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(list) { it in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: it.sel.isAppointment ? "calendar" : (it.dated ? "clock" : "circle"))
                                .font(.footnote).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(it.title).font(.callout).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                                if let t = it.time { Text(t).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10).padding(.horizontal, 12)
                        .opacity(lift?.id == it.id ? 0.3 : 1)
                        .liftable(it, space: space, lift: $lift, onDrop: { it, p in drop(it, at: p) }, onTap: { select(it.sel) })
                        Divider().padding(.leading, 34)
                    }
                    if list.isEmpty {
                        Text("Nichts in diesem Ring").font(.subheadline).foregroundStyle(.secondary).padding(12)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.background))
            }
            .scrollIndicators(.hidden)
            Text("Rad drehen · Aufgabe halten und auf einen Ring ziehen")
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 16).padding(.vertical, 12)
        .frame(width: max(160, width), height: H, alignment: .topLeading)
        .animation(.easeOut(duration: 0.2), value: ring)
    }

    private func drop(_ it: RadarItem, at p: CGPoint) {
        // geometry is fixed per layout; recompute from the last known frame
        guard let size = lastSize else { return }
        let R = min(size.height * 0.47, size.width * 0.45)
        let c = CGPoint(x: size.width - R * 0.02, y: size.height / 2)
        guard hypot(p.x - c.x, p.y - c.y) <= R else { return }
        let r = ringAt(angle: Double(atan2(p.y - c.y, p.x - c.x)) * 180 / .pi)
        guard r != it.ring else { return }
        withAnimation { moveToRing(it.id, ring: r, tasks: tasks) }
        drops += 1
    }
    @State private var lastSize: CGSize?
}

/// A pie slice of the dial.
struct Sector: Shape {
    let a0: Angle, a1: Angle
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        p.move(to: c)
        p.addArc(center: c, radius: r, startAngle: a0, endAngle: a1, clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: - 3 Lupe

/// The whole circle with every title, small. Above the finger a loupe (like the iOS text magnifier)
/// shows the titles under it large. Holding still lifts a task; dragging drops it in another ring.
struct LensView: View {
    @Query private var tasks: [PlanTask]
    let items: [RadarItem]
    let select: (Selection) -> Void
    @State private var finger: CGPoint?
    @State private var anchor: CGPoint = .zero
    @State private var token = 0
    @State private var lift: LiftState?
    @State private var drops = 0
    @State private var startedAt = Date()

    private let space = "lupe"

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            let side = min(W - 16, H - 70)
            let r = side / 2
            let c = CGPoint(x: W / 2, y: 12 + r)
            let radii = Theme.ringMax.map { CGFloat($0) * r }
            let placed = layout(c: c, radii: radii)
            let target = lift.map { ringAt($0.loc, c: c, radii: radii) }
            let near = finger.flatMap { f in placed.min { dist($0.rect.center, f) < dist($1.rect.center, f) } }
            ZStack(alignment: .topLeading) {
                board(c: c, side: side, radii: radii, placed: placed, target: target, W: W, H: H)
                if let f = finger, lift == nil {
                    loupe(f, c: c, side: side, radii: radii, placed: placed, W: W, H: H)
                }
                if let l = lift, l.loc != .zero {
                    LiftedChip(title: l.title).position(x: l.loc.x.clamped(to: min(140, W / 2)...max(W / 2, W - 140)), y: l.loc.y - 44)
                }
                hint.position(x: W / 2, y: c.y + r + 30)
            }
            .coordinateSpace(name: space)
            .contentShape(Rectangle())
            .gesture(lens(c: c, radii: radii, placed: placed))
            .onChange(of: geo.size, initial: true) { _, sz in
                guard sz.width > 0, lift == nil else { return }
                if let d = demoLift(items, point: { ring in
                    let mid = ((ring == 0 ? 0 : radii[ring - 1]) + radii[ring]) / 2
                    return CGPoint(x: c.x + mid * 0.6, y: c.y + mid * 0.8)
                }) { lift = d; finger = d.loc }
                #if DEBUG
                if UserDefaults.standard.object(forKey: "demoLens") != nil {
                    finger = CGPoint(x: c.x + radii[1] * 0.2, y: c.y + (radii[0] + radii[1]) / 2 * 0.95)
                }
                #endif
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: lift?.id)
            .sensoryFeedback(.selection, trigger: target)
            .sensoryFeedback(.selection, trigger: near?.id)
            .animation(.interactiveSpring(response: 0.2), value: finger == nil)
            .sensoryFeedback(.success, trigger: drops)
        }
    }

    private var hint: some View {
        Text("Finger auflegen: die Lupe zeigt die Titel gross · stillhalten hebt eine Aufgabe an")
            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .frame(maxWidth: 300)
    }

    private func ringMask(_ i: Int, c: CGPoint, radii: [CGFloat], W: CGFloat, H: CGFloat) -> some View {
        ZStack {
            Circle().frame(width: radii[i] * 2, height: radii[i] * 2).position(c)
            if i > 0 { Circle().frame(width: radii[i - 1] * 2, height: radii[i - 1] * 2).position(c).blendMode(.destinationOut) }
        }
        .compositingGroup()
        .frame(width: W, height: H)
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private func ringAt(_ p: CGPoint, c: CGPoint, radii: [CGFloat]) -> Int {
        let d = hypot(p.x - c.x, p.y - c.y)
        return radii.firstIndex { d <= $0 } ?? 3
    }

    /// small titles, rows inside each ring
    private func layout(c: CGPoint, radii: [CGFloat]) -> [PlacedTitle] {
        var out: [PlacedTitle] = []
        let clip = CGRect(x: c.x - radii[3], y: c.y - radii[3], width: radii[3] * 2, height: radii[3] * 2)
        for i in 0..<4 {
            let list = items.filter { $0.ring == i }
            let (t, _) = bandLayout(list, c: c, inner: (i == 0 ? 0 : radii[i - 1]) + 1, outer: radii[i] - 1, clip: clip,
                                    rowH: 14, step: 16, gap: 5, pad: 3, minW: 34,
                                    width: { min(110, CGFloat($0.title.count) * 4.6 + 10) })
            out += t
        }
        return out
    }

    /// rings and small titles
    private func board(c: CGPoint, side: CGFloat, radii: [CGFloat], placed: [PlacedTitle], target: Int?, W: CGFloat, H: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Rings()
                .frame(width: side, height: side)
                .position(c)
            ForEach(0..<4, id: \.self) { i in
                Circle().strokeBorder(.white.opacity(target == i ? 0.9 : 0), lineWidth: 2)
                    .background(Circle().fill(.white.opacity(target == i ? 0.14 : 0)))
                    .frame(width: radii[i] * 2, height: radii[i] * 2).position(c)
                    .mask(ringMask(i, c: c, radii: radii, W: W, H: H))
            }
            ForEach(placed) { p in title(p) }
        }
        .frame(width: W, height: H)
    }

    /// The magnifier above the finger, like the iOS text loupe: the board under the finger, 2.4 times larger.
    private func loupe(_ f: CGPoint, c: CGPoint, side: CGFloat, radii: [CGFloat], placed: [PlacedTitle], W: CGFloat, H: CGFloat) -> some View {
        let rad: CGFloat = 92, up: CGFloat = 120
        let b = CGPoint(x: f.x.clamped(to: (rad + 6)...(W - rad - 6)), y: max(rad + 6, f.y - up))
        return board(c: c, side: side, radii: radii, placed: placed, target: nil, W: W, H: H)
            .scaleEffect(2.4, anchor: UnitPoint(x: f.x / W, y: f.y / H))
            .offset(x: b.x - f.x, y: b.y - f.y)
            .frame(width: W, height: H)
            .background(Color.ringGap)
            .mask(Circle().frame(width: rad * 2, height: rad * 2).position(b))
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2).frame(width: rad * 2, height: rad * 2).position(b))
            .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
            .allowsHitTesting(false)
    }

    private func title(_ p: PlacedTitle) -> some View {
        let it = p.item
        return Text(it.title)
            .font(.system(size: 8, weight: .medium))
            .lineLimit(1).truncationMode(.tail)
            .foregroundStyle(titleColor(it.ring))
            .padding(.horizontal, 4)
            .frame(width: p.rect.width, height: p.rect.height)
            .background(Capsule().fill((it.ring >= 2 ? Color.white : Theme.paper).opacity(it.ring >= 2 ? 0.1 : 0.45)))
            .opacity(lift?.id == it.id ? 0.25 : 1)
            .position(p.rect.center)
            .allowsHitTesting(false)
    }

    private func lens(c: CGPoint, radii: [CGFloat], placed: [PlacedTitle]) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .onChanged { v in
                if finger == nil { startedAt = Date(); anchor = v.location; arm(placed) }
                finger = v.location
                if lift != nil { lift?.loc = v.location; return }
                if dist(v.location, anchor) > 8 { anchor = v.location; arm(placed) }
            }
            .onEnded { v in
                if let l = lift, let it = items.first(where: { $0.id == l.id }) {
                    let r = ringAt(v.location, c: c, radii: radii)
                    if r != it.ring { moveToRing(it.id, ring: r, tasks: tasks); drops += 1 }
                } else if Date().timeIntervalSince(startedAt) < 0.25, dist(v.location, v.startLocation) < 6,
                          let p = placed.min(by: { dist($0.rect.center, v.location) < dist($1.rect.center, v.location) }),
                          dist(p.rect.center, v.location) < 30 {
                    select(p.item.sel)
                }
                lift = nil; finger = nil; token += 1
            }
    }

    /// holding the finger still for half a second lifts the nearest undated task
    private func arm(_ placed: [PlacedTitle]) {
        token += 1
        let t = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard t == token, lift == nil, let f = finger,
                  let p = placed.filter({ !$0.item.dated }).min(by: { dist($0.rect.center, f) < dist($1.rect.center, f) }),
                  dist(p.rect.center, f) < 40 else { return }
            lift = LiftState(id: p.item.id, title: p.item.title, loc: f)
        }
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

extension View {
    @ViewBuilder func glassOrMaterial() -> some View {
        if #available(iOS 26, macOS 26, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}
