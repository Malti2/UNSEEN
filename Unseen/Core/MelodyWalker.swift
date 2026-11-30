import Foundation

/// kleiner deterministischer zufall (testbar, seedbar)
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// generative melodie für den leit-klang: zufallsspaziergang über die tonleiter,
/// kleine schritte, phrasen mit pausen, ab und zu rhythmus-variation.
/// klingt nie zweimal gleich, bleibt aber ruhig
struct MelodyWalker {
    struct Step: Equatable {
        var note: Int?      // nil = pause
        var gap: Double     // faktor für den abstand zum nächsten ton
    }

    let noteCount: Int
    private(set) var index: Int
    private var rng: SplitMix64
    private var phraseLeft: Int

    init(noteCount: Int = 10, seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        self.noteCount = max(3, noteCount)
        rng = SplitMix64(seed: seed)
        index = self.noteCount / 2
        phraseLeft = 6
    }

    mutating func next() -> Step {
        if phraseLeft == 0 {
            phraseLeft = Int.random(in: 5...9, using: &rng)
            return Step(note: nil, gap: Double.random(in: 1.0...1.6, using: &rng))
        }
        phraseLeft -= 1

        let moves = [-2, -1, -1, 0, 1, 1, 2]
        var n = index + moves[Int.random(in: 0..<moves.count, using: &rng)]
        // sanft zur mitte ziehen, damit's nicht dauernd ganz oben/unten klebt
        let mid = noteCount / 2
        if abs(n - mid) > noteCount / 3, Double.random(in: 0..<1, using: &rng) < 0.5 { n += n > mid ? -1 : 1 }
        if n < 0 { n = 1 }
        if n >= noteCount { n = noteCount - 2 }
        index = n

        let r = Double.random(in: 0..<1, using: &rng)
        let gap = r < 0.18 ? 0.5 : (r < 0.3 ? 1.5 : 1.0)
        return Step(note: n, gap: gap)
    }
}
