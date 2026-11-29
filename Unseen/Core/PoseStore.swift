import Foundation

struct ListenerPose {
    var bearing: Double     // rad, cw
    var pitch: Double       // rad
    var position: Vec3      // ENU m
    var headFresh: Bool     // kommen gerade airpods-daten?
}

/// thread-sicherer zwischenspeicher für kopf + position.
/// motion-queue schreibt rein, game-loop (main) liest.
final class PoseStore {
    private let lock = NSLock()
    private var fusion = HeadingFusion()
    private var yaw = 0.0
    private var pitch = 0.0
    private var lastHead: TimeInterval = -100
    private var position = Vec3.zero
    private var fallbackBearing = 0.0

    /// direkt verdrahtet damit orientierung ohne umweg über main ins audio geht (latenz)
    weak var audio: SpatialAudioEngine?

    static let staleAfter: TimeInterval = 0.6

    func ingestHead(yaw: Double, pitch: Double, time: TimeInterval) {
        lock.lock()
        self.yaw = yaw
        self.pitch = pitch
        lastHead = time
        let b = fusion.bearing(yaw: yaw)
        lock.unlock()
        audio?.setListenerOrientation(bearing: b, pitch: pitch)
    }

    func snapshot() -> ListenerPose {
        lock.lock(); defer { lock.unlock() }
        let fresh = ProcessInfo.processInfo.systemUptime - lastHead < Self.staleAfter
        return ListenerPose(
            bearing: fresh ? fusion.bearing(yaw: yaw) : fallbackBearing,
            pitch: fresh ? pitch : 0,
            position: position,
            headFresh: fresh
        )
    }

    /// aktueller blick wird zu `bearing`
    func recenter(to bearing: Double = 0) {
        lock.lock()
        fusion.recenter(yaw: yaw, to: bearing)
        fallbackBearing = bearing
        lock.unlock()
    }

    func nudge(toward course: Double, gain: Double) {
        lock.lock()
        fusion.nudge(yaw: yaw, toward: course, gain: gain)
        lock.unlock()
    }

    func setYawInverted(_ inverted: Bool) {
        lock.lock()
        fusion.setInverted(inverted, currentYaw: yaw)
        lock.unlock()
    }

    func setPosition(_ p: Vec3) {
        lock.lock(); position = p; lock.unlock()
    }

    /// ohne headtracking: gps-kurs als blickrichtung nehmen
    func setFallbackBearing(_ b: Double) {
        lock.lock(); fallbackBearing = b; lock.unlock()
    }
}
