import Foundation
import AVFoundation

/// alle sounds prozedural, keine assets nötig. alles mono (pflicht für 3D).
/// gepulste, breitbandige sounds lassen sich viel besser orten als reine sinustöne.
final class SoundBank {
    let wisp: AVAudioPCMBuffer       // irrlicht, loop
    let shadow: AVAudioPCMBuffer     // schatten, loop
    let tick: AVAudioPCMBuffer
    let catchCue: AVAudioPCMBuffer
    let fail: AVAudioPCMBuffer
    let miss: AVAudioPCMBuffer
    let pass: AVAudioPCMBuffer
    let sonar: AVAudioPCMBuffer
    let collect: AVAudioPCMBuffer
    let confirm: AVAudioPCMBuffer
    let pauseCue: AVAudioPCMBuffer
    let resumeCue: AVAudioPCMBuffer
    let wind: AVAudioPCMBuffer
    let orbChimes: [AVAudioPCMBuffer]
    let beacon: AVAudioPCMBuffer      // weicher leit-klang (spazieren)
    let softError: AVAudioPCMBuffer   // weicher fehlerton, wird räumlich gespielt
    let onTrack: AVAudioPCMBuffer
    /// leit-klang: 4 tonarten x 10 töne (pentatonik über 2 oktaven), jede tonart mit eigener klangfarbe.
    /// nach jeder abzweigung wechselt die tonart -> jeder abschnitt klingt anders
    let beaconKeys: [[AVAudioPCMBuffer]]
    let turnCue: AVAudioPCMBuffer         // doppel-zupfer aus der ecke
    let milestone: AVAudioPCMBuffer
    let walkStart: AVAudioPCMBuffer
    let levelUp: AVAudioPCMBuffer

    init(format: AVAudioFormat) {
        let s = Synth(format: format)
        wisp = s.wisp()
        shadow = s.shadow()
        tick = s.tick()
        catchCue = s.arpeggio([784, 988, 1175, 1568], step: 0.065, decay: 5, length: 0.9)
        fail = s.fail()
        miss = s.miss()
        pass = s.pass()
        sonar = s.sonar()
        collect = s.arpeggio([523, 659, 784, 1047, 1319], step: 0.08, decay: 3.5, length: 1.5)
        confirm = s.blip(1568, 0.09)
        pauseCue = s.twoTone(660, 440)
        resumeCue = s.twoTone(440, 660)
        wind = s.wind()
        // G4 C5 E5 G5 B5 - gut unterscheidbar
        orbChimes = [392.0, 523.25, 659.25, 783.99, 987.77].map { s.chime($0) }
        beacon = s.softPluck(587.33)
        softError = s.softError()
        onTrack = s.softRise()
        let ratios: [Double] = [1, 9.0 / 8, 5.0 / 4, 3.0 / 2, 5.0 / 3]
        let scale = { (root: Double) -> [Double] in ratios.map { $0 * root } + ratios.map { $0 * root * 2 } }
        beaconKeys = [
            scale(293.66).map { s.softPluck($0) },   // D, zupfen
            scale(329.63).map { s.softBell($0) },    // E, glocke
            scale(261.63).map { s.marimba($0) },     // C, marimba
            scale(349.23).map { s.softPluck($0) },   // F, zupfen
        ]
        turnCue = s.doublePluck(1174.66)
        milestone = s.arpeggio([587.33, 739.99, 880.0], step: 0.11, decay: 3, length: 1.4)
        walkStart = s.arpeggio([440, 587.33, 739.99, 880.0], step: 0.09, decay: 3.5, length: 1.3)
        levelUp = s.arpeggio([523.25, 659.25, 783.99, 1046.5, 1318.5], step: 0.07, decay: 4, length: 1.2)
    }
}

