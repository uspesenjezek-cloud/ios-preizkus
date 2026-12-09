import Foundation

/// Spoken numbers become digits: "štiri krat štiri" -> "4x4", "pet ploščic" -> "5 ploščic".
enum Numbers {
    /// The setting: digits (recommended) or the engine's words as they came.
    static func write(_ input: String, digits: Bool) -> String {
        digits ? self.digits(dimensions(input)) : input
    }

    private static let values: [String: Int] = {
        var v = ["nič": 0, "ena": 1, "en": 1, "eno": 1, "dva": 2, "dve": 2, "tri": 3, "štiri": 4, "pet": 5, "šest": 6,
                 "sedem": 7, "osem": 8, "devet": 9, "deset": 10, "enajst": 11, "dvanajst": 12, "trinajst": 13,
                 "štirinajst": 14, "petnajst": 15, "šestnajst": 16, "sedemnajst": 17, "osemnajst": 18, "devetnajst": 19,
                 "sto": 100, "dvesto": 200, "tristo": 300, "štiristo": 400, "petsto": 500, "šeststo": 600,
                 "sedemsto": 700, "osemsto": 800, "devetsto": 900, "tisoč": 1000]
        let ones = ["ena": 1, "en": 1, "dva": 2, "tri": 3, "štiri": 4, "pet": 5, "šest": 6, "sedem": 7, "osem": 8, "devet": 9]
        for (tens, n) in [("dvajset", 20), ("trideset", 30), ("štirideset", 40), ("petdeset", 50), ("šestdeset", 60),
                          ("sedemdeset", 70), ("osemdeset", 80), ("devetdeset", 90)] {
            v[tens] = n
            for (one, o) in ones { v[one + "in" + tens] = n + o }
        }
        // Case forms: "dveh vratih", "treh oknih", "s petimi delavci", "ob osmih".
        for (w, n) in ["dveh": 2, "dvema": 2, "trije": 3, "treh": 3, "trem": 3, "tremi": 3, "štirje": 4, "štirih": 4,
                       "štirim": 4, "štirimi": 4, "sedmih": 7, "sedmim": 7, "sedmimi": 7, "osmih": 8, "osmim": 8, "osmimi": 8] {
            v[w] = n
        }
        for (w, n) in v where (5...99).contains(n) && w != "sedem" && w != "osem" && !w.hasSuffix("ih") && !w.hasSuffix("im") {
            for end in ["ih", "im", "imi"] where v[w + end] == nil { v[w + end] = n }
        }
        return v
    }()
    /// Words after which "en"/"nič" become digits: "en meter" -> "1 meter", but "en človek" stays.
    private static let measure = try! NSRegularExpression(pattern: #"^(m|cm|mm|m2|m3|km|kg|g|l|t|%|€|eur|evr\p{L}*|meter|metr\p{L}*|centimet\p{L}*|milimet\p{L}*|kilomet\p{L}*|kilogram\p{L}*|liter|litr\p{L}*|ton\p{L}*|kos|kosa|kosov|procent\p{L}*|stopin\p{L}*|kvadrat\p{L}*|kubi\p{L}*)$"#)
    private static let comma: Set<String> = ["cela", "celi", "cele", "celih", "celo", "vejica"]
    private static let unit = try! NSRegularExpression(pattern: #"^(m|cm|mm|meter|metr\p{L}*|centimet\p{L}*|milimet\p{L}*|centi|mili)$"#)
    private static let token = try! NSRegularExpression(pattern: #"\p{L}+|\d+(?:[.,]\d+)*|[^\s]"#)

    private struct Number { let text: String; let next: Int; let times: Bool }

    private static let glued = try! NSRegularExpression(pattern: #"\p{L}+?krat\p{L}+"#)
    private static let times: Set<String> = ["krat", "x", "×", "*", "·", "iks"]

    /// "štirikratštiri" -> "štiri krat štiri", only when both sides are numbers.
    private static func split(_ input: String) -> String {
        let s = input as NSString
        var out = "", copied = 0
        for m in glued.matches(in: input, range: NSRange(location: 0, length: s.length)) {
            let word = s.substring(with: m.range).lowercased()
            for r in word.ranges(of: "krat") {
                let a = String(word[..<r.lowerBound]), b = String(word[r.upperBound...])
                if values[a] != nil, values[b] != nil {
                    let w = s.substring(with: m.range), cut = w.index(w.startIndex, offsetBy: a.count)
                    out += s.substring(with: NSRange(location: copied, length: m.range.location - copied))
                    out += String(w[..<cut]) + " krat " + String(w[w.index(cut, offsetBy: 4)...])
                    copied = NSMaxRange(m.range)
                    break
                }
            }
        }
        return out + s.substring(from: copied)
    }

    static func dimensions(_ input: String) -> String {
        let text = split(input.precomposedStringWithCanonicalMapping) as NSString
        let ranges = token.matches(in: text as String, range: NSRange(location: 0, length: text.length)).map(\.range)
        let t = ranges.map { text.substring(with: $0) }, low = t.map { $0.lowercased() }
        var out = "", copied = 0, i = 0
        while i < t.count {
            if let (written, next) = dimension(t, low, i) {
                out += text.substring(with: NSRange(location: copied, length: ranges[i].location - copied)) + written
                copied = NSMaxRange(ranges[next - 1])
                i = next
            } else { i += 1 }
        }
        return out + text.substring(from: copied)
    }

    /// number [unit] "krat" number ["krat" number …]
    private static func dimension(_ t: [String], _ low: [String], _ start: Int) -> (String, Int)? {
        guard var n = number(low, start) else { return nil }
        var written = n.text, count = 1
        while true {
            var i = n.next, unitText = ""
            if !n.times {
                if i < t.count, isUnit(low[i]) {
                    unitText = " " + t[i]; i += 1
                }
                if i + 1 < t.count, [",", ".", "-"].contains(t[i]), times.contains(low[i + 1]) { i += 1 }
                guard i < t.count else { break }
                if low[i] == "na" {
                    // "dva na dva metra": "na" counts only beside a unit, never in "2 na 4 obroke".
                    guard let b = number(low, i + 1), !b.times else { break }
                    let unitAfter = b.next < t.count && isUnit(low[b.next])
                    guard !unitText.isEmpty || unitAfter else { break }
                } else if !times.contains(low[i]) { break }
                i += 1
                if i + 1 < t.count, [",", "."].contains(t[i]), number(low, i + 1) != nil { i += 1 }
            }
            guard let second = number(low, i) else { break }
            written += unitText.isEmpty ? "x" + second.text : unitText + " x " + second.text
            n = second; count += 1
        }
        // A trailing "štirikrat" with no number after it stays a word, so the last number must be plain.
        return count > 1 && !n.times ? (written, n.next) : nil
    }

    /// Every other spoken number becomes digits; "trikrat", a lone "en" and "nič" stay words.
    static func digits(_ input: String) -> String {
        let text = input as NSString
        let ranges = token.matches(in: input, range: NSRange(location: 0, length: text.length)).map(\.range)
        let t = ranges.map { text.substring(with: $0) }, low = t.map { $0.lowercased() }
        var out = "", copied = 0, i = 0
        while i < t.count {
            guard low[i].first?.isLetter == true, var n = number(low, i), !n.times else { i += 1; continue }
            var written = n.text
            let measured = n.next < t.count && measure.firstMatch(in: low[n.next], range: NSRange(location: 0, length: low[n.next].utf16.count)) != nil
            if n.next == i + 1, written == "1" || written == "0", !measured { i += 1; continue }
            if n.next + 1 < t.count || n.next + 1 == t.count, n.next < t.count, low[n.next] == "krat",
               n.next + 1 == t.count || number(low, n.next + 1) == nil {
                written += "-krat"; n = Number(text: written, next: n.next + 1, times: false)
            }
            out += text.substring(with: NSRange(location: copied, length: ranges[i].location - copied)) + written
            copied = NSMaxRange(ranges[n.next - 1])
            i = n.next
        }
        return out + text.substring(from: copied)
    }

    private static func isUnit(_ w: String) -> Bool {
        unit.firstMatch(in: w, range: NSRange(location: 0, length: w.utf16.count)) != nil
    }

    private static func number(_ low: [String], _ start: Int) -> Number? {
        guard let a = whole(low, start) else { return nil }
        if a.times { return a }
        if a.next + 1 < low.count {
            if comma.contains(low[a.next]), let b = whole(low, a.next + 1) {
                return Number(text: a.text + "," + b.text, next: b.next, times: b.times)
            }
            if low[a.next] == "in", low[a.next + 1] == "pol" || low[a.next + 1] == "polkrat" {
                return Number(text: a.text + ",5", next: a.next + 2, times: low[a.next + 1] == "polkrat")
            }
        }
        return a
    }

    private static func whole(_ low: [String], _ start: Int) -> Number? {
        guard start < low.count else { return nil }
        if low[start].first?.isNumber == true { return Number(text: low[start], next: start + 1, times: false) }
        var total = 0, current = 0, i = start, thousand = false, zero = false, times = false
        while i < low.count, !times {
            var w = low[i]
            var v = values[w]
            if v == nil, w.hasSuffix("krat") { w = String(w.dropLast(4)); v = values[w]; if v != nil { times = true } }
            guard let v, !zero else { times = false; break }
            if v == 1000 {
                if thousand { times = false; break }
                total = max(current, 1) * 1000; current = 0; thousand = true
            } else if v >= 100 {
                if current == 0 { current = v } else if v == 100, (2...9).contains(current) { current *= 100 } else { times = false; break }
            } else if current == 0 || current % 100 == 0 {
                current += v; zero = v == 0
            } else { times = false; break }
            i += 1
        }
        return i > start ? Number(text: String(total + current), next: i, times: times) : nil
    }
}
