import Foundation

/// Days are stored as "yyyy-MM-dd" in the local calendar, like the web version.
enum Day {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }()

    static func key(_ d: Date = Date()) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    static func today() -> String { key() }

    static func date(_ k: String) -> Date {
        let p = k.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) ?? Date()
    }

    static func add(_ k: String, _ n: Int) -> String {
        key(cal.date(byAdding: .day, value: n, to: date(k)) ?? Date())
    }

    /// ISO weekday: 1 = Monday … 7 = Sunday
    static func isoWeekday(_ k: String) -> Int {
        let w = cal.component(.weekday, from: date(k)) // 1 = Sunday
        return (w + 5) % 7 + 1
    }

    static func nextMonday() -> String {
        var d = add(today(), 1)
        while isoWeekday(d) != 1 { d = add(d, 1) }
        return d
    }

    static func minutes(_ t: String?) -> Int? {
        guard let t else { return nil }
        let p = t.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        return p[0] * 60 + p[1]
    }

    static func at(_ k: String, _ t: String?) -> Date {
        let m = minutes(t) ?? 12 * 60
        return cal.date(byAdding: .minute, value: m, to: date(k)) ?? Date()
    }

    static let shortFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.dateFormat = "EE d.M."; return f
    }()
    static let longFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.dateFormat = "EEEE, d. MMMM"; return f
    }()
    static let weekdayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.dateFormat = "EE"; return f
    }()

    /// "Heute", "Morgen", "Gestern" or "Mo 14.12."
    static func text(_ k: String) -> String {
        let t = today()
        if k == t { return "Heute" }
        if k == add(t, 1) { return "Morgen" }
        if k == add(t, -1) { return "Gestern" }
        return shortFmt.string(from: date(k))
    }

    static func longText(_ k: String) -> String {
        let t = today()
        if k == t { return "Heute" }
        if k == add(t, 1) { return "Morgen" }
        if k == add(t, -1) { return "Gestern" }
        return longFmt.string(from: date(k))
    }
}

enum Dur {
    /// "45", "1:30", "2h", "90 min" -> minutes
    static func parse(_ s: String) -> Int? {
        let v = s.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ",", with: ".")
        if v.isEmpty { return nil }
        let colon = v.split(separator: ":")
        if colon.count == 2, let h = Int(colon[0]), let m = Int(colon[1]), m < 60 { return h * 60 + m }
        for suf in ["stunden", "stunde", "std", "h"] where v.hasSuffix(suf) {
            if let x = Double(v.dropLast(suf.count).trimmingCharacters(in: .whitespaces)) { return Int((x * 60).rounded()) }
        }
        for suf in ["minuten", "min", "m"] where v.hasSuffix(suf) {
            if let x = Int(v.dropLast(suf.count).trimmingCharacters(in: .whitespaces)) { return x }
        }
        return Int(v)
    }

    static func text(_ min: Int) -> String {
        if min < 60 { return "\(min) Min" }
        let h = min / 60, m = min % 60
        return m == 0 ? "\(h) Std" : "\(h) Std \(m) Min"
    }

    static func field(_ min: Int?) -> String {
        guard let min else { return "" }
        return min >= 60 ? String(format: "%d:%02d", min / 60, min % 60) : "\(min)"
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let m = max(0, Int(seconds) / 60)
        return String(format: "%d:%02d", m / 60, m % 60)
    }
}

enum Repeats {
    static func step(_ k: String, _ r: RepeatRule) -> String {
        switch r.kind {
        case .daily: return Day.add(k, 1)
        case .weekdays:
            var d = Day.add(k, 1)
            while Day.isoWeekday(d) > 5 { d = Day.add(d, 1) }
            return d
        case .weekly:
            if r.weekdays.isEmpty { return Day.add(k, 7) }
            var d = Day.add(k, 1)
            while !r.weekdays.contains(Day.isoWeekday(d)) { d = Day.add(d, 1) }
            return d
        case .biweekly: return Day.add(k, 14)
        case .monthly, .yearly:
            let date = Day.date(k)
            let dom = r.dayOfMonth ?? Day.cal.component(.day, from: date)
            guard let next = Day.cal.date(byAdding: r.kind == .monthly ? .month : .year, value: 1, to: Day.cal.date(from: Day.cal.dateComponents([.year, .month], from: date)) ?? date),
                  let range = Day.cal.range(of: .day, in: .month, for: next) else { return Day.add(k, 30) }
            var c = Day.cal.dateComponents([.year, .month], from: next)
            c.day = min(dom, range.count)
            return Day.key(Day.cal.date(from: c) ?? next)
        }
    }

    /// first matching day from `from` on (inclusive)
    static func first(from: String, _ r: RepeatRule) -> String {
        if r.kind == .weekdays && Day.isoWeekday(from) > 5 { return step(from, r) }
        if r.kind == .weekly && !r.weekdays.isEmpty && !r.weekdays.contains(Day.isoWeekday(from)) { return step(from, r) }
        return from
    }

    /// next due after completing: strictly after today
    static func next(after k: String, _ r: RepeatRule) -> String {
        var d = step(k, r)
        while d <= Day.today() { d = step(d, r) }
        return d
    }

    static let wd = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    static func text(_ r: RepeatRule?) -> String {
        guard let r else { return "" }
        if r.kind == .weekly && !r.weekdays.isEmpty {
            return "Jeden " + r.weekdays.sorted().map { wd[$0 - 1] }.joined(separator: ", ")
        }
        return r.kind.title
    }
}

