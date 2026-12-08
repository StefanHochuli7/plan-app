import SwiftUI
import SwiftData

// The circle: every task as a small title in its ring. A loupe (like the iOS text magnifier)
// shows the titles under the finger large; on the Mac it follows the pointer.
// Holding a task lifts it, dragging drops it into another ring (haptics, the target ring lights up).
// Tasks with a date are placed by time and move by themselves.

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

/// Lays titles out in horizontal rows inside a ring band (annulus) around `c`.
/// Rows never leave the band and titles never overlap each other or `blocked`.
/// Widest rows are used first, titles in order of urgency; returns how many did not fit.
func bandLayout(_ list: [RadarItem], c: CGPoint, inner: CGFloat, outer: CGFloat,
                rowH: CGFloat, step: CGFloat, gap: CGFloat, pad: CGFloat,
                minW: CGFloat, width: (RadarItem) -> CGFloat, blocked: [CGRect] = []) -> (titles: [PlacedTitle], hidden: Int) {
    struct Seg { let y: CGFloat; let x0: CGFloat; let x1: CGFloat; var w: CGFloat { x1 - x0 } }
    var segs: [Seg] = []
    var dy = -outer + rowH / 2 + pad
    while dy <= outer - rowH / 2 - pad {
        let d = abs(dy)
        let far = d + rowH / 2, near = max(0, d - rowH / 2)
        if far < outer {
            let xo = sqrt(outer * outer - far * far) - pad
            var parts: [(CGFloat, CGFloat)] = []
            if near >= inner { parts = [(-xo, xo)] } else {
                let xi = sqrt(inner * inner - near * near) + pad
                if xo > xi { parts = [(-xo, -xi), (xi, xo)] }
            }
            for (a, b) in parts where b - a >= minW {
                // split around blocked rects on this row
                var pieces = [(c.x + a, c.x + b)]
                let row = CGRect(x: c.x - outer, y: c.y + dy - rowH / 2, width: 2 * outer, height: rowH)
                for bl in blocked where bl.intersects(row) {
                    pieces = pieces.flatMap { p -> [(CGFloat, CGFloat)] in
                        if bl.maxX <= p.0 || bl.minX >= p.1 { return [p] }
                        return [(p.0, bl.minX - gap), (bl.maxX + gap, p.1)].filter { $0.1 - $0.0 >= minW }
                    }
                }
                for p in pieces { segs.append(Seg(y: c.y + dy, x0: p.0, x1: p.1)) }
            }
        }
        dy += step
    }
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
            out.append(PlacedTitle(item: it, rect: CGRect(x: x, y: s.y - rowH / 2, width: w, height: rowH)))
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
            .fixedSize()
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(max(self, r.lowerBound), r.upperBound) }
}

private func titleColor(_ ring: Int) -> Color { ring >= 2 ? Theme.lightInk : Theme.ink }

/// The circle with the loupe. Square; fills the width it gets.
struct LensCircle: View {
    @Query private var tasks: [PlanTask]
    let items: [RadarItem]
    let select: (Selection) -> Void
    @State private var finger: CGPoint?
    @State private var hovering = false
    @State private var anchor: CGPoint = .zero
    @State private var token = 0
    @State private var lift: LiftState?
    @State private var drops = 0
    @State private var refused = 0
    @State private var startedAt = Date.distantPast

