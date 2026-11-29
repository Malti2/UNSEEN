import Foundation

/// "Lauschen" - im stehen/sitzen, kein gps.
/// ein irrlicht schwirrt irgendwo um dich. kopf drehen bis es genau vorne klingt, dann 1x drücken.
/// das tiefe fauchen ist ein schatten: den nicht fangen, sondern vorbeiziehen lassen.
@MainActor
final class ListenGame: GameMode {
    private enum Kind { case wisp, shadow }

    private struct Target {
        var kind: Kind
        var azimuth: Double      // rad, im kopf-frame (0 = startblick)
        var speed: Double        // rad/s, 0 = steht
        var spawned: TimeInterval
        var lifetime: Double
    }

    let title = "Lauschen"

    private unowned let app: AppModel
    private var voice: SpatialAudioEngine.Voice?
    private var target: Target?
    private var spawnAt: TimeInterval?
    private var level = 1
    private var caughtInRound = 0
    private let perRound = 6
    private var score = 0
    private var lives = 3
    private var avoided = 0
    private var escaped = 0
    private var gameOver = false
    private var paused = false
    private var pausedAt: TimeInterval?
    private var startedAt: TimeInterval = 0
    private var nextTickAt: TimeInterval = 0
    private var errDeg: Double = 180
    private let distance = 2.5

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// wie genau man draufschauen muss
    private var tolerance: Double { max(7, 16 - Double(level - 1) * 1.5) }

    init(app: AppModel) { self.app = app }

    var hud: [String] {
        let p = app.pose.snapshot()
        var lines = [
            "Level \(level) · \(score) gefangen · Leben \(lives)",
            "Kopf \(Int(Geo.deg(p.bearing)))° · Tracking \(p.headFresh ? "live" : "AUS")",
        ]
        if gameOver {
            lines.append("Spiel vorbei – 1× drücken für neue Runde")
        } else if let t = target {
            lines.append("\(t.kind == .wisp ? "Irrlicht" : "Schatten") · Abweichung \(Int(errDeg))° (Ziel < \(Int(tolerance))°)")
        } else {
            lines.append("warte auf nächstes Ziel …")
        }
        lines.append("Schatten ausgewichen \(avoided) · entwischt \(escaped)")
        return lines
    }

    func start() {
        app.compassCalibrated = false
        app.pose.recenter(to: 0)
        app.audio.worldScale = 1
        app.audio.setListener(position: .zero)
        app.pose.setPosition(.zero)
        voice = app.audio.acquireVoice()
        startedAt = now
        app.speech.say("Lauschen. Irgendwo um dich schwirrt ein Irrlicht. Dreh den Kopf, bis es genau vor dir klingt, dann drück einmal auf den AirPod. Das tiefe Fauchen ist ein Schatten. Den lässt du vorbeiziehen.")
        spawnAt = now + 1.0
    }

    func stop() {
        if let v = voice { app.audio.release(v) }
        voice = nil
    }

    func setPaused(_ p: Bool) {
        paused = p
        if p {
            pausedAt = now
        } else if let at = pausedAt {
            // lebenszeit vom ziel um die pause verschieben
            let d = now - at
            target?.spawned += d
            if let s = spawnAt { spawnAt = s + d }
            pausedAt = nil
        }
    }

    func tick(dt: Double) {
        guard !paused, !gameOver else { return }
        let t0 = now

        guard var t = target else {
            if let s = spawnAt, t0 >= s, !app.speech.isSpeaking { spawn() }
            return
        }

        if t.speed != 0 {
            t.azimuth = Geo.wrap(t.azimuth + t.speed * dt)
            if Double.random(in: 0..<1) < dt * 0.15 { t.speed = -t.speed }   // ab und zu richtungswechsel
            target = t
            place(t)
        }

        let p = app.pose.snapshot()
        errDeg = Geo.deg(abs(Geo.wrap(t.azimuth - p.bearing)))

        // hilfs-ticker: je näher, desto schneller (+ haptik)
        if app.settings.helperTicks, errDeg < 45, t0 >= nextTickAt {
            let k = errDeg / 45
            nextTickAt = t0 + 0.05 + k * 0.4
            let locked = errDeg <= tolerance
            app.audio.playCue(app.sounds.tick, volume: Float(locked ? 0.45 : 0.12 + (1 - k) * 0.2))
            Haptics.tick(locked ? 0.9 : 0.25 + (1 - k) * 0.4)
        }

        if t0 - t.spawned > t.lifetime { expire(t) }
    }

