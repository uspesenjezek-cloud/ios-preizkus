import Foundation

/// Spoken dimensions become digits: "štiri krat štiri" -> "4x4".
enum Numbers {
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
        return v
    }()
    private static let comma: Set<String> = ["cela", "celi", "cele", "celih", "celo", "vejica"]
    private static let unit = try! NSRegularExpression(pattern: #"^(m|cm|mm|meter|metr\p{L}*|centimet\p{L}*|milimet\p{L}*|centi|mili)$"#)
    private static let token = try! NSRegularExpression(pattern: #"\p{L}+|\d+(?:[.,]\d+)*|[^\s]"#)

    private struct Number { let text: String; let next: Int; let times: Bool }

    static func dimensions(_ input: String) -> String {
        let text = input.precomposedStringWithCanonicalMapping as NSString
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
                if i < t.count, unit.firstMatch(in: low[i], range: NSRange(location: 0, length: low[i].utf16.count)) != nil {
                    unitText = " " + t[i]; i += 1
                }
                if i + 1 < t.count, [",", ".", "-"].contains(t[i]), low[i + 1] == "krat" { i += 1 }
                guard i < t.count, ["krat", "x", "×"].contains(low[i]) else { break }
                i += 1
            }
            guard let second = number(low, i) else { break }
            written += unitText.isEmpty ? "x" + second.text : unitText + " x " + second.text
            n = second; count += 1
        }
        // A trailing "štirikrat" with no number after it stays a word, so the last number must be plain.
        return count > 1 && !n.times ? (written, n.next) : nil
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
