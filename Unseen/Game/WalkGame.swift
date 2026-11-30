import Foundation
import AVFoundation

/// "Spazieren" - generierte runde ab startpunkt und zurück.
/// führung per stimme, per leit-klang aus der richtigen richtung, oder beides.
/// falsch gelaufen: der fehlerton kommt räumlich aus der richtung, wo der weg ist
/// (beim verkehrt-herum-laufen also von hinten). wieder richtig -> normaler weicher klang.
@MainActor
final class WalkGame: GameMode {
    let title = "Spazieren"
    var simWalking = false
    var simDrift = false
    var simReverse = false

    private unowned let app: AppModel
    private let config: WalkConfig
    private let line: RouteLine
    private var tracker: WalkTracker

    private var beacon: SpatialAudioEngine.Voice?
    private var target = Vec3.zero       // letzte gps-position
    private var listener = Vec3.zero     // geglättet
    private var lastFix: LocationFix?
    private var hasFix = false
    private var startedAt: TimeInterval = 0
    private var pausedAt: TimeInterval?
    private var pausedTotal: TimeInterval = 0
    private var paused = false
    private var nextPing: TimeInterval = 0
    private var lastNag: TimeInterval = 0
    private var aligner = CourseAligner()
    private var aligning = false
    private var doneAt: TimeInterval?
    private var saidStart = false

    // simulation
    private var simS = 0.0
    private var simLateral = 0.0
    private var simFixAt: TimeInterval = 0

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var guidance: WalkGuidance { config.guidance }

    init(app: AppModel, config: WalkConfig) {
        self.app = app
        self.config = config
        let o = config.route.start
        let pts = config.route.coordinates.map {
            Geo.enu(lat: $0.latitude, lon: $0.longitude, originLat: o.latitude, originLon: o.longitude)
        }
        let line = RouteLine(points: pts)
        self.line = line
        // abbiegungen selbst aus der geometrie, mapkit-texte passen nach dem stummel-schneiden nicht mehr
        let cues = RouteShaper.turnCues(line)
        tracker = WalkTracker(line: line, cues: cues, almostDoneDistance: 5 * 60 * WalkPlanner.speed)
    }

    var hud: [String] {
        let p = app.pose.snapshot()
        var lines: [String] = []
        let mins = Int((elapsed / 60).rounded(.down))
        lines.append("\(Int(tracker.maxProgress)) / \(Int(line.length)) m · \(mins) min · noch ~\(remainingMinutes) min")
        if tracker.finished {
            lines.append("ZURÜCK AM START")
        } else if !hasFix {
            lines.append("warte auf GPS …")
        } else if tracker.offRoute {
            lines.append("VOM WEG AB · \(Int(tracker.lastDistance)) m daneben")
        } else if tracker.wrongWay {
            lines.append("FALSCHE RICHTUNG")
        } else {
            lines.append("auf dem Weg · \(Int(tracker.lastDistance)) m Abstand")
        }
        if let c = tracker.nextCue {
            lines.append("Nächste in \(Int(c.distance)) m: \(c.text)")
        }
        let acc = config.simulate ? "SIM" : (lastFix.map { "±\(Int($0.accuracy)) m" } ?? "–")
        lines.append("GPS \(acc) · Führung: \(guidance.label)")
        lines.append("Kopf \(Int(Geo.deg(p.bearing)))° · Tracking \(p.headFresh ? "live" : "AUS (GPS-Kurs)")\(aligning ? " · richte aus …" : "")")
        return lines
    }

    private var elapsed: TimeInterval {
        let end = doneAt ?? pausedAt ?? now
        return max(0, end - startedAt - pausedTotal)
    }

    private var remainingMinutes: Int {
        Int((tracker.remaining / WalkPlanner.speed / 60).rounded(.up))
    }

    // MARK: lifecycle

