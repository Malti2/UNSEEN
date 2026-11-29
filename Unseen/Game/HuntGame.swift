import Foundation
import AVFoundation

/// "Echo-Jagd" - draußen, gehend, relative welt um den startpunkt.
/// fünf echos klingen 25-60 m entfernt. hingehen = einsammeln.
/// 1x drücken = sonar + ansage zum nächsten echo, 2x = neu ausrichten (über gps-kurs), 3x = pause.
@MainActor
final class HuntGame: GameMode {
    private struct Orb {
        let id: Int
        var position: Vec3
        let chime: AVAudioPCMBuffer
        var voice: SpatialAudioEngine.Voice?
        var nextPing: TimeInterval
        var insideCount = 0
        var collected = false
    }

    private enum State { case waitingForGPS, playing, done }

    let title = "Echo-Jagd"
    var simWalking = false

    private unowned let app: AppModel
    private let simulate: Bool

    private var state: State = .waitingForGPS
    private var orbs: [Orb] = []
    private var target = Vec3.zero        // letzte gps-position (roh)
    private var listener = Vec3.zero      // geglättet fürs audio
    private var lastFix: LocationFix?
    private var lastWalkPos: Vec3?
    private var walked = 0.0
    private var roundStart: TimeInterval = 0
    private var aligner = CourseAligner()
    private var aligning = false
    private var gpsBad = false
    private var badSince: TimeInterval?
    private var paused = false
    private var lastGPSNag: TimeInterval = 0

    // simulation
    private var simPos = Vec3.zero
    private var simFixAt: TimeInterval = 0

    private let collectRadius = 9.0
    private let audioScale = 0.15          // 60 m welt ~ 9 m audio
    private let orbCount = 5

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(app: AppModel, simulate: Bool) {
        self.app = app
        self.simulate = simulate
    }

    var hud: [String] {
        let p = app.pose.snapshot()
        var lines: [String] = []
        switch state {
        case .waitingForGPS:
            lines.append("Suche GPS … Genauigkeit \(app.location.lastAccuracy.map { "\(Int($0)) m" } ?? "–")")
        case .playing, .done:
            let left = orbs.filter { !$0.collected }.count
            lines.append("Echos: \(orbCount - left)/\(orbCount) · gelaufen \(Int(walked)) m")
            if let n = nearest() {
                let rel = Geo.bearing(from: listener, to: n.position) - p.bearing
                lines.append("Nächstes: \(Int(distance(to: n))) m · \(Geo.describe(relative: rel))")
            }
        }
        let acc = simulate ? "SIM" : (lastFix.map { "±\(Int($0.accuracy)) m" } ?? "–")
        lines.append("GPS \(acc)\(gpsBad ? " UNGENAU" : "") · Tempo \(String(format: "%.1f", lastFix?.speed ?? 0)) m/s")
        lines.append("Kopf \(Int(Geo.deg(p.bearing)))° · Tracking \(p.headFresh ? "live" : "AUS (GPS-Kurs)")\(aligning ? " · richte aus …" : "")")
        return lines
    }

    func start() {
        app.audio.worldScale = audioScale
        if simulate {
            if !app.compassCalibrated { app.pose.recenter(to: 0) }
            begin(at: .zero)
        } else {
            app.location.onFix = { [weak self] fix in
                Task { @MainActor in self?.ingest(fix) }
            }
            app.location.resetOrigin()
            app.location.start()
            lastGPSNag = now
            app.speech.say("Echo-Jagd. Ich suche GPS, bleib kurz stehen.")
        }
    }

    func stop() {
        for o in orbs { if let v = o.voice { app.audio.release(v) } }
        orbs.removeAll()
        app.location.onFix = nil
    }

    func setPaused(_ p: Bool) {
        paused = p
        if p { simWalking = false }
    }

    func respawn() {
        guard state != .waitingForGPS else { return }
        spawnOrbs()
        state = .playing
        app.speech.say("Neue Echos verteilt.", interrupt: true)
    }

    // MARK: loop

