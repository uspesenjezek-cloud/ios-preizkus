import Foundation

var failed = 0
func check(_ got: String, _ want: String) {
    if got != want { failed += 1; print("FAIL\n  got  \(got)\n  want \(want)") }
}

for (said, want) in [
    ("Štiri krat štiri.", "4x4."), ("štirikrat štiri", "4x4"), ("4 krat 4", "4x4"), ("4-krat 4", "4x4"), ("4 x 4", "4x4"),
    ("Soba je pet krat šest krat tri metre.", "Soba je 5x6x3 metre."),
    ("plošča sto dvajset krat šestdeset centimetrov", "plošča 120x60 centimetrov"),
    ("petindvajset krat tisoč dvesto", "25x1200"), ("dva cela pet krat tri", "2,5x3"), ("dva in pol krat tri", "2,5x3"),
    ("štiri metre krat pet metrov", "4 metre x 5 metrov"), ("Štiri. Krat štiri", "4x4"), ("pet sto krat dvesto", "500x200"),
    ("trikrat štiri in dvakrat pet", "3x4 in 2x5"), ("2,5 krat 3,20", "2,5x3,20"),
    // Ordinary speech stays as it is.
    ("Poklical sem ga že trikrat, enkrat se je oglasila žena.", "Poklical sem ga že trikrat, enkrat se je oglasila žena."),
    ("Dva soseda in štiri okna, še enkrat.", "Dva soseda in štiri okna, še enkrat."), ("tri štirikrat", "tri štirikrat"), ("", ""),
] { check(Numbers.dimensions(said), want) }

func join(_ a: String, _ b: String) -> String {
    var p = Piece(start: 0, end: 10, audioStart: 0, text: a), n = Piece(start: 10, end: 20, audioStart: 8, text: b)
    Speech.join(&p, &n)
    return p.text + " | " + n.text
}
for c in try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Test/join.json"))) as! [[String]] {
    check(join(c[0], c[1]), c[2])
}

// A pause at 8 s is found at 10 s; without a pause the piece waits, then ends by 12 s.
func tone(_ seconds: Double, pause: ClosedRange<Double>? = nil) -> [Float] {
    (0..<Int(seconds * 16_000)).map { i in
        let t = Double(i) / 16_000
        return pause?.contains(t) == true ? 0 : Float(0.1 * sin(t * 2000))
    }
}
check(String(Speech.cut(tone(9.9, pause: 8...8.5)) == nil), "true")
check(String((8 * 16_000...136_000).contains(Speech.cut(tone(10, pause: 8...8.5)) ?? 0)), "true")
check(String(Speech.cut(tone(11)) == nil), "true")
check(String((7 * 16_000...12 * 16_000).contains(Speech.cut(tone(12)) ?? 0)), "true")
check(String(Speech.hasSpeech([Float](repeating: 0, count: 16_000))), "false")
check(String(abs(Speech.level(Speech.normalize(tone(1).map { $0 * 0.1 })).loudest - 0.15) < 0.01), "true")
print(failed == 0 ? "OK" : "\(failed) failed")
exit(failed == 0 ? 0 : 1)
