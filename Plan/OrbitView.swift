import SwiftUI
import SwiftData
#if os(iOS)
import UIKit
private typealias PFont = UIFont
#else
import AppKit
private typealias PFont = NSFont
#endif

// «Orbit», the circle (iPhone, iPad and Mac): a night sky in ink. The sun in the middle is the task of now.
// Every other task is a planet on its orbit: Heute (glow), Woche (berry), Später (grey-blue).
// Planets circle slowly. Holding a planet lifts it, dragging it onto another orbit moves the task.
// Dated tasks move by themselves (placed by time). Two fingers turning the sky preview the time ahead.

private enum O {
    static let rx: [CGFloat] = [62, 96, 140, 184]          // orbit radii (x), at a width of 400 pt; 0 = the yellow ring round the sun (a circle)
    /// ry = 0.78 rx; on tall screens the orbits open up to use the height (set per frame)
    @MainActor static var squash: CGFloat = 0.78
    static let sunR: CGFloat = 48
    static let dot: [CGFloat] = [8, 8, 7, 5.5]              // planet diameters
    static let later = Color(hex: 0x9AA3BD)
    static let color: [Color] = [Theme.sun, Theme.ember, Theme.berry, later]
    static let orbitName = ["die Sonne (Jetzt)", "die Heute-Bahn", "die Wochen-Bahn", "die Später-Bahn"]
    static let cap = [8, 10, 14, 18]                        // planets shown per orbit, the rest as "+ n"
    static let period: [Double] = [240, 360, 540, 720]        // seconds per turn
    static let base: [Double] = [0.5, -0.35, 0.9, 2.2]        // start angle per orbit
    /// direction per orbit, neighbours run against each other (Stefan, 9.12.2026): 1 = counter-clockwise, -1 = clockwise
    static let dir: [Double] = [-1, 1, -1, 1]
    /// labels: 11 pt on the iPhone, 13 pt on iPad and Mac
    @MainActor static var labelFont = PFont.systemFont(ofSize: 11, weight: .medium)
    @MainActor static var labelH: CGFloat = 16
    @MainActor static var labelMaxW: CGFloat = 150
    /// rho (0 = now … 1 = far) to an orbit radius, so dated tasks drift inward between the orbits
    static func radius(_ rho: Double) -> CGFloat {
        let k: [(Double, CGFloat)] = [(0, 0), (0.26, 70), (0.385, 96), (0.635, 140), (0.87, 184), (1.0, 194)]
        for i in 1..<k.count where rho <= k[i].0 {
            let (a, ra) = k[i - 1], (b, rb) = k[i]
            return ra + (rb - ra) * CGFloat((rho - a) / (b - a))
        }
        return k.last!.1
    }
}

/// One planet as drawn in a frame.
private struct Planet: Identifiable {
    let item: RadarItem
    let ring: Int
    let p: CGPoint
    let d: CGFloat
    var label: CGRect?
    /// 0...1, a label fades in after it appears or moves
    var fade: Double = 1
    var id: String { item.id }
}

/// A label's place, kept from frame to frame so labels do not jump (Stefan, 9.12.2026: «flackern»).
private struct LabelSpot { var side: Int; var w: CGFloat; var since: Double }

/// The last drawn frame, for hit testing (a reference, so drawing never changes view state).
private final class OrbitFrame {
    var planets: [Planet] = []
    var c: CGPoint = .zero
    var s: CGFloat = 1
    var sunID: String?
    /// where each label stood last frame (side 0 right, 1 left, 2 above, 3 below; -1 hidden) and since when
    var labels: [String: LabelSpot] = [:]
    #if DEBUG
    /// -labelStats YES: counts label changes (place, width, shown) to measure flicker
    var statPrev: [String: String] = [:]
    var statSince: [String: Double] = [:]
    var statShort = 0
    var statChanges = 0
    var statFrames = 0
    var statStart = 0.0
    func countLabels(_ planets: [Planet]) {
        guard UserDefaults.standard.bool(forKey: "labelStats") else { return }
        let now = Date().timeIntervalSinceReferenceDate
        if statStart == 0 { statStart = now }
        var cur: [String: String] = [:]
        for p in planets {
            guard let r = p.label else { cur[p.id] = "-"; continue }
            let side = r.minX > p.p.x ? "R" : (r.maxX < p.p.x ? "L" : (r.midY < p.p.y ? "A" : "B"))
            cur[p.id] = side + "\(Int(r.width))"
        }
        for (id, v) in cur where statPrev[id] != nil && statPrev[id] != v {
            statChanges += 1
            if now - (statSince[id] ?? 0) < 0.5 { statShort += 1 }   // the state before lasted under 0.5 s: flicker
            statSince[id] = now
        }
        statPrev = cur
        statFrames += 1
        if now - statStart >= 20 {
            print("LABELSTATS frames=\(statFrames) changes=\(statChanges) flicker=\(statShort) labels=\(cur.values.filter { $0 != "-" }.count)/\(cur.count)")
            statChanges = 0; statShort = 0; statFrames = 0; statStart = now
        }
    }
    #endif
}

