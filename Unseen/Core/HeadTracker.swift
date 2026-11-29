import Foundation
import CoreMotion
import Combine

/// AirPods-kopfbewegung via CMHeadphoneMotionManager.
/// liefert nur orientierung, KEINE absolute kompassrichtung - die kommt aus kalibrierung / gps-kurs.
final class HeadTracker: NSObject, ObservableObject, CMHeadphoneMotionManagerDelegate {
    @Published private(set) var isAvailable = false
    @Published private(set) var isConnected = false
    @Published private(set) var authorization: CMAuthorizationStatus = CMHeadphoneMotionManager.authorizationStatus()

    private let manager = CMHeadphoneMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "unseen.headmotion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()
    private let pose: PoseStore

    // nur auf `queue` anfassen
    private var smoothedYaw: Double?
    private var smoothedPitch = 0.0
    private var lastTimestamp: TimeInterval = 0
    private var lastStatusPush: TimeInterval = 0

    init(pose: PoseStore) {
        self.pose = pose
        super.init()
        manager.delegate = self
        isAvailable = manager.isDeviceMotionAvailable
    }

    func start() {
        isAvailable = manager.isDeviceMotionAvailable
        guard isAvailable, !manager.isDeviceMotionActive else { return }
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
            guard let self else { return }
            if let motion {
                self.handle(motion)
            } else if error != nil {
                self.pushStatus(force: true)
            }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    private func handle(_ m: CMDeviceMotion) {
        // kaputte / alte samples raus
        guard m.timestamp > lastTimestamp else { return }
        let gap = m.timestamp - lastTimestamp
        lastTimestamp = m.timestamp

        let yaw = m.attitude.yaw
        let pitch = m.attitude.pitch
        guard yaw.isFinite, pitch.isFinite else { return }

        // leichtes glätten, aber kein spürbarer lag. nach lücke / großem sprung direkt übernehmen
        if let s = smoothedYaw, gap < 0.3 {
            let d = Geo.wrap(yaw - s)
            smoothedYaw = abs(d) > 1.0 ? yaw : Geo.wrap(s + d * 0.65)
            smoothedPitch += (pitch - smoothedPitch) * 0.5
        } else {
            smoothedYaw = yaw
            smoothedPitch = pitch
        }
        pose.ingestHead(yaw: smoothedYaw ?? yaw, pitch: smoothedPitch, time: m.timestamp)
        pushStatus(force: false)
    }

    private func pushStatus(force: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastStatusPush > 1 else { return }
        lastStatusPush = now
        let auth = CMHeadphoneMotionManager.authorizationStatus()
        DispatchQueue.main.async {
            if self.authorization != auth { self.authorization = auth }
            if !self.isConnected { self.isConnected = true }
        }
    }

    // MARK: delegate

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { self.isConnected = true }
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        queue.addOperation { self.smoothedYaw = nil }
        DispatchQueue.main.async { self.isConnected = false }
    }
}
