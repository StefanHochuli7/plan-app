import SwiftUI
import SwiftData

/// The core: four concentric rings, no labels. Undated tasks sit where Stefan drags them;
/// dated tasks and appointments place themselves by time (inner edge = the time).
struct CircleView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var tasks: [PlanTask]
    @Query private var appts: [Appointment]
    let area: Area
    let select: (Selection) -> Void
    @State private var drag: (uid: String, offset: CGSize)?

    struct Placed: Identifiable {
        let id: String
        let sel: Selection
        let title: String
        let time: String?
        let repeats: Bool
        let ring: Int
        let center: CGPoint
        let size: CGSize
        let draggable: Bool
        let running: Bool
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tl in
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let r = side / 2
                let mid = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                ZStack {
                    ForEach((0..<4).reversed(), id: \.self) { i in
                        Circle()
                            .fill(Theme.ringColor[i])
                            .frame(width: side * Theme.ringMax[i], height: side * Theme.ringMax[i])
                            .position(mid)
                    }
                    ForEach(layout(now: tl.date, r: r, mid: mid)) { p in
                        chip(p, r: r, mid: mid)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
        }
    }

    // MARK: chips

    private func chip(_ p: Placed, r: CGFloat, mid: CGPoint) -> some View {
        let color = Theme.ringColor[p.ring]
        let light = p.ring >= 2
        let off = drag?.uid == p.id ? drag!.offset : .zero
        return HStack(spacing: 6) {
            if p.running { Circle().fill(light ? Theme.sun : Theme.ink).frame(width: 5, height: 5) }
            if let t = p.time {
                Text(t).monospacedDigit()
                Rectangle().fill((light ? Theme.lightInk : Theme.ink).opacity(0.3)).frame(width: 1, height: 12)
            }
            Text(p.repeats ? p.title + " ↻" : p.title)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.small())
        .foregroundStyle(light ? Theme.lightInk : Theme.ink)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .frame(maxWidth: p.size.width)
        .background(Capsule().fill(color.opacity(0.32)))
        .overlay(Capsule().strokeBorder((light ? Theme.lightInk : Theme.ink).opacity(0.22), lineWidth: 1))
        .position(x: p.center.x + off.width, y: p.center.y + off.height)
        .onTapGesture { select(p.sel) }
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { v in if p.draggable { drag = (p.id, v.translation) } }
            .onEnded { v in
                drag = nil
                guard p.draggable, case .task(let uid) = p.sel, let t = tasks.first(where: { $0.uid == uid }) else { return }
                var x = (p.center.x + v.translation.width - mid.x) / r
                var y = (p.center.y + v.translation.height - mid.y) / r
                let len = hypot(x, y)
                if len > 0.97 { x *= 0.97 / len; y *= 0.97 / len }
                t.posX = Double(x); t.posY = Double(y)
            })
        .accessibilityLabel("\(p.title), \(Theme.ringName[p.ring])")
    }

    // MARK: layout

    private func estimate(_ title: String, time: String?, r: CGFloat) -> CGSize {
        let maxW = min(170, r * 0.75)
        let chars = CGFloat(title.count + (time == nil ? 0 : 7))
        let w = min(maxW, chars * 7 + 24)
        let lines = max(1, ceil((chars * 7) / (maxW - 24)))
        return CGSize(width: w, height: 10 + lines * 17)
    }

    /// stable pseudo-random angle per item
    private func angle(_ uid: String) -> Double {
        var h: UInt64 = 1469598103934665603
        for b in uid.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Double(h % 3600) / 3600 * 2 * .pi
    }

    private func layout(now: Date, r: CGFloat, mid: CGPoint) -> [Placed] {
        let today = Day.key(now)
        struct Item { let id: String; let sel: Selection; let title: String; let time: String?; let rep: Bool; let rho: Double; let ang: Double; let dated: Bool; let running: Bool; var fixed = false }
        var items: [Item] = []
        for t in tasks where t.area == area && !t.done && t.inRadar {
            if let d = t.due {
                items.append(Item(id: t.uid, sel: .task(t.uid), title: t.title, time: d == today ? t.dueTime : nil, rep: t.repeatRule != nil, rho: d < today ? 0.02 : radarRho(day: d, time: t.dueTime, now: now), ang: angle(t.uid), dated: true, running: t.timerStart != nil))
            } else if let x = t.posX, let y = t.posY {
                items.append(Item(id: t.uid, sel: .task(t.uid), title: t.title, time: nil, rep: false, rho: hypot(x, y), ang: atan2(y, x), dated: false, running: t.timerStart != nil, fixed: true))
            } else {
                items.append(Item(id: t.uid, sel: .task(t.uid), title: t.title, time: nil, rep: false, rho: 0.87, ang: angle(t.uid), dated: false, running: t.timerStart != nil))
            }
        }
        for a in appts where a.area == area && a.day >= today {
            let end = Day.at(a.day, a.time).addingTimeInterval(Double((a.duration ?? 60) * 60))
            if a.day == today && a.time != nil && end < now { continue }
            items.append(Item(id: a.uid, sel: .appointment(a.uid), title: a.title, time: a.day == today ? a.time : nil, rep: false, rho: radarRho(day: a.day, time: a.time, now: now), ang: angle(a.uid), dated: true, running: false))
        }
        // inner (more urgent) items get their place first; others move along their ring
        items.sort { $0.rho < $1.rho }
        var placed: [Placed] = []
        var rects: [CGRect] = []
        for it in items {
            let size = estimate(it.title, time: it.time, r: r)
            var best: (CGPoint, CGRect)? = nil
            for k in 0..<36 {
                let a = it.ang + Double(k % 2 == 0 ? k / 2 : -(k + 1) / 2) * (.pi / 18)
                let c = cos(a), s = sin(a)
                // dated: the edge facing the centre marks the time
                let extent = Double(size.width / 2) * abs(c) + Double(size.height / 2) * abs(s)
                let dist = it.dated ? it.rho * Double(r) + extent : it.rho * Double(r)
                let p = CGPoint(x: mid.x + CGFloat(dist * c), y: mid.y + CGFloat(dist * s))
                let rect = CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height).insetBy(dx: -3, dy: -3)
                if best == nil { best = (p, rect) }
                if it.fixed && k == 0 { best = (p, rect); break } // dragged items stay where Stefan put them
                if !rects.contains(where: { $0.intersects(rect) }) { best = (p, rect); break }
            }
            guard let (p, rect) = best else { continue }
            rects.append(rect)
            let rho = hypot(Double(p.x - mid.x), Double(p.y - mid.y)) / Double(r)
            let ring = it.dated ? Theme.ring(it.rho) : Theme.ring(rho)
            placed.append(Placed(id: it.id, sel: it.sel, title: it.title, time: it.time, repeats: it.rep, ring: ring, center: p, size: size, draggable: !it.dated, running: it.running))
        }
        return placed
    }
}