    func start() {
        app.audio.worldScale = 0.2
        beacon = app.audio.acquireVoice()
        if let b = beacon { app.audio.setReverbBlend(b, 0.25) }
        startedAt = now

        if config.simulate {
            hasFix = true
        } else {
            app.location.setOrigin(config.route.start)
            app.location.onFix = { [weak self] fix in
                Task { @MainActor in self?.ingest(fix) }
            }
            app.location.start()
        }
        aligning = !app.compassCalibrated && !config.simulate

        var text = "Spaziergang. Etwa \(Int(config.route.minutes.rounded())) Minuten, \(km(line.length)) Kilometer, und zurück zum Start. "
        switch guidance {
        case .voice: text += "Ich sag dir, wo's langgeht."
        case .sounds: text += "Folge dem weichen Klang. Kommt ein dumpfer Ton, bist du falsch, dann geh dorthin, wo er herkommt."
        case .both: text += "Folge dem Klang, ich sag dir die Abzweigungen."
        }
        text += " Einmal drücken: wo bin ich. Dreimal: Pause."
        if aligning { text += " Geh einfach los, ich richte mich unterwegs aus." }
        if config.simulate { text += " Simulation: tipp auf Gehen." }
        app.speech.say(text)
        nextPing = now + 2
    }

    func stop() {
        if let b = beacon { app.audio.release(b) }
        beacon = nil
        app.location.onFix = nil
    }

    func setPaused(_ p: Bool) {
        paused = p
        if p {
            pausedAt = now
            simWalking = false
        } else if let at = pausedAt {
            pausedTotal += now - at
            pausedAt = nil
        }
    }

    // MARK: loop

    func tick(dt: Double) {
        guard !paused else { return }
        let t = now
        if config.simulate { simulate(dt: dt, now: t) }
        guard hasFix else { return }

        listener = listener.lerp(to: target, min(1, dt * 1.5))
        app.pose.setPosition(listener)
        app.audio.setListener(position: listener)

        guard !tracker.finished, let b = beacon else { return }

        // einmal am anfang sagen, wohin's losgeht
        if !saidStart, guidance.usesVoice, t - startedAt > 2, !app.speech.isSpeaking {
            saidStart = true
            let rel = Geo.bearing(from: listener, to: tracker.carrot(ahead: 25)) - app.pose.snapshot().bearing
            app.speech.say("Los geht's. Der Weg startet \(Geo.describe(relative: rel)).")
        }

        // leit-klang: auf dem weg ein stück voraus, daneben am wiedereinstieg.
        // beim verkehrt-herum-laufen liegt "voraus" hinter einem -> klang kommt von hinten
        let lost = tracker.offRoute || tracker.wrongWay
        let goal = tracker.offRoute ? tracker.rejoinPoint(for: target) : tracker.carrot(ahead: 25)
        app.audio.setPosition(b, world: goal)

        if guidance.usesSounds, t >= nextPing {
            if lost {
                app.audio.trigger(b, buffer: app.sounds.softError, volume: 0.75)
                nextPing = t + 1.6
            } else {
                app.audio.trigger(b, buffer: app.sounds.beacon, volume: 0.7)
                nextPing = t + 1.5
            }
        }

        // stimme: alle 20 s erinnern solange man daneben ist
        if guidance.usesVoice, lost, t - lastNag > 20 {
            lastNag = t
            speakLost()
        }
    }

    // MARK: input

    func handle(_ input: PocketInput) {
        switch input {
        case .tap:
            status()
        case .knock:
            if config.simulate || (lastFix?.speed ?? 0) < 0.8 { status() }
        case .doubleTap:
            startAlign()
        case .tripleTap:
            break
        }
    }

    private func status() {
        Haptics.tick(0.5)
        nextPing = now   // sofort pingen, damit man die richtung hört
        if tracker.finished {
            app.speech.say("Du bist schon zurück am Start.", interrupt: true)
            return
        }
        if tracker.offRoute || tracker.wrongWay {
            speakLost(interrupt: true)
            return
        }
        var text = "Noch etwa \(remainingMinutes) Minuten, \(Geo.spokenDistance(tracker.remaining))."
        if let c = tracker.nextCue, c.distance < 400 {
            text += " Als Nächstes in \(Geo.spokenDistance(c.distance)): \(c.text)."
        } else {
            text += " Erstmal dem Weg folgen."
        }
        app.speech.say(text, interrupt: true)
    }

