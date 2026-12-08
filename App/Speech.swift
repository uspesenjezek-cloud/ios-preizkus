import Foundation

/// One transcribed stretch of the recording. `audioStart` includes the 2 s taken from the previous piece.
struct Piece {
    let start: Double, end: Double, audioStart: Double
    var text: String
    var overlap: Double { start - audioStart }
}

/// Audio preparation, cutting and joining. Same rules as the app's speech server and its live page.
enum Speech {
    static let rate = 16_000
    static let target = 10, minimum = 7, maximum = 12, overlap = 2   // seconds

    // MARK: Level

    private static func energy(_ x: ArraySlice<Float>) -> Double {
        x.reduce(0.0) { $0 + Double($1) * Double($1) }
    }

    static func level(_ x: [Float]) -> (loudest: Double, floor: Double) {
        guard !x.isEmpty else { return (0, 0) }
        let frames = stride(from: 0, to: x.count, by: 800).map { i -> Double in
            let f = x[i..<min(x.count, i + 800)]
            return (energy(f) / Double(f.count)).squareRoot()
        }.sorted()
        let last = Double(frames.count - 1)
        return (frames[Int(last * 0.98)], frames[Int(last * 0.2)])
    }

    static func hasSpeech(_ x: [Float]) -> Bool {
        let (loudest, floor) = level(x)
        return loudest >= 0.01 || (loudest >= 0.0015 && loudest >= floor * 3)
    }

    static func normalize(_ x: [Float]) -> [Float] {
        let loudest = level(x).loudest
        guard loudest > 0, loudest < 0.08 else { return x }
        let gain = Float(min(40, 0.15 / loudest))
        return x.map { max(-1, min(1, $0 * gain)) }
    }

    // MARK: Cutting

    /// Where to end the piece that starts at x[0], or nil to keep listening. Cuts in real silence
    /// between 7 s and now; without silence at the quietest point once 12 s are reached.
    static func cut(_ x: [Float]) -> Int? {
        guard x.count >= rate * target else { return nil }
        let frame = rate / 10, end = min(x.count, rate * maximum)
        let loudness = stride(from: 0, through: end - frame, by: frame).map { energy(x[$0..<$0 + frame]) }.sorted()
        let limit = loudness[loudness.count / 2] * 0.1
        var best = end, low = Double.infinity
        for i in stride(from: rate * minimum, through: end - frame, by: frame / 2) {
            let e = energy(x[i..<i + frame])
            if e < low { low = e; best = i + frame / 2 }
        }
        return low <= limit || x.count >= rate * maximum ? best : nil
    }

    // MARK: Joining

    static func words(_ s: String) -> [String] { s.split(whereSeparator: \.isWhitespace).map(String.init) }

    private struct Letters {
        var s: [Character] = [], word: [Int] = []
        init(_ words: some Sequence<String>) {
            for (i, w) in words.enumerated() {
                for c in w.precomposedStringWithCanonicalMapping.lowercased() where c.isLetter || c.isNumber {
                    s.append(c); word.append(i)
                }
            }
        }
        func startsWord(_ i: Int) -> Bool { i == 0 || word[i] != word[i - 1] }
    }

    /// Joins two pieces where the words of their shared 2 s match. A weak match deletes nothing.
    static func join(_ prev: inout Piece, _ next: inout Piece) {
        defer { dropHalfWord(&prev, next) }
        guard next.overlap > 0, !prev.text.isEmpty, !next.text.isEmpty else { return }
        let p = words(prev.text), z = words(next.text)
        func near(_ n: Int, _ d: Piece) -> Int {
            min(n, Int(Double(n) * next.overlap / max(d.end - d.audioStart, 0.1)) + 5)
        }
        let k = near(p.count, prev), m = near(z.count, next)
        let r = Letters(p.suffix(k)), g = Letters(z.prefix(m))
        guard !r.s.isEmpty, !g.s.isEmpty else { return }
        // A repeated phrase far from the cut must not count as the match.
        let speed = Double(Letters(p).s.count) / max(prev.end - prev.audioStart, 0.1)
        let limit = speed * next.overlap * 1.5 + 10
        var long = 0, ri = 0, gi = 0
        var edge: (n: Int, a: Int, b: Int)?
        var before = [Int](repeating: 0, count: g.s.count + 1)
        for i in 1...r.s.count {
            var row = [Int](repeating: 0, count: g.s.count + 1)
            for j in 1...g.s.count where r.s[i - 1] == g.s[j - 1] {
                let n = before[j - 1] + 1, a = i - n, b = j - n
                row[j] = n
                if n > long, Double(r.s.count - a + b) <= limit + Double(n) { long = n; ri = a; gi = b }
                if n >= 4, n > (edge?.n ?? 0), r.startsWord(a), g.startsWord(b), r.word[a] >= k - 2, g.word[b] <= 1 {
                    edge = (n, a, b)
                }
            }
            before = row
        }
        if long < 6 {
            guard let e = edge else { return }
            (long, ri, gi) = e
        }
        if let o = (0..<long).first(where: { r.startsWord(ri + $0) && g.startsWord(gi + $0) }) { ri += o; gi += o }
        let keep = p.count - k + r.word[ri]
        guard repeated(Array(p.dropFirst(keep)), in: Array(z.dropFirst(g.word[gi]))) else { return }
        prev.text = p.prefix(keep).joined(separator: " ")
        next.text = z.dropFirst(g.word[gi]).joined(separator: " ")
    }

    /// Whether `b` holds about the same letters as `a` (at most 40 % different), at its start or anywhere.
    private static func holds(_ b: ArraySlice<Character>, _ a: [Character], anywhere: Bool) -> Bool {
        let b = Array(b)
        var row = anywhere ? [Int](repeating: 0, count: b.count + 1) : Array(0...b.count)
        for (i, c) in a.enumerated() {
            var next = [i + 1]
            for j in row.indices.dropFirst() { next.append(min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (c == b[j - 1] ? 0 : 1))) }
            row = next
        }
        return row.min()! * 5 <= a.count * 2
    }

    /// Words may be deleted only when the next piece repeats them, together and each one:
    /// "celotno revizijo" + "celotno ceno" are not the same words.
    private static func repeated(_ deleted: [String], in next: [String]) -> Bool {
        let a = Letters(deleted).s, b = Letters(next).s.prefix(a.count * 2)
        return holds(b, a, anywhere: false) && deleted.allSatisfy { holds(b, Letters([$0]).s, anywhere: true) }
    }

    private static func match(_ pattern: String, _ s: String) -> NSTextCheckingResult? {
        try? NSRegularExpression(pattern: pattern).firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
    }

    /// "Astro." + "astronomischer": drops the half word at the cut.
    private static func dropHalfWord(_ prev: inout Piece, _ next: Piece) {
        guard let e = match(#"(\p{L}+)[.\-…,]?\s*$"#, prev.text), let s = match(#"^\s*(\p{L}+)"#, next.text) else { return }
        let first = (next.text as NSString).substring(with: s.range(at: 1))
        let a = (prev.text as NSString).substring(with: e.range(at: 1)).lowercased(), b = first.lowercased()
        let newSentence = match(#"[.…]\s*$"#, prev.text) != nil && first.first != b.first
        if !newSentence, (3...7).contains(a.count), b.count >= a.count + 3, b.hasPrefix(a) {
            prev.text = (prev.text as NSString).substring(to: e.range.location).trimmingCharacters(in: .whitespaces)
        }
    }
}