struct OrbitPane: View {
    @Query private var tasks: [PlanTask]
    @Query private var appts: [Appointment]
    @AppStorage("area") private var areaRaw = Area.arbeit.rawValue
    @Environment(\.modelContext) private var ctx
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let select: (Selection) -> Void
    /// iPad and Mac: bigger sky and labels, drag lifts at once (mouse), hover, time slider
    var wide = false

    @State private var frame = OrbitFrame()
    @AppStorage("pausedUID") private var pausedUID = ""
    @AppStorage("pausedSeconds") private var pausedSeconds = 0.0
    /// the task pulled into the sun, per area (Stefan, 10.12.2026)
    @AppStorage("sunArbeit") private var sunArbeit = ""
    @AppStorage("sunPrivat") private var sunPrivat = ""
    @State private var hoverID: String?
    @State private var sliderHours: Double = 0
    @State private var lift: LiftState?
    @State private var finger: CGPoint?
    @State private var startedAt = Date.distantPast
    @State private var token = 0
    @State private var drops = 0
    @State private var refused = 0
    @State private var refusedNote = false
    @State private var spin: Double = 0          // two-finger turn, radians
    @State private var spinning = false
    @State private var text = ""
    @State private var newRing = 3          // orbit for the next entry; outermost by default
    @State private var listRing: RingSheet?
    @FocusState private var typing: Bool

    private var area: Area { Area(rawValue: areaRaw) ?? .arbeit }
    /// one full turn previews a week
    private var aheadHours: Double { max(0, spin) / (2 * .pi) * 24 * 7 + sliderHours }

    var body: some View {
        let _ = setFonts()
        TimelineView(.periodic(from: .now, by: 60)) { tl in
            let now = tl.date.addingTimeInterval(aheadHours * 3600)
            let items = radarItems(tasks: tasks, appts: appts, area: area, now: now)
            let widths = Dictionary(items.map { ($0.id, labelWidth($0.title)) }, uniquingKeysWith: { a, _ in a })
            GeometryReader { geo in
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || lift != nil || spinning)) { anim in
                    let t = (reduceMotion ? 0 : anim.date.timeIntervalSinceReferenceDate)
                    sky(items: items, widths: widths, size: geo.size, t: t)
                }
            }
            .overlay(alignment: .top) { previewChip }
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .background(SkyBackground().ignoresSafeArea())
        #if os(iOS)
        .toolbar(wide ? .automatic : .hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationTitle("Kreis")
        .environment(\.colorScheme, .dark)
        .sheet(item: $listRing) { r in ringSheet(r.ring) }
        .sensoryFeedback(.impact(weight: .medium), trigger: lift?.id)
        .sensoryFeedback(.success, trigger: drops)
        .sensoryFeedback(.warning, trigger: refused)
        .onAppear(perform: demo)
    }

    private func setFonts() {
        let size: CGFloat = wide ? 13 : 11
        if O.labelFont.pointSize != size {
            O.labelFont = PFont.systemFont(ofSize: size, weight: .medium)
            O.labelH = wide ? 19 : 16
            O.labelMaxW = wide ? 200 : 150
        }
    }

    // MARK: header and footer