    private func startAlign() {
        if config.simulate {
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
        if !hasFix {
            hasFix = true
            listener = fix.position
        }
        target = fix.position

        if let c = fix.course, fix.speed > 1.0, (fix.courseAccuracy ?? Geo.rad(25)) < Geo.rad(35) {
            app.pose.setFallbackBearing(c)
            if !config.simulate {
                if aligning {
                    if let mean = aligner.add(course: c) {
                        app.pose.recenter(to: mean)
                        aligning = false
                        aligner.reset()
                        app.audio.playCue(app.sounds.confirm, volume: 0.5)
                        if guidance.usesVoice { app.speech.say("Ausgerichtet.") }
                    }
                } else if app.settings.courseCorrection {
                    app.pose.nudge(toward: c, gain: 0.04)
                }
            }
        }

        // zu ungenau -> nix bewerten, sonst gibt's falschen alarm
        guard fix.accuracy <= 50 else { return }
        for e in tracker.update(position: fix.position, accuracy: fix.accuracy) { handle(event: e) }
    }

    private func handle(event e: WalkTracker.Event) {
        switch e {
        case .cue(let text):
            Haptics.tick(0.5)
            if guidance.usesVoice { app.speech.say("Gleich \(text).") }
        case .offRoute:
            Haptics.warning()
            lastNag = now
            nextPing = now   // fehlerton sofort, aus richtung des weges
            if guidance.usesVoice { speakLost() }
        case .wrongDirection:
            Haptics.warning()
            lastNag = now
            nextPing = now
            if guidance.usesVoice { app.speech.say("Falsche Richtung. Dreh bitte um.", interrupt: true) }
        case .backOnRoute:
            Haptics.tick(0.6)
            nextPing = now + 0.6
            if guidance.usesSounds { app.audio.playCue(app.sounds.onTrack, volume: 0.5) }
            if guidance.usesVoice { app.speech.say("Wieder auf dem Weg.") }
        case .halfway:
            if guidance.usesVoice {
                app.speech.say("Halbzeit. Ab hier geht's zurück Richtung Start.")
            } else {
                app.audio.playCue(app.sounds.confirm, volume: 0.4)
            }
        case .almostDone:
            if guidance.usesVoice { app.speech.say("Noch etwa fünf Minuten.") }
        case .finished:
            finish()
        }
    }

    private func speakLost(interrupt: Bool = false) {
        if tracker.wrongWay && !tracker.offRoute {
            app.speech.say("Falsche Richtung. Dreh bitte um.", interrupt: interrupt)
            return
        }
        let goal = tracker.rejoinPoint(for: target)
        let rel = Geo.bearing(from: target, to: goal) - app.pose.snapshot().bearing
        let d = (goal - target).horizontalLength
        let dist = d < 12 ? "ganz nah" : "etwa \(Geo.spokenDistance(d))"
        app.speech.say("Du bist vom Weg abgekommen. Der Weg ist \(Geo.describe(relative: rel)), \(dist).", interrupt: interrupt)
    }

    private func finish() {
        doneAt = now
        if let b = beacon { app.audio.silence(b) }
        app.audio.playCue(app.sounds.collect, volume: 0.7)
        Haptics.success()
        let mins = Int((elapsed / 60).rounded())
        app.speech.say("Zurück am Start. \(mins) Minuten, \(km(line.length)) Kilometer. Schöner Spaziergang.")
    }

    // MARK: helfer

    private func km(_ m: Double) -> String {
        String(format: "%.1f", m / 1000).replacingOccurrences(of: ".", with: ",")
    }

    /// läuft die route virtuell ab. "abweichen" schiebt einen seitlich weg, "umdrehen" läuft rückwärts
    private func simulate(dt: Double, now t: TimeInterval) {
        if simWalking { simS = Geo.clamp(simS + (simReverse ? -1.3 : 1.3) * dt, 0, line.length) }
        simLateral = simDrift ? min(45, simLateral + 1.5 * dt) : max(0, simLateral - 3 * dt)
        guard t - simFixAt >= 1 else { return }
        simFixAt = t
        let routeDir = line.bearing(at: simS)
        let b = simReverse ? Geo.wrap(routeDir + .pi) : routeDir
        let pos = line.point(at: simS) + Geo.direction(bearing: routeDir + .pi / 2) * simLateral
        if !app.pose.snapshot().headFresh { app.pose.setFallbackBearing(b) }
        ingest(LocationFix(position: pos, accuracy: 5,
                           course: simWalking ? b : nil, courseAccuracy: Geo.rad(5),
                           speed: simWalking ? 1.3 : 0, timestamp: Date()))
    }
}
