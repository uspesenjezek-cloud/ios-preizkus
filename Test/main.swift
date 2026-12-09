import Foundation

var failed = 0
func check(_ got: String, _ want: String) {
    if got != want { failed += 1; print("FAIL\n  got  \(got)\n  want \(want)") }
}

func join(_ a: String, _ b: String) -> String {
    var p = Piece(start: 0, end: 10, audioStart: 0, text: a), n = Piece(start: 10, end: 20, audioStart: 8, text: b)
    Speech.join(&p, &n)
    return p.text + " | " + n.text
}
for c in try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Test/join.json"))) as! [[String]] {
    check(join(c[0], c[1]), c[2])
}

// A pause at 25 s is found at 30 s; without a pause the piece waits, then ends by 36 s.
func tone(_ seconds: Double, pause: ClosedRange<Double>? = nil) -> [Float] {
    (0..<Int(seconds * 16_000)).map { i in
        let t = Double(i) / 16_000
        return pause?.contains(t) == true ? 0 : Float(0.1 * sin(t * 2000))
    }
}
check(String(Speech.cut(tone(29.9, pause: 25...25.5)) == nil), "true")
check(String((25 * 16_000...26 * 16_000).contains(Speech.cut(tone(30, pause: 25...25.5)) ?? 0)), "true")
check(String(Speech.cut(tone(31)) == nil), "true")
check(String((21 * 16_000...36 * 16_000).contains(Speech.cut(tone(36)) ?? 0)), "true")
check(String(Speech.cut(tone(30, pause: 10...10.5)) == nil), "true")   // a pause before 21 s is not used
check(String(Speech.hasSpeech([Float](repeating: 0, count: 16_000))), "false")
check(String(abs(Speech.level(Speech.normalize(tone(1).map { $0 * 0.1 })).loudest - 0.15) < 0.01), "true")
print(failed == 0 ? "OK" : "\(failed) failed")
exit(failed == 0 ? 0 : 1)