    private let space = "kreis"

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let r = side / 2
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radii = Theme.ringMax.map { CGFloat($0) * r }
            let k = (side / 380).clamped(to: 1...1.6)           // type grows a little on big circles (Mac, iPad)
            let lay = layout(c: c, radii: radii, k: k)
            let target = lift.map { ringAt($0.loc, c: c, radii: radii) }
            let near = finger.flatMap { f in lay.titles.min { dist($0.rect.center, f) < dist($1.rect.center, f) } }
            ZStack(alignment: .topLeading) {
                board(c: c, side: side, radii: radii, lay: lay, k: k, target: target, size: geo.size)
                if let f = finger, lift == nil {
                    loupe(f, near: near?.item, c: c, side: side, radii: radii, lay: lay, k: k, size: geo.size)
                }
                if let l = lift, l.loc != .zero {
                    LiftedChip(title: l.title)
                        .frame(maxWidth: geo.size.width - 24)
                        .position(x: l.loc.x.clamped(to: min(150, c.x)...max(c.x, geo.size.width - 150)), y: max(24, l.loc.y - 44))
                }
            }
            .coordinateSpace(name: space)
            .contentShape(Rectangle())
            .gesture(gesture(c: c, radii: radii, titles: lay.titles))
            #if os(macOS)
            .onContinuousHover(coordinateSpace: .named(space)) { phase in
                switch phase {
                case .active(let p):
                    hovering = true
                    finger = hypot(p.x - c.x, p.y - c.y) <= r ? p : nil
                    if lift != nil { lift?.loc = p }
                case .ended:
                    hovering = false
                    if lift == nil { finger = nil }
                }
            }
            #endif
            .onChange(of: geo.size, initial: true) { _, sz in demo(sz, c: c, radii: radii) }
            .sensoryFeedback(.impact(weight: .medium), trigger: lift?.id)
            .sensoryFeedback(.selection, trigger: target)
            .sensoryFeedback(.selection, trigger: near?.id)
            .sensoryFeedback(.success, trigger: drops)
            .sensoryFeedback(.warning, trigger: refused)
            .animation(.interactiveSpring(response: 0.2), value: finger == nil)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .contain)
    }

    // MARK: layout

    struct Layout { let titles: [PlacedTitle]; let more: [(ring: Int, n: Int, at: CGPoint)] }

    private func ringAt(_ p: CGPoint, c: CGPoint, radii: [CGFloat]) -> Int {
        let d = hypot(p.x - c.x, p.y - c.y)
        return radii.firstIndex { d <= $0 } ?? 3
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// small titles in rows inside each ring; if a ring is too full, its last row says "+ n"
    private func layout(c: CGPoint, radii: [CGFloat], k: CGFloat) -> Layout {
        var titles: [PlacedTitle] = []
        var more: [(ring: Int, n: Int, at: CGPoint)] = []
        for i in 0..<4 {
            let list = items.filter { $0.ring == i }
            let inner = (i == 0 ? 0 : radii[i - 1]) + 1, outer = radii[i] - 1
            let run = { (blocked: [CGRect]) in
                bandLayout(list, c: c, inner: inner, outer: outer, rowH: 14 * k, step: 16 * k, gap: 5 * k, pad: 3 * k, minW: 34 * k,
                           width: { min(110 * k, (CGFloat($0.title.count) * 4.6 + 10) * k) }, blocked: blocked)
            }
            var (t, h) = run([])
            if h > 0 {
                // keep room for the "+ n" mark at the bottom of the ring
                let at = CGPoint(x: c.x, y: c.y + (i == 0 ? radii[0] * 0.55 : (inner + outer) / 2))
                let box = CGRect(x: at.x - 16 * k, y: at.y - 7 * k, width: 32 * k, height: 14 * k)
                (t, h) = run([box])
                if h > 0 { more.append((i, h, at)) }
            }
            titles += t
        }
        return Layout(titles: titles, more: more)
    }

    // MARK: drawing

    private func board(c: CGPoint, side: CGFloat, radii: [CGFloat], lay: Layout, k: CGFloat, target: Int?, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Rings()
                .frame(width: side, height: side)
                .position(c)
            ForEach(0..<4, id: \.self) { i in
                Circle().strokeBorder(.white.opacity(target == i ? 0.9 : 0), lineWidth: 2)
                    .background(Circle().fill(.white.opacity(target == i ? 0.16 : 0)))
                    .frame(width: radii[i] * 2, height: radii[i] * 2).position(c)
                    .mask(ringMask(i, c: c, radii: radii, size: size))
            }
            ForEach(lay.titles) { p in title(p, k: k) }
            ForEach(lay.more, id: \.ring) { m in
                Text("+ \(m.n)")
                    .font(.system(size: 8 * k, weight: .bold)).monospacedDigit()
                    .foregroundStyle(titleColor(m.ring).opacity(0.85))
                    .position(m.at)
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(.easeOut(duration: 0.15), value: target)
    }

    private func ringMask(_ i: Int, c: CGPoint, radii: [CGFloat], size: CGSize) -> some View {
        ZStack {
            Circle().frame(width: radii[i] * 2, height: radii[i] * 2).position(c)
            if i > 0 { Circle().frame(width: radii[i - 1] * 2, height: radii[i - 1] * 2).position(c).blendMode(.destinationOut) }
        }
        .compositingGroup()
        .frame(width: size.width, height: size.height)
    }

    private func title(_ p: PlacedTitle, k: CGFloat) -> some View {
        let it = p.item
        return HStack(spacing: 2 * k) {
            if it.dated { Image(systemName: it.sel.isAppointment ? "calendar" : "clock").font(.system(size: 6 * k, weight: .semibold)).opacity(0.7) }
            Text(it.title).lineLimit(1).truncationMode(.tail)
        }
        .font(.system(size: 8 * k, weight: .medium))
        .foregroundStyle(titleColor(it.ring))
        .padding(.horizontal, 4 * k)
        .frame(width: p.rect.width, height: p.rect.height)
        .background(Capsule().fill((it.ring >= 2 ? Color.white : Theme.paper).opacity(it.ring >= 2 ? 0.1 : 0.45)))
        .opacity(lift?.id == it.id ? 0.25 : 1)
        .position(p.rect.center)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(it.title + (it.time.map { ", \($0)" } ?? ""))
        .accessibilityHint(Theme.ringName[it.ring])
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { select(it.sel) }
    }

    /// The magnifier above the finger, like the iOS text loupe: the circle under the finger, enlarged.
    private func loupe(_ f: CGPoint, near: RadarItem?, c: CGPoint, side: CGFloat, radii: [CGFloat], lay: Layout, k: CGFloat, size: CGSize) -> some View {
        let rad: CGFloat = 92 * min(k, 1.3)
        let up: CGFloat = hovering ? rad + 24 : rad + 28            // above the finger or the pointer
        let mag: CGFloat = max(1.8, 19 / (8 * k))                   // titles appear at about 19 pt
        let b = CGPoint(x: f.x.clamped(to: (rad + 6)...(size.width - rad - 6)), y: max(rad + 6, f.y - up))
        return board(c: c, side: side, radii: radii, lay: lay, k: k, target: nil, size: size)
            .scaleEffect(mag, anchor: UnitPoint(x: f.x / size.width, y: f.y / size.height))
            .offset(x: b.x - f.x, y: b.y - f.y)
            .frame(width: size.width, height: size.height)
            .background(Color.ringGap)
            .mask(Circle().frame(width: rad * 2, height: rad * 2).position(b))
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2).frame(width: rad * 2, height: rad * 2).position(b))
            .overlay {
                // the task under the finger, always in full
                if let it = near {
                    HStack(spacing: 4) {
                        if let t = it.time { Text(t).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.6)) }
                        Text(it.title).multilineTextAlignment(.center).lineLimit(2)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Theme.paper))
                    .overlay(Capsule().strokeBorder(Theme.ringColor[it.ring], lineWidth: 1.5))
                    .frame(maxWidth: rad * 2.4)
                    .fixedSize(horizontal: false, vertical: true)
                    .position(x: b.x, y: b.y + rad)
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: touch and mouse

    private func gesture(c: CGPoint, radii: [CGFloat], titles: [PlacedTitle]) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
            .onChanged { v in
                if finger == nil || startedAt == .distantPast { startedAt = Date(); anchor = v.location; arm(titles) }
                finger = v.location
                if lift != nil { lift?.loc = v.location; return }
                #if os(macOS)
                // with the mouse: pressing on a title and moving lifts it at once
                if dist(v.location, v.startLocation) > 4 { liftNearest(to: v.startLocation, titles: titles, at: v.location); return }
                #endif
                if dist(v.location, anchor) > 8 { anchor = v.location; arm(titles) }
            }
            .onEnded { v in
                if let l = lift, let it = items.first(where: { $0.id == l.id }) {
                    let r = ringAt(v.location, c: c, radii: radii)
                    if hypot(v.location.x - c.x, v.location.y - c.y) <= radii[3] + 20, r != it.ring {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { moveToRing(it.id, ring: r, tasks: tasks) }
                        drops += 1
                    }
                } else if Date().timeIntervalSince(startedAt) < 0.3, dist(v.location, v.startLocation) < 6,
                          let p = titles.min(by: { dist($0.rect.center, v.location) < dist($1.rect.center, v.location) }),
                          p.rect.insetBy(dx: -10, dy: -10).contains(v.location) {
                    select(p.item.sel)
                }
                lift = nil; token += 1; startedAt = .distantPast
                if !hovering { finger = nil }
            }
    }

    /// holding still for half a second lifts the task under the finger
    private func arm(_ titles: [PlacedTitle]) {
        token += 1
        let t = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard t == token, lift == nil, let f = finger, startedAt != .distantPast else { return }
            liftNearest(to: f, titles: titles, at: f)
        }
    }

    private func liftNearest(to p: CGPoint, titles: [PlacedTitle], at loc: CGPoint) {
        guard lift == nil, let n = titles.min(by: { dist($0.rect.center, p) < dist($1.rect.center, p) }),
              n.rect.insetBy(dx: -14, dy: -14).contains(p) else { return }
        if n.item.dated { refused += 1; return }   // placed by its date
        lift = LiftState(id: n.item.id, title: n.item.title, loc: loc)
    }

    /// Debug: -demoLens YES shows the loupe, -demoDrag <n> -demoDragTo <ring> a lifted task (for screenshots).
    private func demo(_ sz: CGSize, c: CGPoint, radii: [CGFloat]) {
        #if DEBUG
        guard sz.width > 0, lift == nil else { return }
        let d = UserDefaults.standard
        if d.object(forKey: "demoLens") != nil {
            finger = CGPoint(x: c.x + radii[1] * 0.2, y: c.y + (radii[0] + radii[1]) / 2 * 0.95)
        }
        if d.object(forKey: "demoDrag") != nil {
            let movable = items.filter { !$0.dated }
            guard !movable.isEmpty else { return }
            let it = movable[min(d.integer(forKey: "demoDrag"), movable.count - 1)]
            let ring = d.integer(forKey: "demoDragTo")
            let mid = ((ring == 0 ? 0 : radii[ring - 1]) + radii[ring]) / 2
            let p = CGPoint(x: c.x + mid * 0.6, y: c.y + mid * 0.8)
            lift = LiftState(id: it.id, title: it.title, loc: p); finger = p
        }
        #endif
    }
}
