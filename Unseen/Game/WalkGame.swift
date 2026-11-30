import Foundation
import AVFoundation

/// was der spiel-screen beim spazieren anzeigt
struct WalkState: Equatable {
    enum Status: Equatable { case waitingGPS, onRoute, offRoute, wrongWay, finished }
    var status: Status = .waitingGPS
    var progress: Double = 0          // 0...1
    var walked: Double = 0            // m
    var total: Double = 0             // m
    var remainingMinutes: Int = 0
    var elapsed: TimeInterval = 0
    var offDistance: Double = 0
    var nextTurnText: String?
    var nextTurnDelta: Double = 0     // rad, + = rechts
    var nextTurnDistance: Double = 0
    var detail: [String] = []         // debug-zeilen
}

/// "Spazieren" - generierte runde ab startpunkt und zurück.
/// keine erklär-stimme: alles was erklärt werden muss steht in der app.
/// klänge: melodischer leit-klang ~25 m voraus, abbiegung kündigt sich aus der ecke an,
/// falsch -> weicher fehlerton aus richtung des weges (verkehrt rum: von hinten).
/// stimme (optional): nur kurze navigation, keine erklärungen.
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
    private var turnVoice: SpatialAudioEngine.Voice?
    private var target = Vec3.zero
    private var listener = Vec3.zero
    private var lastFix: LocationFix?
    private var hasFix = false
    private var startedAt: TimeInterval = 0
    private var pausedAt: TimeInterval?
    private var pausedTotal: TimeInterval = 0
    private var paused = false
    private var nextPing: TimeInterval = 0
    private var walker = MelodyWalker()
    private var keyIndex = 0
    private var lastNag: TimeInterval = 0
    private var aligner = CourseAligner()
    private var aligning = false
    private var doneAt: TimeInterval?
    private var saidStart = false
    private var announcedTurnS: Double = -1
    private var milestone = 0         // 1 = 25 %, 2 = 50 %, 3 = 75 %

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
        tracker = WalkTracker(line: line, cues: RouteShaper.turnCues(line),
                              almostDoneDistance: 5 * 60 * WalkPlanner.speed)
    }

    // MARK: anzeige

    var state: WalkState {
        var s = WalkState()
        if tracker.finished { s.status = .finished }
        else if !hasFix { s.status = .waitingGPS }
        else if tracker.offRoute { s.status = .offRoute }
        else if tracker.wrongWay { s.status = .wrongWay }
        else { s.status = .onRoute }
        s.total = line.length
        s.walked = tracker.finished ? line.length : tracker.maxProgress
        s.progress = line.length > 0 ? min(1, s.walked / line.length) : 0
        s.remainingMinutes = remainingMinutes
        s.elapsed = elapsed
        s.offDistance = tracker.lastDistance
        if let cue = tracker.upcoming {
            s.nextTurnText = cue.text
            s.nextTurnDistance = max(0, cue.s - tracker.progress)
            s.nextTurnDelta = cue.delta
        }
        s.detail = hud
        return s
    }

    var hud: [String] {
        let p = app.pose.snapshot()
        let acc = config.simulate ? "SIM" : (lastFix.map { "±\(Int($0.accuracy)) m" } ?? "–")
        return [
            "Route \(Int(line.length)) m · \(tracker.cues.count) Abzweige · Führung \(guidance.label)",
            "Abstand zum Weg \(Int(tracker.lastDistance)) m · GPS \(acc)",
            "Kopf \(Int(Geo.deg(p.bearing)))° · Tracking \(p.headFresh ? "live" : "aus (GPS-Kurs)")\(aligning ? " · richtet aus" : "")",
        ]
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
        turnVoice = app.audio.acquireVoice()
        if let b = beacon { app.audio.setReverbBlend(b, 0.25) }
        if let v = turnVoice { app.audio.setReverbBlend(v, 0.3) }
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

        // kein vortrag, nur ein kurzer start-klang
        app.audio.playCue(app.sounds.walkStart, volume: 0.6)
        Haptics.success()
        nextPing = now + 1.4
    }

    func stop() {
        if let b = beacon { app.audio.release(b) }
        if let v = turnVoice { app.audio.release(v) }
        beacon = nil
        turnVoice = nil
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

        // stimme: nur einmal die startrichtung, knapp
        if !saidStart, guidance.usesVoice, t - startedAt > 1.5, !app.speech.isSpeaking {
            saidStart = true
            let rel = Geo.bearing(from: listener, to: tracker.carrot(ahead: 25)) - app.pose.snapshot().bearing
            app.speech.say("Los, \(Geo.describe(relative: rel)).")
        }

        let lost = tracker.offRoute || tracker.wrongWay
        let goal = tracker.offRoute ? tracker.rejoinPoint(for: target) : tracker.carrot(ahead: 25)
        app.audio.setPosition(b, world: goal)

        if guidance.usesSounds, t >= nextPing {
            if lost {
                app.audio.trigger(b, buffer: app.sounds.softError, volume: 0.75)
                nextPing = t + 1.6
            } else {
                // generative melodie, nie zweimal gleich. auf geraden ruhiger, vor abbiegungen dichter
                let soon = (tracker.nextCue?.distance ?? 999) < 60
                let base = soon ? 1.0 : 1.6
                let step = walker.next()
                if let n = step.note {
                    let keys = app.sounds.beaconKeys[keyIndex % app.sounds.beaconKeys.count]
                    app.audio.trigger(b, buffer: keys[min(n, keys.count - 1)], volume: app.audio.mixWithOthers ? 0.9 : 0.65)
                }
                nextPing = t + base * (step.note == nil && soon ? 0.6 : step.gap)
            }
        }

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

    /// auf nachfrage: kurz und knapp
    private func status() {
        Haptics.tick(0.5)
        nextPing = now
        if tracker.finished { return }
        if tracker.offRoute || tracker.wrongWay {
            speakLost(interrupt: true)
            return
        }
        var text = "Noch \(remainingMinutes) Minuten."
        if let c = tracker.nextCue, c.distance < 300 {
            text += " In \(Int((c.distance / 10).rounded() * 10)) Metern \(c.text)."
        }
        app.speech.say(text, interrupt: true)
    }

    private func startAlign() {
        app.audio.playCue(app.sounds.confirm, volume: 0.5)
        Haptics.tick(0.6)
        guard !config.simulate else { return }
        aligning = true
        aligner.reset()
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
                        app.audio.playCue(app.sounds.confirm, volume: 0.4)
                    }
                } else if app.settings.courseCorrection {
                    app.pose.nudge(toward: c, gain: 0.04)
                }
            }
        }

        guard fix.accuracy <= 50 else { return }
        for e in tracker.update(position: fix.position, accuracy: fix.accuracy) { handle(event: e) }
        checkMilestones()
    }

    private func handle(event e: WalkTracker.Event) {
        switch e {
        case .cue(let text):
            let cue = tracker.cues[max(0, tracker.nextCueIndex - 1)]
            announceTurn(cue, text: text)
        case .offRoute:
            Haptics.warning()
            lastNag = now
            nextPing = now
            if guidance.usesVoice { speakLost() }
        case .wrongDirection:
            Haptics.warning()
            lastNag = now
            nextPing = now
            if guidance.usesVoice { app.speech.say("Falsche Richtung, dreh um.", interrupt: true) }
        case .backOnRoute:
            Haptics.tick(0.6)
            nextPing = now + 0.6
            app.audio.playCue(app.sounds.onTrack, volume: 0.5)
            if guidance == .voice { app.speech.say("Passt wieder.") }
        case .halfway:
            break   // läuft über die meilensteine
        case .almostDone:
            if guidance.usesVoice { app.speech.say("Noch fünf Minuten.") }
        case .finished:
            finish()
        }
    }

    /// abbiegung: klang aus der ecke + haptik (rechts = 2x, links = 1x lang) + optional stimme
    private func announceTurn(_ cue: RouteCue, text: String) {
        guard cue.s != announcedTurnS else { return }
        announcedTurnS = cue.s
        keyIndex += 1   // neuer abschnitt, neue tonart
        Haptics.turn(right: cue.delta > 0)
        if guidance.usesSounds, let v = turnVoice {
            app.audio.setPosition(v, world: line.point(at: cue.s))
            app.audio.trigger(v, buffer: app.sounds.turnCue, volume: 0.7)
        }
        if guidance.usesVoice { app.speech.say("Gleich \(text).") }
    }

    private func checkMilestones() {
        guard line.length > 0, !tracker.finished else { return }
        let reached = Int(tracker.maxProgress / line.length * 4)   // 0..3
        guard reached > milestone, reached <= 3 else { return }
        milestone = reached
        app.audio.playCue(app.sounds.milestone, volume: 0.45)
        if reached == 2, guidance == .voice { app.speech.say("Halbzeit.") }
    }

    private func speakLost(interrupt: Bool = false) {
        if tracker.wrongWay && !tracker.offRoute {
            app.speech.say("Falsche Richtung, dreh um.", interrupt: interrupt)
            return
        }
        let goal = tracker.rejoinPoint(for: target)
        let rel = Geo.bearing(from: target, to: goal) - app.pose.snapshot().bearing
        app.speech.say("Vom Weg ab. Der Weg ist \(Geo.describe(relative: rel)).", interrupt: interrupt)
    }

    private func finish() {
        doneAt = now
        if let b = beacon { app.audio.silence(b) }
        app.audio.playCue(app.sounds.collect, volume: 0.7)
        Haptics.success()
        if guidance.usesVoice {
            app.speech.say("Geschafft. \(Int((elapsed / 60).rounded())) Minuten.")
        }
    }

    // MARK: simulation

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