/// schneller xorshift, Double.random pro sample ist zu lahm
struct Noise {
    var state: UInt64
    init(seed: UInt64 = 0x9E37_79B9_7F4A_7C15) { state = seed == 0 ? 1 : seed }
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state >> 11) / Double(UInt64(1) << 53) * 2 - 1
    }
}

struct Synth {
    let format: AVAudioFormat
    var sr: Double { format.sampleRate }

    private static let twoPi = 2 * Double.pi

    /// rendert fn(t) in nen mono-buffer, normalisiert auf peak, mit kurzen fades gegen klicks
    func render(_ seconds: Double, peak: Float = 0.8, fade: Double = 0.004, _ fn: (Double) -> Double) -> AVAudioPCMBuffer {
        let n = max(1, Int(seconds * sr))
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buf.frameLength = AVAudioFrameCount(n)
        let out = buf.floatChannelData![0]
        var mx: Float = 0
        for i in 0..<n {
            let v = Float(fn(Double(i) / sr))
            out[i] = v.isFinite ? v : 0
            mx = max(mx, abs(out[i]))
        }
        let g: Float = mx > 0 ? peak / mx : 0
        let f = max(1, Int(fade * sr))
        for i in 0..<n {
            var e: Float = 1
            if fade > 0 {
                if i < f { e = Float(i) / Float(f) } else if i > n - f { e = Float(n - i) / Float(f) }
            }
            out[i] *= g * e
        }
        return buf
    }

    /// nahtloser loop: hängt `xfade` sekunden extra an und blendet das ende in den anfang
    func renderLoop(_ seconds: Double, xfade: Double, peak: Float, _ fn: (Double) -> Double) -> AVAudioPCMBuffer {
        let n = Int(seconds * sr)
        let x = Int(xfade * sr)
        var raw = [Double](repeating: 0, count: n + x)
        for i in 0..<(n + x) { raw[i] = fn(Double(i) / sr) }
        for i in 0..<x {
            let a = Double(i) / Double(x)
            raw[i] = raw[i] * a + raw[n + i] * (1 - a)
        }
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buf.frameLength = AVAudioFrameCount(n)
        let out = buf.floatChannelData![0]
        let mx = raw[0..<n].map { abs($0) }.max() ?? 0
        let g = mx > 0 ? Double(peak) / mx : 0
        for i in 0..<n { out[i] = Float(raw[i] * g) }
        return buf
    }

    // MARK: sounds

