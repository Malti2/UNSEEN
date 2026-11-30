import Foundation
import AVFoundation

/// dünne schicht über AVAudioEngine + AVAudioEnvironmentNode (HRTF).
/// game-code redet nur ENU-welt-koordinaten, das mapping auf AV-koordinaten passiert hier.
/// PHASE könnte später hinter dieselbe schnittstelle.
final class SpatialAudioEngine {
    final class Voice {
        let player: AVAudioPlayerNode
        fileprivate(set) var inUse = false
        fileprivate(set) var loopBuffer: AVAudioPCMBuffer?
        fileprivate(set) var worldPosition = Vec3.zero
        init(player: AVAudioPlayerNode) { self.player = player }
    }

    let engine = AVAudioEngine()
    let environment = AVAudioEnvironmentNode()
    let monoFormat: AVAudioFormat

    /// welt-meter -> audio-meter. draußen skaliert man runter damit 60 m noch hörbar sind
    var worldScale: Double = 1.0

    private let cueMixer = AVAudioMixerNode()
    private var voices: [Voice] = []
    private var cuePlayers: [AVAudioPlayerNode] = []
    private var cueIndex = 0
    private let ambiencePlayer = AVAudioPlayerNode()
    private var ambienceBuffer: AVAudioPCMBuffer?
    private var ambienceLevel: Float = 0.2

    private var ducked = false
    private var muted = false
    private var configObserver: NSObjectProtocol?

    var masterVolume: Float {
        get { engine.mainMixerNode.outputVolume }
        set { engine.mainMixerNode.outputVolume = newValue }
    }

    var isRunning: Bool { engine.isRunning }

