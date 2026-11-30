import Foundation
import MediaPlayer
import CoreMotion

enum PocketInput: Equatable {
    case tap        // AirPods 1x drücken (play/pause)
    case doubleTap  // AirPods 2x (next track)
    case tripleTap  // AirPods 3x (previous track)
    case knock      // 2x aufs iphone in der tasche klopfen
}

/// "blind controller": AirPods-stiel über die remote commands + doppelklopfen per beschleunigungssensor.
/// keine hardware-tasten-hacks, nur offizielle wege. klappt nur wenn wir die now-playing-app sind
/// (aktive .playback-session, nicht mixable, audio läuft).
final class PocketController {
    var onInput: ((PocketInput) -> Void)?

    private var targets: [(MPRemoteCommand, Any)] = []
    private let motion = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "unseen.knock"
        q.maxConcurrentOperationCount = 1
        return q
    }()
    private var knock = KnockDetector()
    private var lastTap: TimeInterval = 0

    func activate(title: String, remote: Bool = true, knockEnabled: Bool, knockThreshold: Double) {
        deactivate()
        if knockEnabled { startKnock(threshold: knockThreshold) }
        guard remote else { return }
        let c = MPRemoteCommandCenter.shared()
        add(c.togglePlayPauseCommand, .tap)
        add(c.playCommand, .tap)
        add(c.pauseCommand, .tap)
        add(c.nextTrackCommand, .doubleTap)
        add(c.previousTrackCommand, .tripleTap)
        c.skipForwardCommand.isEnabled = false
        c.skipBackwardCommand.isEnabled = false
        c.changePlaybackPositionCommand.isEnabled = false
        setNowPlaying(title: title)
    }

    /// musik-modus: airpod-tasten an die musik-app abgeben, klopfen bleibt
    func disableRemote() {
        for (cmd, token) in targets { cmd.removeTarget(token) }
        targets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func deactivate() {
        for (cmd, token) in targets { cmd.removeTarget(token) }
        targets.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        motion.stopDeviceMotionUpdates()
    }

    func setNowPlaying(title: String, subtitle: String = "Audio-AR Prototyp") {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: subtitle,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: 1.0,
        ]
    }

    /// für die on-screen testbuttons
    func simulate(_ input: PocketInput) { emit(input) }

    private func add(_ cmd: MPRemoteCommand, _ input: PocketInput) {
        cmd.isEnabled = true
        let token = cmd.addTarget { [weak self] _ in
            self?.emit(input)
            return .success
        }
        targets.append((cmd, token))
    }

    private func emit(_ input: PocketInput) {
        // play+toggle können doppelt kommen, also entprellen
        if input == .tap {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastTap < 0.25 { return }
            lastTap = now
        }
        onInput?(input)
    }

    private func startKnock(threshold: Double) {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        var k = KnockDetector()
        k.threshold = threshold
        motionQueue.addOperation { self.knock = k }
        motion.deviceMotionUpdateInterval = 1.0 / 100.0
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] m, _ in
            guard let self, let m else { return }
            let a = m.userAcceleration
            if self.knock.process(x: a.x, y: a.y, z: a.z, t: m.timestamp) {
                DispatchQueue.main.async { self.onInput?(.knock) }
            }
        }
    }
}