    /// helles "tink-tink-tink" mit glitzer-rauschen, 1 s loop
    func wisp() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 42)
        var hp = 0.0, prevX = 0.0
        let notes: [(Double, Double)] = [(0.0, 1318.5), (0.09, 1760), (0.18, 2349.3), (0.27, 1975.5)]
        return render(1.0, peak: 0.7, fade: 0.002) { t in
            var s = 0.0
            for (start, f) in notes where t >= start {
                let d = t - start
                if d > 0.65 { continue }
                let env = exp(-d * 11)
                s += env * (sin(Synth.twoPi * f * d) + 0.35 * sin(Synth.twoPi * f * 2.76 * d))
                if d < 0.02 { s += nz.next() * exp(-d * 150) * 0.8 }   // anschlag, hilft beim orten
            }
            let x = nz.next()
            hp = 0.85 * (hp + x - prevX)
            prevX = x
            s += hp * 0.2 * (0.5 + 0.5 * sin(Synth.twoPi * 9 * t))
            return s
        }
    }

    /// fauchen (bandpass-rauschen) + knurren drunter, schwillt an und ab
    func shadow() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 1234)
        var low = 0.0, band = 0.0, phase = 0.0
        let dur = 1.6
        return render(dur, peak: 0.75, fade: 0.01) { t in
            let swell = pow(sin(.pi * t / dur), 2)
            let fc = 650 + 250 * sin(Synth.twoPi * t / dur)
            let f = 2 * sin(.pi * fc / sr)
            let x = nz.next()
            low += f * band
            let high = x - low - 0.35 * band
            band += f * high
            let f0 = 62 + 6 * sin(Synth.twoPi * 3 * t)
            phase += Synth.twoPi * f0 / sr
            var growl = 0.0
            for k in 1...6 { growl += sin(Double(k) * phase) / Double(k) }
            let rasp = 0.6 + 0.4 * sin(Synth.twoPi * 11 * t)
            return swell * (band * 0.9 * rasp + growl * 0.35)
        }
    }

    func tick() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 7)
        return render(0.02, peak: 0.6, fade: 0.001) { t in
            exp(-t * 350) * (sin(Synth.twoPi * 2800 * t) * 0.6 + nz.next() * 0.4)
        }
    }

    func arpeggio(_ notes: [Double], step: Double, decay: Double, length: Double) -> AVAudioPCMBuffer {
        render(length, peak: 0.6) { t in
            var s = 0.0
            for (i, f) in notes.enumerated() {
                let st = Double(i) * step
                guard t >= st else { continue }
                let d = t - st
                s += exp(-d * decay) * (sin(Synth.twoPi * f * d) + 0.3 * sin(2 * Synth.twoPi * f * d))
            }
            return s
        }
    }

    func fail() -> AVAudioPCMBuffer {
        var ph = 0.0
        return render(0.6, peak: 0.55) { t in
            let f = 340 * pow(0.4, t / 0.6)
            ph += Synth.twoPi * f / sr
            return tanh(2.5 * sin(ph)) * (1 - t / 0.6)
        }
    }

    func miss() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 99)
        var lp = 0.0
        return render(0.14, peak: 0.5) { t in
            lp += 0.05 * (nz.next() - lp)
            return (sin(Synth.twoPi * 160 * t) + lp * 2) * exp(-t * 30)
        }
    }

    /// schatten zieht vorbei: rausch-sweep
    func pass() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 555)
        var low = 0.0, band = 0.0
        let dur = 0.9
        return render(dur, peak: 0.5) { t in
            let fc = 300 + 1200 * (t / dur)
            let f = 2 * sin(.pi * fc / sr)
            low += f * band
            let high = nz.next() - low - 0.5 * band
            band += f * high
            return band * sin(.pi * t / dur)
        }
    }

    func sonar() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 3)
        var ph = 0.0
        return render(1.0, peak: 0.6) { t in
            ph += Synth.twoPi * (1250 - 200 * t) / sr
            return sin(ph) * exp(-t * 3.2) + nz.next() * exp(-t * 90) * 0.4
        }
    }

    /// gezupfter glockenton mit leicht unharmonischem oberton
    func chime(_ f: Double) -> AVAudioPCMBuffer {
        var nz = Noise(seed: UInt64(f * 1000))
        let partials: [(Double, Double, Double)] = [(1, 1, 4), (2, 0.5, 6), (3, 0.25, 8), (4.17, 0.12, 10)]
        return render(0.9, peak: 0.8) { t in
            var s = 0.0
            for (h, a, dcy) in partials { s += a * exp(-t * dcy) * sin(Synth.twoPi * f * h * t) }
            s += nz.next() * exp(-t * 70) * 0.5
            return s
        }
    }

    func blip(_ f: Double, _ len: Double) -> AVAudioPCMBuffer {
        render(len, peak: 0.5) { t in
            sin(Synth.twoPi * f * t) * pow(1 - t / len, 2)
        }
    }

    func twoTone(_ a: Double, _ b: Double) -> AVAudioPCMBuffer {
        render(0.3, peak: 0.5) { t in
            let f = t < 0.14 ? a : b
            let d = t < 0.14 ? t : t - 0.15
            guard d >= 0 else { return 0 }
            return sin(Synth.twoPi * f * d) * exp(-d * 14)
        }
    }

    /// weiches holziges zupfen mit etwas luft im anschlag (zum orten)
    func softPluck(_ f: Double) -> AVAudioPCMBuffer {
        var nz = Noise(seed: UInt64(f * 77))
        return render(0.8, peak: 0.55, fade: 0.003) { t in
            let att = min(1, t / 0.012)
            let tone = sin(Synth.twoPi * f * t) + 0.4 * sin(Synth.twoPi * f * 1.5 * t) + 0.15 * sin(Synth.twoPi * f * 2 * t)
            return att * exp(-t * 5) * tone + nz.next() * exp(-t * 110) * 0.15
        }
    }

    /// dumpf und weich, zwei absteigende töne. kein alarm, eher "hmm, nee"
    func softError() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 31)
        var lp = 0.0
        return render(0.75, peak: 0.5, fade: 0.005) { t in
            let (f, d): (Double, Double) = t < 0.3 ? (330, t) : (262, t - 0.3)
            let att = min(1, d / 0.02)
            lp += 0.03 * (nz.next() - lp)
            let tone = sin(Synth.twoPi * f * d) + 0.3 * sin(Synth.twoPi * f * 2 * d)
            return att * exp(-d * 6) * (tone + lp * 1.5)
        }
    }

    /// weiche glocke mit leicht schiefem oberton
    func softBell(_ f: Double) -> AVAudioPCMBuffer {
        var nz = Noise(seed: UInt64(f * 13))
        return render(0.9, peak: 0.5, fade: 0.003) { t in
            let att = min(1, t / 0.005)
            let tone = sin(Synth.twoPi * f * t) + 0.45 * exp(-t * 5) * sin(Synth.twoPi * f * 2.76 * t)
            return att * exp(-t * 3.2) * tone + nz.next() * exp(-t * 150) * 0.12
        }
    }

    /// holzig, kurz
    func marimba(_ f: Double) -> AVAudioPCMBuffer {
        var nz = Noise(seed: UInt64(f * 29))
        return render(0.6, peak: 0.55, fade: 0.003) { t in
            let att = min(1, t / 0.004)
            let tone = sin(Synth.twoPi * f * t) + 0.3 * exp(-t * 14) * sin(Synth.twoPi * f * 4 * t)
            return att * exp(-t * 6.5) * tone + nz.next() * exp(-t * 180) * 0.15
        }
    }

    /// zwei schnelle helle zupfer, klingt nach "hier lang"
    func doublePluck(_ f: Double) -> AVAudioPCMBuffer {
        var nz = Noise(seed: 2024)
        return render(0.6, peak: 0.55, fade: 0.003) { t in
            var s = 0.0
            for (st, ff) in [(0.0, f), (0.13, f * 1.25)] where t >= st {
                let d = t - st
                s += min(1, d / 0.006) * exp(-d * 9) * (sin(Synth.twoPi * ff * d) + 0.3 * sin(Synth.twoPi * ff * 2 * d))
                if d < 0.015 { s += nz.next() * exp(-d * 200) * 0.4 }
            }
            return s
        }
    }

    func softRise() -> AVAudioPCMBuffer {
        render(0.45, peak: 0.45) { t in
            let (f, d): (Double, Double) = t < 0.16 ? (440, t) : (587.33, t - 0.16)
            return min(1, d / 0.01) * exp(-d * 8) * sin(Synth.twoPi * f * d)
        }
    }

    /// leiser luft-teppich, 6 s nahtlos
    func wind() -> AVAudioPCMBuffer {
        var nz = Noise(seed: 777)
        var lp1 = 0.0, lp2 = 0.0
        return renderLoop(6.0, xfade: 0.5, peak: 0.5) { t in
            let x = nz.next()
            let c = 0.02 + 0.015 * sin(Synth.twoPi * t / 6)
            lp1 += c * (x - lp1)
            lp2 += c * (lp1 - lp2)
            return lp2 * (0.7 + 0.3 * sin(Synth.twoPi * 2 * t / 6))
        }
    }
}