    init(voiceCount: Int = 10) {
        let hw = engine.outputNode.outputFormat(forBus: 0)
        let sr = hw.sampleRate > 0 ? hw.sampleRate : 48_000
        monoFormat = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let stereo = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!

        engine.attach(environment)
        engine.attach(cueMixer)
        engine.attach(ambiencePlayer)
        engine.connect(environment, to: engine.mainMixerNode, format: stereo)
        engine.connect(cueMixer, to: engine.mainMixerNode, format: stereo)
        engine.connect(ambiencePlayer, to: cueMixer, format: monoFormat)

        // feste pools, damit der graph zur laufzeit nicht umgebaut wird
        for _ in 0..<voiceCount {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: environment, format: monoFormat)   // mono ist pflicht für 3D
            p.renderingAlgorithm = .HRTFHQ
            p.sourceMode = .pointSource
            p.reverbBlend = 0.15
            voices.append(Voice(player: p))
        }
        for _ in 0..<4 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: cueMixer, format: monoFormat)
            cuePlayers.append(p)
        }

        environment.outputType = .headphones
        let dist = environment.distanceAttenuationParameters
        dist.distanceAttenuationModel = .inverse
        dist.referenceDistance = 1
        dist.maximumDistance = 60
        dist.rolloffFactor = 1
        let rev = environment.reverbParameters
        rev.enable = true
        rev.loadFactoryReverbPreset(.mediumHall)
        rev.level = -14

        engine.prepare()

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.recover()
        }
    }

    deinit {
        if let o = configObserver { NotificationCenter.default.removeObserver(o) }
    }

    // MARK: lifecycle

    /// true = eigene musik läuft mit (mixable). dann sind wir NICHT now-playing-app,
    /// die airpod-tasten steuern die musik
    private(set) var mixWithOthers = false

    func start(mixWithOthers mix: Bool? = nil) {
        if let mix { mixWithOthers = mix }
        let s = AVAudioSession.sharedInstance()
        do {
            // nicht mixable -> wir werden now-playing-app -> AirPods-tasten kommen bei uns an
            try s.setCategory(.playback, mode: .default, options: mixWithOthers ? [.mixWithOthers] : [])
            try s.setActive(true)
        } catch {
            print("[audio] session:", error)
        }
        if !engine.isRunning {
            do { try engine.start() } catch { print("[audio] engine start:", error) }
        }
        applyLevels()
    }

    /// nach route-wechsel / unterbrechung: engine neu starten, loops wieder anwerfen
    func recover() {
        if !engine.isRunning {
            do { try engine.start() } catch { print("[audio] restart:", error); return }
        }
        for v in voices where v.inUse {
            if let b = v.loopBuffer {
                v.player.stop()
                v.player.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
                v.player.play()
            }
        }
        if let b = ambienceBuffer {
            ambiencePlayer.stop()
            ambiencePlayer.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            ambiencePlayer.play()
        }
    }

    func stopAll() {
        for v in voices { release(v) }
        for p in cuePlayers { p.stop() }
        setAmbience(nil)
        muted = false
        ducked = false
        mixWithOthers = false
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: voices

    func acquireVoice() -> Voice? {
        guard let v = voices.first(where: { !$0.inUse }) else { return nil }
        v.inUse = true
        v.player.volume = 1
        return v
    }

    func release(_ v: Voice) {
        v.player.stop()
        v.loopBuffer = nil
        v.inUse = false
    }

    func setPosition(_ v: Voice, world: Vec3) {
        v.worldPosition = world
        v.player.position = av(world * worldScale)
    }

    func setReverbBlend(_ v: Voice, _ blend: Float) { v.player.reverbBlend = blend }

    func loop(_ v: Voice, buffer: AVAudioPCMBuffer, volume: Float = 1) {
        guard engine.isRunning else { return }
        v.loopBuffer = buffer
        v.player.volume = volume
        v.player.stop()
        v.player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        v.player.play()
    }

    func trigger(_ v: Voice, buffer: AVAudioPCMBuffer, volume: Float = 1) {
        guard engine.isRunning else { return }
        v.loopBuffer = nil
        v.player.volume = volume
        v.player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !v.player.isPlaying { v.player.play() }
    }

    func silence(_ v: Voice) {
        v.loopBuffer = nil
        v.player.stop()
    }

    // MARK: nicht-räumliche cues (ui-sounds, ticks)

    func playCue(_ buffer: AVAudioPCMBuffer, volume: Float = 0.7) {
        guard engine.isRunning else { return }
        let p = cuePlayers[cueIndex]
        cueIndex = (cueIndex + 1) % cuePlayers.count
        p.volume = volume
        p.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !p.isPlaying { p.play() }
    }

    func setAmbience(_ buffer: AVAudioPCMBuffer?, volume: Float = 0.2) {
        ambiencePlayer.stop()
        ambienceBuffer = buffer
        ambienceLevel = volume
        guard let buffer, engine.isRunning else { return }
        ambiencePlayer.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
        ambiencePlayer.play()
        applyLevels()
    }

    // MARK: listener

    func setListener(position: Vec3) {
        environment.listenerPosition = av(position * worldScale)
    }

    /// wird vom motion-thread aufgerufen
    func setListenerOrientation(bearing: Double, pitch: Double) {
        let p = Geo.clamp(pitch, -0.8, 0.8)
        let f = Geo.direction(bearing: bearing, elevation: p)
        let up = Vec3(x: -sin(bearing) * sin(p), y: -cos(bearing) * sin(p), z: cos(p))
        environment.listenerVectorOrientation = AVAudio3DVectorOrientation(forward: av(f), up: av(up))
    }

    // MARK: pegel

    func duck(_ on: Bool) { ducked = on; applyLevels() }
    func setGameMuted(_ m: Bool) { muted = m; applyLevels() }

    private func applyLevels() {
        environment.outputVolume = muted ? 0 : (ducked ? 0.35 : 1)
        ambiencePlayer.volume = muted ? 0 : (ducked ? ambienceLevel * 0.4 : ambienceLevel)
    }

    /// ENU (x ost, y nord, z oben) -> AV (x rechts, y oben, -z vorne bei blick nach nord)
    private func av(_ v: Vec3) -> AVAudio3DPoint {
        AVAudio3DPoint(x: Float(v.x), y: Float(v.z), z: Float(-v.y))
    }
}