    func handle(_ input: PocketInput) {
        if gameOver {
            if input == .tap || input == .knock { restart() }
            return
        }
        switch input {
        case .tap, .knock:
            attempt()
        case .doubleTap:
            // drift weg: aktueller blick = 0°
            app.pose.recenter(to: 0)
            app.audio.playCue(app.sounds.confirm)
            Haptics.tick(0.7)
            app.speech.say("Zentriert.", interrupt: true)
        case .tripleTap:
            break   // macht die session (pause)
        }
    }

    // MARK: intern

    private func spawn() {
        let p = app.pose.snapshot()
        // nicht direkt vor die nase, man soll suchen
        let away = Geo.rad(Double.random(in: 70...180)) * (Bool.random() ? 1 : -1)
        let kind: Kind = (score >= 2 && Double.random(in: 0..<1) < 0.28) ? .shadow : .wisp
        var speed = 0.0
        if level >= 3 {
            speed = Geo.rad(Double.random(in: 6...(6 + Double(level) * 4))) * (Bool.random() ? 1 : -1)
        }
        let t = Target(kind: kind,
                       azimuth: Geo.wrap(p.bearing + away),
                       speed: kind == .shadow ? speed * 0.5 : speed,
                       spawned: now,
                       lifetime: kind == .shadow ? 7 : max(9, 18 - Double(level)))
        target = t
        spawnAt = nil
        place(t)
        if let v = voice {
            app.audio.setReverbBlend(v, 0.2)
            app.audio.loop(v, buffer: kind == .wisp ? app.sounds.wisp : app.sounds.shadow,
                           volume: kind == .wisp ? 0.9 : 1.0)
        }
    }

    private func place(_ t: Target) {
        guard let v = voice else { return }
        app.audio.setPosition(v, world: Geo.direction(bearing: t.azimuth) * distance)
    }

    private func clearTarget() {
        if let v = voice { app.audio.silence(v) }
        target = nil
    }

    private func attempt() {
        guard let t = target else {
            app.audio.playCue(app.sounds.miss, volume: 0.4)
            return
        }
        guard errDeg <= tolerance else {
            // daneben: dumpfer ton, kein abzug
            app.audio.playCue(app.sounds.miss, volume: 0.6)
            Haptics.tick(0.3)
            return
        }
        clearTarget()
        switch t.kind {
        case .wisp:
            score += 1
            caughtInRound += 1
            app.audio.playCue(app.sounds.catchCue, volume: 0.8)
            Haptics.success()
            if caughtInRound >= perRound {
                levelUp()
            } else {
                if score % 3 == 0 { app.speech.say("\(score).") }
                spawnAt = now + 1.2
            }
        case .shadow:
            lives -= 1
            app.audio.playCue(app.sounds.fail, volume: 0.8)
            Haptics.error()
            if lives <= 0 {
                endGame()
            } else {
                app.speech.say("Autsch, ein Schatten. Noch \(lives) Leben.")
                spawnAt = now + 1.5
            }
        }
    }

    private func expire(_ t: Target) {
        clearTarget()
        switch t.kind {
        case .shadow:
            avoided += 1
            app.audio.playCue(app.sounds.pass, volume: 0.6)
            spawnAt = now + 1.0
        case .wisp:
            escaped += 1
            app.audio.playCue(app.sounds.fail, volume: 0.35)
            app.speech.say("Entwischt.")
            spawnAt = now + 1.5
        }
    }

    private func levelUp() {
        level += 1
        caughtInRound = 0
        var text = "Level \(level)."
        if level == 3 { text += " Ab jetzt bewegen sich die Irrlichter." }
        else if level > 3 { text += " Sie werden schneller." }
        app.speech.say(text)
        spawnAt = now + 1.5
    }

    private func endGame() {
        gameOver = true
        let secs = Int(now - startedAt)
        app.speech.say("Spiel vorbei. \(score) Irrlichter gefangen, Level \(level), in \(secs / 60) Minuten und \(secs % 60) Sekunden. Drück einmal für eine neue Runde.")
    }

    private func restart() {
        level = 1; caughtInRound = 0; score = 0; lives = 3; avoided = 0; escaped = 0
        gameOver = false
        startedAt = now
        app.speech.say("Neue Runde.")
        spawnAt = now + 1.0
    }
}
