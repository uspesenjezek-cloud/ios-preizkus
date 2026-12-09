import Foundation

var failed = 0
func check(_ got: String, _ want: String) {
    if got != want { failed += 1; print("FAIL\n  got  \(got)\n  want \(want)") }
}

for (said, want) in [
    ("Štiri krat štiri.", "4x4."), ("štirikrat štiri", "4x4"), ("4 krat 4", "4x4"), ("4-krat 4", "4x4"), ("4 x 4", "4x4"),
    ("4x4", "4x4"), ("4X4", "4x4"), ("4 × 4", "4x4"), ("4*4", "4x4"), ("4krat4", "4x4"), ("4 krat4", "4x4"), ("4krat 4", "4x4"),
    ("štirikratštiri", "4x4"), ("Štirikratštiri metre", "4x4 metre"), ("pet krat, pet", "5x5"), ("4 krat. 4", "4x4"),
    ("Kopalnica meri pet krat pet.", "Kopalnica meri 5x5."), ("5 krat pet", "5x5"), ("pet krat 5", "5x5"),
    ("Soba je pet krat šest krat tri metre.", "Soba je 5x6x3 metre."),
    ("plošča sto dvajset krat šestdeset centimetrov", "plošča 120x60 centimetrov"),
    ("Ploščice 30 x 60 cm.", "Ploščice 30x60 cm."), ("ploščice trideset krat šestdeset", "ploščice 30x60"),
    ("vrata osemdeset krat dvesto deset", "vrata 80x210"), ("omara šestdeset krat šestdeset krat dvesto", "omara 60x60x200"),
    ("petindvajset krat tisoč dvesto", "25x1200"), ("dva cela pet krat tri", "2,5x3"), ("dva in pol krat tri", "2,5x3"),
    ("štiri metre krat pet metrov", "4 metre x 5 metrov"), ("4 m x 5 m", "4 m x 5 m"), ("Štiri. Krat štiri", "4x4"),
    ("pet sto krat dvesto", "500x200"), ("trikrat štiri in dvakrat pet", "3x4 in 2x5"), ("2,5 krat 3,20", "2,5x3,20"),
    ("dva na dva metra", "2x2 metra"), ("dva metra na tri metre", "2 metra x 3 metre"),
    ("Spalnica je štiri krat štiri, dnevna soba pa šest krat pet.", "Spalnica je 4x4, dnevna soba pa 6x5."),
    // Ordinary speech stays as it is.
    ("Poklical sem ga že trikrat, enkrat se je oglasila žena.", "Poklical sem ga že trikrat, enkrat se je oglasila žena."),
    ("Dva soseda in štiri okna, še enkrat.", "Dva soseda in štiri okna, še enkrat."), ("tri štirikrat", "tri štirikrat"),
    ("plačal bo v 2 na 4 obroke", "plačal bo v 2 na 4 obroke"), ("od takrat ni bilo nič", "od takrat ni bilo nič"),
    ("Stokrat sem ti rekel.", "Stokrat sem ti rekel."), ("kolikokrat bom še prišel", "kolikokrat bom še prišel"), ("", ""),
] { check(Numbers.dimensions(said), want) }

for (said, want) in [
    ("Potrebujem pet ploščic in dve vreči lepila.", "Potrebujem 5 ploščic in 2 vreči lepila."),
    ("Stane sto petdeset evrov.", "Stane 150 evrov."), ("tri tisoč dvesto evrov", "3200 evrov"),
    ("dva cela pet metra", "2,5 metra"), ("dva in pol metra", "2,5 metra"), ("deset", "10"),
    ("En človek je prišel.", "En človek je prišel."), ("ena ploščica", "ena ploščica"), ("en meter", "1 meter"),
    ("Ni bilo nič.", "Ni bilo nič."), ("nič cela pet", "0,5"), ("Poklical sem ga trikrat.", "Poklical sem ga trikrat."),
    ("pet krat sem bil tam", "5-krat sem bil tam"), ("pri dveh vratih in treh oknih", "pri 2 vratih in 3 oknih"),
    ("s petimi delavci", "s 5 delavci"), ("štirje delavci", "4 delavci"), ("Pridem ob osmih.", "Pridem ob 8."),
    ("v petindvajsetih minutah", "v 25 minutah"), ("Soba je štiri krat štiri metre.", "Soba je 4x4 metre."),
    ("Imamo štiri okna in pet vrat.", "Imamo 4 okna in 5 vrat."), ("Že 4 dni.", "Že 4 dni."),
    ("Pet tisoč petsto kosov.", "5500 kosov."), ("od takrat ni bilo nič", "od takrat ni bilo nič"),
] { check(Numbers.write(said, digits: true), want) }
check(Numbers.write("štiri krat štiri, pet ploščic", digits: false), "štiri krat štiri, pet ploščic")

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