    /// One centred glass capsule under the Dynamic Island: area over the date.
    /// A tap switches straight to the other area (Stefan, 9.12.2026: no menu).
    private var header: some View {
        Button {
            withAnimation(.snappy) { areaRaw = area.other.rawValue }
        } label: {
            VStack(spacing: 1) {
                Text(area.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.paper)
                    .id(area)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)))
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.caption)
                    .foregroundStyle(Theme.paper.opacity(0.6))
            }
            .lineLimit(1)
            .clipped()
            .padding(.horizontal, 22).padding(.vertical, 7)
            .contentShape(Capsule())
            .timerBackground()
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: areaRaw)
        .accessibilityLabel("Bereich: \(area.title)")
        .accessibilityValue(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityHint("Antippen, um zu \(area.other.title) zu wechseln")
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // grows with the text size, but stays a capsule
        .frame(maxWidth: .infinity)
        .padding(.top, 4).padding(.bottom, 6)
    }

    @ViewBuilder private var previewChip: some View {
        if aheadHours >= 1 {
            Text("Vorschau: \(aheadText)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .timerBackground()
                .padding(.top, 8)
                .transition(.opacity)
        }
    }

    private var aheadText: String {
        let h = Int(aheadHours.rounded())
        if h < 24 { return "in \(h) Std" }
        let d = h / 24, r = h % 24
        return r == 0 ? "in \(d) \(d == 1 ? "Tag" : "Tagen")" : "in \(d) \(d == 1 ? "Tag" : "Tagen") \(r) Std"
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let l = lift {
                hintChip(for: l)
            } else if refusedNote {
                Text("Aufgaben mit Datum wandern von selbst")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8).timerBackground()
            }
            if typing || !text.isEmpty {
                OrbitDots(selected: newRing, size: 16) { newRing = $0 }
                    .padding(.horizontal, 10).padding(.vertical, 2)
                    .timerBackground()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityLabel("Bahn für den neuen Eintrag")
            }
            HStack(spacing: 10) {
                Image(systemName: "sparkle").foregroundStyle(Theme.sun)
                TextField("Was geht dir durch den Kopf?", text: $text)
                    .textFieldStyle(.plain)
                    .focused($typing)
                    .submitLabel(.done)
                    .onSubmit(add)
                    .foregroundStyle(.white)
                if !text.isEmpty {
                    Button(action: add) { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .foregroundStyle(Theme.sun)
                        .accessibilityLabel("Hinzufügen")
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 13)
            .timerBackground()
            .frame(maxWidth: wide ? 560 : .infinity)
            if wide { timeSlider }
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
        .animation(.snappy, value: lift?.id)
        .animation(.snappy, value: refusedNote)
        .animation(.snappy, value: typing)
    }

    /// iPad and Mac: look ahead without the two-finger turn (mouse), up to a week
    private var timeSlider: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.sun)
            Slider(value: $sliderHours, in: 0...168, step: 1)
                .tint(Theme.sun)
                .accessibilityLabel("Zeit vordrehen")
                .accessibilityValue(sliderHours < 1 ? "jetzt" : aheadText)
            Button("Jetzt") { withAnimation(.snappy) { sliderHours = 0 } }
                .buttonStyle(.plain)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(sliderHours < 1 ? .white.opacity(0.35) : Theme.sun)
                .disabled(sliderHours < 1)
                .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .timerBackground()
        .frame(maxWidth: 420)
    }

    private func hintChip(for l: LiftState) -> some View {
        let target = targetRing(l.loc)
        let current = ringOf(l.id)
        if overSun(l.loc), l.id != frame.sunID {
            return AnyView(HStack(spacing: 8) {
                Circle().fill(O.color[current]).frame(width: 10, height: 10)
                Image(systemName: "arrow.right").font(.caption.weight(.bold))
                Image(systemName: "sun.max.fill").foregroundStyle(Theme.sun).shadow(color: Theme.sun, radius: 5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loslassen: in die Sonne, diese Aufgabe zuerst")
            .font(.footnote.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .timerBackground())
        }
        // no words for the orbits (Stefan, 9.12.2026): from-colour → to-colour; the target orbit itself lights up
        let msg = target == current ? "Auf eine andere Bahn oder in die Sonne ziehen" : "Loslassen: auf \(O.orbitName[target])"
        return AnyView(HStack(spacing: 8) {
            Circle().fill(O.color[current]).frame(width: 10, height: 10)
            Image(systemName: "arrow.right").font(.caption.weight(.bold)).opacity(target == current ? 0.35 : 1)
            Circle().fill(O.color[target]).frame(width: 14, height: 14)
                .shadow(color: O.color[target], radius: target == current ? 0 : 5)
                .opacity(target == current ? 0.35 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(msg)
        .font(.footnote.weight(.semibold)).foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .timerBackground()
        .contentTransition(.opacity))
    }

    private func add() {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        Actions.addTask(s, area: area, ring: newRing == 3 ? nil : newRing, in: ctx)
        text = ""
        newRing = 3
        typing = false
    }

    // MARK: the sky

    private func scale(_ size: CGSize) -> CGFloat {
        min(size.width / 400, size.height / 360).clamped(to: 0.7...(wide ? 2.2 : 1.6))
    }

    private func sky(items: [RadarItem], widths: [String: CGFloat], size: CGSize, t: Double) -> some View {
        let s = scale(size)
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        O.squash = ((size.height / 2 - 30) / (194 * s)).clamped(to: 0.78...0.98)
        let sun = sunItem(items)
        let lay = layout(items: items, sunID: sun?.id, widths: widths, size: size, c: c, s: s, t: t, fade: !(reduceMotion || lift != nil || spinning))
        frame.planets = lay.planets; frame.c = c; frame.s = s; frame.sunID = sun?.id
        #if DEBUG
        frame.countLabels(lay.planets)
        #endif
        let target = lift.map { targetRing($0.loc) }
        return ZStack(alignment: .topLeading) {
            ForEach(1..<4, id: \.self) { k in orbit(k, c: c, s: s, lit: target == k) }
            sunView(sun, c: c, s: s, lit: target == 0 || (lift.map { overSun($0.loc) && $0.id != sun?.id } ?? false), t: t)
            ForEach(lay.planets) { p in planetView(p, dim: lift != nil && lift?.id != p.id) }
            ForEach(lay.planets.filter { $0.label != nil }) { p in labelView(p, dim: lift != nil) }
            if let l = lift { liftedView(l) }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(dragGesture)
        .simultaneousGesture(spinGesture)
        .onContinuousHover { phase in
            switch phase {
            case .active(let p): hoverID = lift == nil ? hit(p)?.id : nil
            case .ended: hoverID = nil
            }
        }
        .overlay(alignment: .bottom) { moreRow(lay.more).padding(.bottom, 6) }
    }

    private func sunItem(_ items: [RadarItem]) -> RadarItem? {
        let chosen = area == .arbeit ? sunArbeit : sunPrivat
        return items.first { $0.running } ?? items.first { $0.id == chosen && $0.ring == 0 }
            ?? items.first { $0.id == pausedUID } ?? items.first { $0.ring == 0 }
    }

    /// Pulled into the sun (Stefan, 10.12.2026): this task becomes the sun, the one before goes
    /// onto the yellow ring; its stopwatch, if running, is paused.
    private func makeSun(_ uid: String) {
        let prev = frame.sunID
        if let p = prev, let pt = tasks.first(where: { $0.uid == p }) {
            if pt.timerStart != nil { Actions.pauseTimer(pt, in: ctx) }
            if pt.due == nil, ringOf(p) != 0 { moveToRing(p, ring: 0, tasks: tasks) }
        }
        moveToRing(uid, ring: 0, tasks: tasks)
        if area == .arbeit { sunArbeit = uid } else { sunPrivat = uid }
        try? ctx.save()
    }

    /// over the sun disc itself (not only inside the yellow ring)
    private func overSun(_ p: CGPoint) -> Bool {
        hypot(p.x - frame.c.x, p.y - frame.c.y) / frame.s < O.sunR - 8
    }

    private struct Layout { var planets: [Planet]; var more: [Int: Int] }

    private func layout(items: [RadarItem], sunID: String?, widths: [String: CGFloat], size: CGSize, c: CGPoint, s: CGFloat, t: Double, fade: Bool) -> Layout {
        var planets: [Planet] = []
        var more: [Int: Int] = [:]
        // ring 0: the other "now" tasks circle the sun on the yellow ring (Stefan, 9.12.2026)
        for k in 0...3 {
            let all = items.filter { $0.ring == k && $0.id != sunID }
            let shown = Array(all.prefix(O.cap[k])).sorted { $0.ang < $1.ang }
            if all.count > shown.count { more[k] = all.count - shown.count }
            let n = max(shown.count, 1)
            let turn = O.period[k] > 0 ? t / O.period[k] * 2 * .pi : 0
            for (i, it) in shown.enumerated() {
                let a = O.base[k] + 2 * .pi * Double(i) / Double(n) - O.dir[k] * turn
                let r = (it.dated && k > 0 ? O.radius(it.rho) : O.rx[k]) * s
                let p = CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * (k == 0 ? 1 : O.squash) * CGFloat(sin(a)))
                planets.append(Planet(item: it, ring: k, p: p, d: O.dot[k] * s))
            }
        }
        // labels: each keeps its place while that stays free (no jumping back and forth);
        // only labels without a valid place look for a new one, most urgent first
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 4)
        var taken: [CGRect] = planets.map { CGRect(x: $0.p.x - $0.d / 2 - 2, y: $0.p.y - $0.d / 2 - 2, width: $0.d + 4, height: $0.d + 4) }
        var mine: [String: Int] = [:]       // planet -> index of its label in taken
        let sr = (O.sunR + 4) * s     // labels keep off the sun (a disc, so the corners stay free for the yellow ring)
        func onSun(_ r: CGRect) -> Bool {
            hypot(c.x - c.x.clamped(to: r.minX...r.maxX), c.y - c.y.clamped(to: r.minY...r.maxY)) < sr
        }
        func rect(_ pl: Planet, _ side: Int, _ w: CGFloat) -> CGRect {
            let h = O.labelH, gap: CGFloat = 5, half = pl.d / 2
            switch side {
            case 0: return CGRect(x: pl.p.x + half + gap, y: pl.p.y - h / 2, width: w, height: h)
            case 1: return CGRect(x: pl.p.x - half - gap - w, y: pl.p.y - h / 2, width: w, height: h)
            case 2: return CGRect(x: pl.p.x - w / 2, y: pl.p.y - half - 2 - h, width: w, height: h)
            default: return CGRect(x: pl.p.x - w / 2, y: pl.p.y + half + 2, width: w, height: h)
            }
        }
        func free(_ r: CGRect, except: Int? = nil) -> Bool {
            bounds.contains(r) && !onSun(r) && !taken.indices.contains { $0 != except && taken[$0].intersects(r) }
        }
        func put(_ i: Int, _ r: CGRect) {
            planets[i].label = r
            mine[planets[i].id] = taken.count
            taken.append(r.insetBy(dx: -3, dy: -1))
        }
        let now = Date().timeIntervalSinceReferenceDate
        let hold = 1.0          // a hidden label stays hidden at least this long; a shortened one stays short
        var spots = frame.labels.filter { id, _ in planets.contains { $0.id == id } }
        let order = planets.indices.sorted { (planets[$0].ring, planets[$0].item.rho) < (planets[$1].ring, planets[$1].item.rho) }
        func full(_ pl: Planet) -> CGFloat { min(O.labelMaxW, widths[pl.id] ?? 60) + 2 }
        // 1. keep: a label whose place is still free stays there
        for i in order {
            if let m = spots[planets[i].id], m.side >= 0 {
                let r = rect(planets[i], m.side, min(m.w, full(planets[i])))
                if free(r) { put(i, r) }
            }
        }
        // 2. find: labels that lost their place (or never had one) take the first free place
        for i in order where planets[i].label == nil {
            let pl = planets[i]
            if let m = spots[pl.id], m.side < 0, now - m.since < hold { continue }
            let f = full(pl)
            // full width first, then shorter (the title is then cut with "…")
            let tries = [f, min(f, 96), min(f, 64)].reduce(into: [CGFloat]()) { if !$0.contains($1) { $0.append($1) } }
            let outward = pl.p.x >= c.x ? [0, 1] : [1, 0]
            let vertical = pl.p.y >= c.y ? [3, 2] : [2, 3]
            search: for w in tries {
                for side in outward + vertical {
                    let r = rect(pl, side, w)
                    if free(r) { put(i, r); spots[pl.id] = LabelSpot(side: side, w: w, since: now); break search }
                }
            }
            if planets[i].label == nil, (spots[pl.id]?.side ?? 0) >= 0 { spots[pl.id] = LabelSpot(side: -1, w: 0, since: now) }
        }
        // 3. grow: a shortened label gets its full width back on the same side once that has room
        for i in order {
            let pl = planets[i]
            guard pl.label != nil, let m = spots[pl.id], m.w < full(pl), now - m.since >= hold, let k = mine[pl.id] else { continue }
            let r = rect(pl, m.side, full(pl))
            if free(r, except: k) {
                planets[i].label = r
                taken[k] = r.insetBy(dx: -3, dy: -1)
                spots[pl.id] = LabelSpot(side: m.side, w: full(pl), since: m.since)
            }
        }
        // a label fades in over 0.25 s where it newly appears or moves (only while the sky moves)
        if fade {
            for i in planets.indices where planets[i].label != nil {
                if let m = spots[planets[i].id] { planets[i].fade = min(1, max(0, (now - m.since) / 0.25)) }
            }
        }
        frame.labels = spots
        return Layout(planets: planets, more: more)
    }

    private func labelWidth(_ s: String) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: O.labelFont]).width)
    }

    // MARK: drawing

    private func orbit(_ k: Int, c: CGPoint, s: CGFloat, lit: Bool) -> some View {
        let w = O.rx[k] * 2 * s
        return Ellipse()
            .stroke(O.color[k].opacity(lit ? 1 : 0.68),
                    style: StrokeStyle(lineWidth: lit ? 2 : 1.0, dash: lit ? [] : [2.5, 4]))
            .shadow(color: lit ? O.color[k] : .clear, radius: 6)
            .frame(width: w, height: w * O.squash)
            .position(c)
            .animation(.easeOut(duration: 0.15), value: lit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func sunView(_ it: RadarItem?, c: CGPoint, s: CGFloat, lit: Bool, t: Double) -> some View {
        let r = O.sunR * s
        return ZStack {
            Circle().fill(Theme.sun.opacity(0.10)).frame(width: r * 3, height: r * 3).blur(radius: 18 * s)
            Circle().stroke(Theme.sun.opacity(lit ? 0.95 : 0.5), style: StrokeStyle(lineWidth: lit ? 2 : 1, dash: lit ? [] : [2.5, 4]))
                .shadow(color: lit ? Theme.sun : .clear, radius: 6)
                .frame(width: O.rx[0] * s * 2, height: O.rx[0] * s * 2)
            Circle()
                .fill(RadialGradient(colors: [Theme.sun.mix(.white, 0.25), Theme.sun], center: .init(x: 0.4, y: 0.35),
                                     startRadius: 0, endRadius: r))
                .frame(width: r * 2, height: r * 2)
                .shadow(color: Theme.sun.opacity(0.45), radius: 14 * s)
            VStack(spacing: 2) {
                if let it {
                    Text(it.title)
                        .font(.system(size: 12 * min(s, 1.2), weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    if it.running, let start = focusSince(it.id) {
                        Text(timerInterval: start...Date.distantFuture, countsDown: false)
                            .font(.system(size: 10 * min(s, 1.2), weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.ink.opacity(0.7))
                            .multilineTextAlignment(.center)
                    } else if it.id == pausedUID {   // paused: the time stands still, dimmed
                        Label(StopwatchButton.clock(pausedSeconds), systemImage: "pause.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.system(size: 10 * min(s, 1.2), weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.ink.opacity(0.45))
                    } else if let tm = it.time {
                        Text(tm).font(.system(size: 10 * min(s, 1.2), weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.ink.opacity(0.7))
                    }
                } else {
                    Text("Frei").font(.system(size: 13 * min(s, 1.2), weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.75))
                }
            }
            .frame(width: r * 1.62)
        }
        .position(c)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(it.map { "Jetzt: \($0.title)" } ?? "Jetzt: frei")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if let it { select(it.sel) } }
    }

    /// same start as the details and the Live Activity: the task's whole time
    private func focusSince(_ uid: String) -> Date? { tasks.first { $0.uid == uid }.flatMap { Actions.focusSince($0, in: ctx) } }

    private func planetView(_ p: Planet, dim: Bool) -> some View {
        Circle()
            .fill(O.color[p.ring])
            .overlay { if p.item.dated { Circle().strokeBorder(.white.opacity(0.75), lineWidth: 1) } }
            .frame(width: p.d, height: p.d)
            .scaleEffect(hoverID == p.id ? 1.7 : 1)
            .shadow(color: O.color[p.ring].opacity(0.8), radius: hoverID == p.id ? 6 : 3)
            .animation(.easeOut(duration: 0.12), value: hoverID == p.id)
            .opacity(lift?.id == p.id ? 0.2 : (dim ? 0.45 : 1))
            .position(p.p)
            .allowsHitTesting(false)
            .accessibilityHidden(p.label != nil)
            .accessibilityLabel(p.item.title)
    }

    private func labelView(_ p: Planet, dim: Bool) -> some View {
        let r = p.label!
        let mine = lift?.id == p.id
        return HStack(spacing: 3) {
            if p.item.dated { Image(systemName: p.item.sel.isAppointment ? "calendar" : "clock").font(.system(size: 8, weight: .semibold)) }
            Text(p.item.title).lineLimit(1).truncationMode(.tail)
        }
        .font(Font(O.labelFont))
        .foregroundStyle(.white.opacity(hoverID == p.id ? 1 : (p.ring == 3 ? 0.72 : 0.9)))
        .underline(hoverID == p.id)
        .frame(width: r.width, height: r.height, alignment: r.midX < p.p.x ? .trailing : (r.minX > p.p.x ? .leading : .center))
        .opacity(mine ? 0 : (dim ? 0.3 : 1) * p.fade)
        .position(x: r.midX, y: r.midY)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(p.item.title + (p.item.time.map { ", \($0)" } ?? ""))
        .accessibilityHint(Theme.ringName[p.ring])
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { select(p.item.sel) }
    }

    private func liftedView(_ l: LiftState) -> some View {
        let ring = targetRing(l.loc)
        return ZStack {
            Circle().fill(O.color[ring]).frame(width: 14, height: 14)
                .shadow(color: O.color[ring], radius: 8)
                .position(l.loc)
            Text(l.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .timerBackground()
                .frame(maxWidth: 260)
                .position(x: l.loc.x.clamped(to: 140...max(140, frame.c.x * 2 - 140)), y: max(20, l.loc.y - 40))
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func moreRow(_ more: [Int: Int]) -> some View {
        if !more.isEmpty && lift == nil {
            HStack(spacing: 8) {
                ForEach(more.keys.sorted(), id: \.self) { k in
                    Button { listRing = RingSheet(ring: k) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(O.color[k]).frame(width: 7, height: 7)
                            Text("+ \(more[k]!)")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .timerBackground()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(more[k]!) weitere: \(Theme.ringName[k])")
                }
            }
        }
    }

    // MARK: list of one orbit

    struct RingSheet: Identifiable { let ring: Int; var id: Int { ring } }

    private func ringSheet(_ ring: Int) -> some View {
        let items = radarItems(tasks: tasks, appts: appts, area: area, now: .now)
        return NavigationStack {
            List {
                RingList(items: items, only: ring) { sel in
                    listRing = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { select(sel) }
                }
            }
            .navigationTitle(Theme.ringName[ring])     // VoiceOver; on screen the colour dot below
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Circle().fill(O.color[ring]).frame(width: 14, height: 14).accessibilityLabel(Theme.ringName[ring])
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { listRing = nil } } }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 420)
        #endif
        .environment(\.colorScheme, .light)
    }

    // MARK: touch

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// which orbit a point is closest to (in the squashed plane); inside the sun ring = Jetzt
    private func targetRing(_ p: CGPoint) -> Int {
        let c = frame.c, s = frame.s
        let e = hypot(p.x - c.x, (p.y - c.y) / O.squash) / s
        if e < (O.sunR + O.rx[1]) / 2 { return 0 }
        return (1...3).min { abs(O.rx[$0] - e) < abs(O.rx[$1] - e) }!
    }

    private func ringOf(_ id: String) -> Int {
        if id == frame.sunID { return 0 }
        return frame.planets.first { $0.id == id }?.ring ?? 0
    }

    /// the planet (or its label) under the finger, or the sun
    private func hit(_ p: CGPoint) -> RadarItem? {
        let near = frame.planets.map { pl -> (Planet, CGFloat) in
            var d = dist(pl.p, p)
            if let r = pl.label, r.insetBy(dx: -4, dy: -6).contains(p) { d = min(d, 6) }
            return (pl, d)
        }.min { $0.1 < $1.1 }
        if let n = near, n.1 <= 22 { return n.0.item }
        if dist(p, frame.c) <= (O.sunR + 6) * frame.s, let id = frame.sunID {
            let items = radarItems(tasks: tasks, appts: appts, area: area, now: .now)
            return items.first { $0.id == id }
        }
        return nil
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if startedAt == .distantPast { startedAt = Date(); finger = v.location; arm() }
                finger = v.location
                if lift != nil { lift?.loc = v.location; return }
                if dist(v.location, v.startLocation) > (wide ? 4 : 10) {
                    token += 1                                     // phone: moved before the hold, no lift
                    if wide, !spinning, !refusedNote, let it = hit(v.startLocation) {   // mouse: dragging lifts at once
                        if it.dated { refuse() } else { lift = LiftState(id: it.id, title: it.title, loc: v.location); hoverID = nil }
                    }
                }
            }
            .onEnded { v in
                if let l = lift, overSun(v.location), l.id != frame.sunID {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { makeSun(l.id) }
                    drops += 1
                } else if let l = lift {
                    let r = targetRing(v.location)
                    if r != ringOf(l.id) {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { moveToRing(l.id, ring: r, tasks: tasks) }
                        drops += 1
                    }
                } else if Date().timeIntervalSince(startedAt) < 0.35, dist(v.location, v.startLocation) < 8, let it = hit(v.location) {
                    select(it.sel)
                }
                lift = nil; token += 1; startedAt = .distantPast; finger = nil
            }
    }

    /// holding still lifts the planet under the finger
    private func arm() {
        token += 1
        let tk = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard tk == token, lift == nil, !spinning, let f = finger, startedAt != .distantPast, let it = hit(f) else { return }
            if it.dated { refuse(); return }
            lift = LiftState(id: it.id, title: it.title, loc: f)
        }
    }

    private func refuse() {
        refused += 1
        refusedNote = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { refusedNote = false }
    }

    private var spinGesture: some Gesture {
        RotationGesture()
            .onChanged { a in
                spinning = true
                token += 1
                lift = nil
                spin = a.radians
            }
            .onEnded { _ in
                spinning = false
                withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { spin = 0 }
            }
    }

    /// Debug: -demoOrbitDrag <n> -demoDragTo <ring> shows a lifted planet, -demoAhead <hours> the time preview.
    private func demo() {
        #if DEBUG
        let d = UserDefaults.standard
        if d.object(forKey: "demoAhead") != nil { spin = d.double(forKey: "demoAhead") / (24 * 7) * 2 * .pi }
        guard d.object(forKey: "demoOrbitDrag") != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let movable = frame.planets.filter { !$0.item.dated && $0.label != nil }
            guard !movable.isEmpty else { return }
            let p = movable[min(d.integer(forKey: "demoOrbitDrag"), movable.count - 1)]
            let ring = d.integer(forKey: "demoDragTo")
            let a = -0.6
            let r = (ring == 0 ? 20 : O.rx[ring]) * frame.s
            let loc = CGPoint(x: frame.c.x + r * CGFloat(cos(a)), y: frame.c.y + r * O.squash * CGFloat(sin(a)))
            lift = LiftState(id: p.id, title: p.item.title, loc: loc)
        }
        #endif
    }
}

/// Night sky in ink with a few fine stars (fixed, so they do not flicker).
private struct SkyBackground: View {
    var body: some View {
        Canvas { g, size in
            var rng = SeededRandom(seed: 7)
            for _ in 0..<70 {
                let x = CGFloat(rng.next()) * size.width, y = CGFloat(rng.next()) * size.height
                let r = 0.4 + CGFloat(rng.next()) * 0.9
                g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                       with: .color(.white.opacity(0.15 + rng.next() * 0.4)))
            }
        }
        .background(
            RadialGradient(colors: [Theme.ink.mix(.white, 0.07), Theme.ink, Theme.ink.mix(.black, 0.25)],
                           center: .center, startRadius: 0, endRadius: 520)
        )
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