    func tick(dt: Double) {
        guard !paused else { return }
        let t = now

        if simulate { simulateWalk(dt: dt, now: t) }
        guard state != .waitingForGPS else {
            if t - lastGPSNag > 20 {
                lastGPSNag = t
                if !app.speech.isSpeaking {
                    app.speech.say("GPS ist noch ungenau. Am besten unter freiem Himmel.")
                }
            }
            return
        }

        // gps-korrekturen weich einblenden, keine sprünge im panorama
        listener = listener.lerp(to: target, min(1, dt * 1.5))
        app.pose.setPosition(listener)
        app.audio.setListener(position: listener)

        // pings: je näher desto schneller
        for i in orbs.indices where !orbs[i].collected {
            guard t >= orbs[i].nextPing, let v = orbs[i].voice else { continue }
            let d = distance(to: orbs[i])
            app.audio.trigger(v, buffer: orbs[i].chime, volume: 1)
            orbs[i].nextPing = t + Geo.clamp(d / 18, 0.45, 3.0) + Double.random(in: 0...0.25)
        }
    }

    // MARK: input

    func handle(_ input: PocketInput) {
        switch input {
        case .tap:
            primary()
        case .knock:
            // beim gehen wackelt's zu viel, klopfen nur im stehen
            if simulate || (lastFix?.speed ?? 0) < 0.8 { primary() }
        case .doubleTap:
            startAlign()
        case .tripleTap:
            break
        }
    }

    private func primary() {
        switch state {
        case .waitingForGPS:
            let acc = app.location.lastAccuracy.map { "Genauigkeit gerade \(Int($0)) Meter." } ?? "Noch kein Signal."
            app.speech.say("Warte auf GPS. \(acc)", interrupt: true)
        case .done:
            respawn()
        case .playing:
            sonar()
        }
    }

    private func sonar() {
        app.audio.playCue(app.sounds.sonar, volume: 0.6)
        Haptics.tick(0.6)
        // alle echos nacheinander anpingen, nächstes zuerst
        let order = orbs.indices.filter { !orbs[$0].collected }.sorted { distance(to: orbs[$0]) < distance(to: orbs[$1]) }
        for (k, i) in order.enumerated() { orbs[i].nextPing = now + 0.5 + Double(k) * 0.35 }
        guard let n = nearest() else { return }
        let rel = Geo.bearing(from: listener, to: n.position) - app.pose.snapshot().bearing
        var text = "Nächstes Echo: \(Geo.spokenDistance(distance(to: n))), \(Geo.describe(relative: rel))."
        if gpsBad { text += " GPS ist gerade ungenau." }
        app.speech.say(text, interrupt: true)
    }

    private func startAlign() {
        if simulate {
            app.pose.recenter(to: app.pose.snapshot().bearing)
            app.speech.say("Simulation, Ausrichten nicht nötig.", interrupt: true)
            return
        }
        aligning = true
        aligner.reset()
        app.audio.playCue(app.sounds.confirm)
        app.speech.say("Ausrichten. Geh ein paar Schritte geradeaus und schau dabei nach vorn.", interrupt: true)
    }

    // MARK: gps

    private func ingest(_ fix: LocationFix) {
        lastFix = fix
        let t = now

        if state == .waitingForGPS {
            guard fix.accuracy <= 25 else { return }
            begin(at: fix.position)
            return
        }

        // strecke grob mitzählen (nur gute fixes, kein zappeln)
        if fix.accuracy < 20 {
            if let l = lastWalkPos {
                let d = (fix.position - l).horizontalLength
                if d > 3 && d < 40 { walked += d; lastWalkPos = fix.position }
            } else {
                lastWalkPos = fix.position
            }
        }

        // konfidenz: bei schlechtem gps einsammeln pausieren und das sagen
        if fix.accuracy > 30 {
            if badSince == nil { badSince = t }
            if !gpsBad, let b = badSince, t - b > 4 {
                gpsBad = true
                Haptics.warning()
                app.speech.say("GPS ist gerade ungenau. Die Echos warten auf dich.")
            }
        } else {
            badSince = nil
            if gpsBad {
                gpsBad = false
                app.speech.say("GPS wieder gut.")
            }
        }

        target = fix.position

        // blickrichtung über den laufkurs ausrichten / nachziehen
        if let c = fix.course, fix.speed > 1.0, (fix.courseAccuracy ?? Geo.rad(25)) < Geo.rad(35) {
            app.pose.setFallbackBearing(c)
            if aligning {
                if let mean = aligner.add(course: c) {
                    app.pose.recenter(to: mean)
                    aligning = false
                    aligner.reset()
                    app.audio.playCue(app.sounds.confirm)
                    Haptics.success()
                    app.speech.say("Ausgerichtet.")
                }
            } else if app.settings.courseCorrection {
                app.pose.nudge(toward: c, gain: 0.04)
            }
        }

        checkCollect(fix)
    }

