import SwiftUI
import Combine

enum GameKind {
    case listen   // lauschen: stehen/sitzen, nur kopf
    case hunt     // echo-jagd: draußen gehen, gps
    case walk     // spazieren: generierte runde
}

/// hält alle dienste zusammen. eine instanz für die ganze app
@MainActor
final class AppModel: ObservableObject {
    let settings: AppSettings
    let pose: PoseStore
    let audio: SpatialAudioEngine
    let sounds: SoundBank
    let head: HeadTracker
    let location: LocationTracker
    let pocket: PocketController
    let speech: Announcer

    @Published var session: GameSession?
    @Published private(set) var headFresh = false
    @Published private(set) var headingDeg: Double = 0
    @Published var compassCalibrated = false
    @Published private(set) var testRunning = false
    /// wird nach dem schließen des setup-sheets gestartet (zwei modals gleichzeitig mag swiftui nicht)
    var pendingWalk: WalkConfig?

    private var bag = Set<AnyCancellable>()
    private var refresh: Timer?

    init() {
        let settings = AppSettings()
        let pose = PoseStore()
        let audio = SpatialAudioEngine()
        self.settings = settings
        self.pose = pose
        self.audio = audio
        sounds = SoundBank(format: audio.monoFormat)
        head = HeadTracker(pose: pose)
        location = LocationTracker()
        pocket = PocketController()
        speech = Announcer()

        pose.audio = audio
        speech.audio = audio

        settings.$invertYaw.sink { [pose] v in pose.setYawInverted(v) }.store(in: &bag)
        settings.$volumeLimit.sink { [audio] v in audio.masterVolume = Float(v) }.store(in: &bag)
        settings.$haptics.sink { v in Haptics.enabled = v }.store(in: &bag)

        // durchreichen damit die views neu rendern
        head.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        location.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)

        head.start()

        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshStatus() }
        }
        RunLoop.main.add(t, forMode: .common)
        refresh = t
    }

    private func refreshStatus() {
        let p = pose.snapshot()
        if headFresh != p.headFresh { headFresh = p.headFresh }
        let d = Geo.deg(p.bearing)
        if abs(d - headingDeg) > 0.5 { headingDeg = d }
    }

    // MARK: spiel

    func startGame(_ kind: GameKind, simulate: Bool, walk: WalkConfig? = nil) {
        session?.stop()
        // beim spazieren hält man das iphone beim starten eh vor sich -> gleich am kompass ausrichten
        if kind == .walk, !compassCalibrated { calibrateWithCompass() }
        let s = GameSession(kind: kind, simulate: simulate, walk: walk, app: self)
        session = s
        s.start()
    }

    func launchPendingWalk() {
        guard let w = pendingWalk else { return }
        pendingWalk = nil
        startGame(.walk, simulate: w.simulate, walk: w)
    }

    func endGame() {
        session?.stop()
        session = nil
    }

    // MARK: kalibrierung

    /// iphone flach vor sich, oberkante nach vorn, geradeaus schauen -> kopf-frame an kompass hängen
    @discardableResult
    func calibrateWithCompass() -> Bool {
        guard headFresh, let h = location.phoneHeading else { return false }
        pose.recenter(to: h)
        compassCalibrated = true
        return true
    }

    /// irrlicht fest 90° rechts. kopf nach rechts drehen -> es muss nach vorne wandern
    func runDirectionTest() {
        guard !testRunning, session == nil else { return }
        testRunning = true
        audio.start()
        guard let v = audio.acquireVoice() else { testRunning = false; return }
        let p = pose.snapshot()
        audio.worldScale = 1
        audio.setListener(position: .zero)
        pose.setPosition(.zero)
        audio.setPosition(v, world: Geo.direction(bearing: p.bearing + .pi / 2) * 2)
        audio.loop(v, buffer: sounds.wisp, volume: 0.9)
        speech.say("Das Irrlicht sollte jetzt rechts von dir sein. Dreh den Kopf langsam nach rechts, dann wandert es nach vorne. Wandert es stattdessen nach hinten, schalte in den Einstellungen Richtung umkehren ein.")
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 16_000_000_000)
            guard let self else { return }
            self.audio.release(v)
            if self.session == nil { self.audio.stopAll() }
            self.testRunning = false
        }
    }
}
