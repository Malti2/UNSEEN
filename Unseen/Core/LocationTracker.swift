import Foundation
import CoreLocation
import Combine

struct LocationFix {
    var position: Vec3          // ENU relativ zum ersten guten fix
    var accuracy: Double        // m
    var course: Double?         // rad cw ab nord, nur wenn gültig
    var courseAccuracy: Double? // rad
    var speed: Double           // m/s
    var timestamp: Date
}

final class LocationTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined
    @Published private(set) var lastAccuracy: Double?
    @Published private(set) var phoneHeading: Double?   // rad, oberkante iphone
    @Published private(set) var isRunning = false
    @Published private(set) var currentCoordinate: CLLocationCoordinate2D?

    var onFix: ((LocationFix) -> Void)?

    private let manager = CLLocationManager()
    private var origin: CLLocationCoordinate2D?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .fitness
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.headingFilter = 1
        authorization = manager.authorizationStatus
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        // braucht UIBackgroundModes=location in der Info.plist, sonst crash
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        isRunning = true
    }

    /// stoppt sofort alles (spec: session-ende = ortung aus)
    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        manager.allowsBackgroundLocationUpdates = false
        origin = nil
        onFix = nil
        isRunning = false
    }

    func resetOrigin() { origin = nil }

    /// ENU-nullpunkt fest vorgeben (z.b. startpunkt einer geplanten route)
    func setOrigin(_ c: CLLocationCoordinate2D) { origin = c }

    // MARK: delegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for loc in locations {
            guard loc.horizontalAccuracy >= 0, abs(loc.timestamp.timeIntervalSinceNow) < 10 else { continue }
            lastAccuracy = loc.horizontalAccuracy
            if loc.horizontalAccuracy <= 100 { currentCoordinate = loc.coordinate }

            if origin == nil {
                guard loc.horizontalAccuracy <= 30 else { continue }
                origin = loc.coordinate
            }
            guard let o = origin else { continue }

            let p = Geo.enu(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                            originLat: o.latitude, originLon: o.longitude)
            let course: Double? = loc.course >= 0 ? Geo.rad(loc.course) : nil
            let courseAcc: Double? = loc.courseAccuracy >= 0 ? Geo.rad(loc.courseAccuracy) : nil
            onFix?(LocationFix(position: p, accuracy: loc.horizontalAccuracy, course: course,
                               courseAccuracy: courseAcc, speed: max(0, loc.speed), timestamp: loc.timestamp))
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let deg = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        phoneHeading = Geo.rad(deg)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // kommt z.b. kurz nach start, egal. echte probleme sieht man an der genauigkeit
    }
}