    private func checkCollect(_ fix: LocationFix) {
        guard state == .playing, !gpsBad, fix.accuracy <= 25 else { return }
        let radius = max(collectRadius, fix.accuracy * 0.6)
        for i in orbs.indices where !orbs[i].collected {
            let d = (fix.position - orbs[i].position).horizontalLength
            if d <= radius {
                orbs[i].insideCount += 1
                // 2 fixes in folge = hysterese gegen gps-springen
                if orbs[i].insideCount >= 2 { collect(i) }
            } else {
                orbs[i].insideCount = 0
            }
        }
    }

    // MARK: runde

    private func begin(at p: Vec3) {
        target = p
        listener = p
        lastWalkPos = p
        state = .playing
        spawnOrbs()
        var text = "Fünf Echos sind um dich verteilt, bis zu 60 Meter weit. Geh dahin, wo sie klingen. Einmal drücken: Sonar. Zweimal: ausrichten. Dreimal: Pause. Achte auf den Verkehr, nicht auf mich."
        if !app.compassCalibrated && !simulate {
            aligning = true
            text += " Geh zuerst ein paar Schritte geradeaus und schau nach vorn, damit ich mich ausrichten kann."
        }
        if simulate { text += " Simulation: tipp auf Gehen, dann läufst du in Blickrichtung." }
        app.speech.say(text)
    }

    private func spawnOrbs() {
        for o in orbs { if let v = o.voice { app.audio.release(v) } }
        orbs.removeAll()
        let base = app.pose.snapshot().bearing
        let spread: [Double] = [-130, -65, 0, 65, 130].shuffled()
        let chimes = app.sounds.orbChimes
        for k in 0..<orbCount {
            let b = base + Geo.rad(spread[k % spread.count] + Double.random(in: -15...15))
            let d = Double.random(in: 25...60)
            let pos = listener + Geo.direction(bearing: b) * d
            let v = app.audio.acquireVoice()
            let o = Orb(id: k, position: pos, chime: chimes[k % chimes.count], voice: v,
                        nextPing: now + 2 + Double(k) * 0.4)
            if let v {
                app.audio.setPosition(v, world: pos)
                app.audio.setReverbBlend(v, 0.3)
            }
            orbs.append(o)
        }
        roundStart = now
        walked = 0
    }

    private func collect(_ i: Int) {
        orbs[i].collected = true
        if let v = orbs[i].voice { app.audio.release(v) }
        orbs[i].voice = nil
        app.audio.playCue(app.sounds.collect, volume: 0.8)
        Haptics.success()
        let left = orbs.filter { !$0.collected }.count
        if left == 0 {
            state = .done
            let secs = Int(now - roundStart)
            app.speech.say("Alle Echos gefunden! \(secs / 60) Minuten \(secs % 60), ungefähr \(Int(walked)) Meter. Drück einmal für eine neue Runde.")
        } else {
            app.speech.say("Echo gefunden. Noch \(left).")
        }
    }

    // MARK: helfer

    private func nearest() -> Orb? {
        orbs.filter { !$0.collected }.min { distance(to: $0) < distance(to: $1) }
    }

    private func distance(to o: Orb) -> Double {
        (o.position - listener).horizontalLength
    }

    /// ohne gps testen: in blickrichtung gehen, 1 fix pro sekunde wie echtes gps
    private func simulateWalk(dt: Double, now t: TimeInterval) {
        let b = app.pose.snapshot().bearing
        if simWalking { simPos = simPos + Geo.direction(bearing: b) * (1.4 * dt) }
        guard t - simFixAt >= 1 else { return }
        simFixAt = t
        let fix = LocationFix(position: simPos, accuracy: 5,
                              course: simWalking ? Geo.wrap(b) : nil, courseAccuracy: Geo.rad(5),
                              speed: simWalking ? 1.4 : 0, timestamp: Date())
        ingest(fix)
    }
}
