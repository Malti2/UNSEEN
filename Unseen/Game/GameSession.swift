import SwiftUI
import AVFoundation
import CallKit

@MainActor
protocol GameMode: AnyObject {
    var title: String { get }
    var hud: [String] { get }
    func start()
    func tick(dt: Double)
    func handle(_ input: PocketInput)
    func setPaused(_ paused: Bool)
    func stop()
}

/// eine laufende runde: game-loop, eingaben, pause/safety, pocket-modus
@MainActor
final class GameSession: ObservableObject, Identifiable {
    let id = UUID()
    let kind: GameKind
    let simulate: Bool
    let walk: WalkConfig?

    @Published private(set) var hud: [String] = []
    @Published private(set) var paused = false
    @Published private(set) var simWalking = false
    @Published private(set) var simDrift = false
    @Published private(set) var simReverse = false
    @Published private(set) var lastInput: String = ""
    @Published private(set) var walkState: WalkState?
    /// eigene musik läuft mit, airpod-tasten gehören der musik
    @Published private(set) var musicMode = false

    private unowned let app: AppModel
    private var mode: GameMode?
    private var timer: Timer?
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var frame = 0
    private var observers: [NSObjectProtocol] = []

    var title: String {
        if let m = mode { return m.title }
        switch kind {
        case .listen: return "Lauschen"
        case .hunt: return "Echo-Jagd"
        case .walk: return "Spazieren"
        }
    }

    init(kind: GameKind, simulate: Bool, walk: WalkConfig? = nil, app: AppModel) {
        self.kind = kind
        self.simulate = simulate
        self.walk = walk
        self.app = app
    }

    func start() {
        let a = app
        musicMode = walk?.music ?? false
        a.audio.start(mixWithOthers: musicMode)

        // pocket-modus: bildschirm bleibt an bis der näherungssensor verdeckt ist -> display aus,
        // app bleibt aktiv (haptik geht weiter), touches durch den stoff werden ignoriert
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isProximityMonitoringEnabled = true
        Haptics.prepare()

        a.audio.setAmbience(a.settings.ambience && !musicMode ? a.sounds.wind : nil, volume: kind == .listen ? 0.2 : 0.1)

        let m: GameMode
        if kind == .walk, let w = walk {
            m = WalkGame(app: a, config: w)
        } else if kind == .hunt {
            m = HuntGame(app: a, simulate: simulate)
        } else {
            m = ListenGame(app: a)
        }
        mode = m

        a.pocket.onInput = { [weak self] input in
            Task { @MainActor in self?.handle(input) }
        }
        a.pocket.activate(title: "UNSEEN · \(m.title)",
                          remote: !musicMode,
                          knockEnabled: a.settings.knockEnabled,
                          knockThreshold: a.settings.knockThreshold)
        observe()
        m.start()

        lastTick = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        hud = m.hud
        walkState = (m as? WalkGame)?.state
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        mode?.stop()
        mode = nil
        app.pocket.onInput = nil
        app.pocket.deactivate()
        app.speech.stop()
        app.audio.stopAll()
        if kind != .listen { app.location.stop() }
        UIApplication.shared.isIdleTimerDisabled = false
        UIDevice.current.isProximityMonitoringEnabled = false
    }

    // MARK: input

    func handle(_ input: PocketInput) {
        guard let mode else { return }
        lastInput = label(input)
        if paused {
            // in der pause: 1x oder 3x = weiter, rest ignorieren
            if input != .doubleTap { togglePause() }
            return
        }
        if input == .tripleTap {
            togglePause()
        } else {
            mode.handle(input)
        }
    }

    func togglePause() {
        paused.toggle()
        app.audio.setGameMuted(paused)
        mode?.setPaused(paused)
        app.audio.playCue(paused ? app.sounds.pauseCue : app.sounds.resumeCue, volume: 0.7)
        // kein gerede, ton + haptik reichen
        app.speech.stop()
        if paused { Haptics.warning() } else { Haptics.tick(0.6) }
    }

    private func pauseForSafety() {
        if !paused { togglePause() }
    }

    func toggleSimWalk() {
        if let h = mode as? HuntGame {
            h.simWalking.toggle()
            simWalking = h.simWalking
        } else if let w = mode as? WalkGame {
            w.simWalking.toggle()
            simWalking = w.simWalking
        }
    }

    func toggleSimDrift() {
        guard let w = mode as? WalkGame else { return }
        w.simDrift.toggle()
        simDrift = w.simDrift
    }

    func toggleSimReverse() {
        guard let w = mode as? WalkGame else { return }
        w.simReverse.toggle()
        simReverse = w.simReverse
    }

    func respawn() {
        (mode as? HuntGame)?.respawn()
    }

    // MARK: loop

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.2, now - lastTick)
        lastTick = now
        mode?.tick(dt: dt)

        // ohne airpods-daten kommt keine orientierung vom motion-thread -> hier nachschieben
        let p = app.pose.snapshot()
        if !p.headFresh { app.audio.setListenerOrientation(bearing: p.bearing, pitch: 0) }

        frame += 1
        if frame % 6 == 0, let m = mode {
            hud = m.hud
            if let w = m as? WalkGame {
                let st = w.state
                if st != walkState { walkState = st }
            }
        }
    }

    private func observe() {
        let nc = NotificationCenter.default
        // airpods raus / bluetooth weg -> sofort pause (sonst brüllt es aus dem lautsprecher)
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            Task { @MainActor in self?.pauseForSafety() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            Task { @MainActor in
                guard let self else { return }
                if type == .began {
                    self.handleInterruption()
                } else {
                    self.app.audio.start()
                    self.app.audio.recover()
                }
            }
        })
    }

    /// beim spazieren: startet jemand musik, mischen wir uns drüber statt stumm zu werden.
    /// bei anruf oder anderen modi: pause
    private func handleInterruption() {
        let inCall = CXCallObserver().calls.contains { !$0.hasEnded }
        guard kind == .walk, !paused, !musicMode, !inCall else {
            pauseForSafety()
            return
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let self, self.mode != nil else { return }
            self.app.pocket.disableRemote()
            self.app.audio.setAmbience(nil)
            self.app.audio.start(mixWithOthers: true)
            self.app.audio.recover()
            if self.app.audio.isRunning {
                self.musicMode = true
                Haptics.tick(0.5)
            } else {
                self.pauseForSafety()
            }
        }
    }

    private func label(_ i: PocketInput) -> String {
        switch i {
        case .tap: return "1× gedrückt"
        case .doubleTap: return "2× gedrückt"
        case .tripleTap: return "3× gedrückt"
        case .knock: return "geklopft"
        }
    }
}