/// Quick entry like Todoist: @label p1 ~45 heute morgen übermorgen 24.12. bis 24.12. 14:00 täglich werktags montags
struct ParsedEntry {
    var title = ""
    var labels: [String] = []
    var prio = 4
    var estimate: Int? = nil
    var due: String? = nil
    var dueTime: String? = nil
    var latest: String? = nil
    var repeatRule: RepeatRule? = nil

    static let weekdayWords = ["montags": 1, "dienstags": 2, "mittwochs": 3, "donnerstags": 4, "freitags": 5, "samstags": 6, "sonntags": 7]

    static func dateOf(_ w: String) -> String? {
        let lw = w.lowercased(), t = Day.today()
        if lw == "heute" { return t }
        if lw == "morgen" { return Day.add(t, 1) }
        if lw == "übermorgen" { return Day.add(t, 2) }
        guard w.hasSuffix(".") || w.split(separator: ".").count == 3 else { return nil }
        let p = w.split(separator: ".").map(String.init)
        guard p.count >= 2, let d = Int(p[0]), let m = Int(p[1]), (1...31).contains(d), (1...12).contains(m) else { return nil }
        var y = Day.cal.component(.year, from: Date())
        let explicitYear = p.count >= 3 ? Int(p[2]) : nil
        if let ey = explicitYear { y = ey }
        guard let date = Day.cal.date(from: DateComponents(year: y, month: m, day: d)),
              Day.cal.component(.month, from: date) == m else { return nil }
        var k = Day.key(date)
        if explicitYear == nil && k < t, let n = Day.cal.date(byAdding: .year, value: 1, to: date) { k = Day.key(n) }
        return k
    }

    static func parse(_ text: String) -> ParsedEntry {
        var out = ParsedEntry()
        var keep: [String] = []
        var bis: String? = nil
        for w in text.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init) {
            let lw = w.lowercased()
            if let b = bis {
                bis = nil
                if let d = dateOf(w) { out.latest = d; continue }
                keep.append(b)
            }
            if lw == "bis" { bis = w; continue }
            if w.hasPrefix("@"), w.count > 1, w.count <= 31 { let l = String(w.dropFirst()); if !out.labels.contains(l) { out.labels.append(l) }; continue }
            if lw.count == 2, lw.hasPrefix("p"), let n = Int(lw.dropFirst()), (1...4).contains(n) { out.prio = n; continue }
            if w.hasPrefix("~"), let m = Dur.parse(String(w.dropFirst())) { out.estimate = m; continue }
            if let d = dateOf(w) { out.due = d; continue }
            let tp = w.replacingOccurrences(of: ".", with: ":").split(separator: ":")
            if tp.count == 2, let h = Int(tp[0]), let m = Int(tp[1]), (0...23).contains(h), (0...59).contains(m), tp[1].count == 2 {
                out.dueTime = String(format: "%02d:%02d", h, m); continue
            }
            switch lw {
            case "täglich": out.repeatRule = RepeatRule(kind: .daily); continue
            case "werktags": out.repeatRule = RepeatRule(kind: .weekdays); continue
            case "wöchentlich": out.repeatRule = RepeatRule(kind: .weekly); continue
            case "monatlich": out.repeatRule = RepeatRule(kind: .monthly); continue
            case "jährlich": out.repeatRule = RepeatRule(kind: .yearly); continue
            default: break
            }
            if let n = weekdayWords[lw] {
                var r = out.repeatRule?.kind == .weekly ? out.repeatRule! : RepeatRule(kind: .weekly)
                if !r.weekdays.contains(n) { r.weekdays.append(n) }
                out.repeatRule = r
                continue
            }
            keep.append(w)
        }
        if let b = bis { keep.append(b) }
        if out.dueTime != nil && out.due == nil { out.due = Day.today() }
        if var r = out.repeatRule {
            let d = Repeats.first(from: out.due ?? Day.today(), r)
            out.due = d
            if r.kind == .monthly || r.kind == .yearly { r.dayOfMonth = Day.cal.component(.day, from: Day.date(d)) }
            out.repeatRule = r
        }
        out.title = keep.joined(separator: " ")
        return out
    }
}

/// Distance of a dated item's inner edge from the centre (0 = centre, 1 = rim).
/// Only on its own day does an item travel inward (last hour: sun, rest of today: ember).
/// Before that it waits by days: tomorrow inside berry, a week out at its edge, later in ink.
func radarRho(day: String, time: String?, now: Date = Date()) -> Double {
    let start = Day.at(day, time)
    let mins = start.timeIntervalSince(now) / 60
    if mins <= 0 { return 0.02 }
    if mins <= 60 { return 0.02 + (mins / 60) * 0.23 }
    let today = Day.key(now)
    let midnight = Day.date(Day.add(today, 1))
    let toMid = max(61, midnight.timeIntervalSince(now) / 60)
    let days = Day.cal.dateComponents([.day], from: Day.date(today), to: Day.date(day)).day ?? 0
    if days <= 0 { return 0.25 + min(1, (mins - 60) / max(1, toMid - 60)) * 0.25 }
    if days <= 7 { return 0.56 + Double(days - 1) / 6 * 0.16 }
    return 0.78 + min(1, Double(days - 8) / 23) * 0.17
}
