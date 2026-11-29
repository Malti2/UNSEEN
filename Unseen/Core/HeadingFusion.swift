import Foundation

/// AirPods-yaw hat nen beliebigen nullpunkt und ist ccw-positiv (links drehen = yaw steigt).
/// wir rechnen in "bearing": cw ab nord bzw. ab startblick.
///   bearing = offset - sign * yaw
/// offset wird per recenter / kompass / gps-kurs gesetzt.
struct HeadingFusion {
    var offset: Double = 0
    var yawSign: Double = 1

    func bearing(yaw: Double) -> Double { Geo.wrap(offset - yawSign * yaw) }

    mutating func recenter(yaw: Double, to bearing: Double) {
        offset = Geo.wrap(bearing + yawSign * yaw)
    }

    /// langsam richtung gps-kurs ziehen (gain 0..1 pro aufruf).
    /// annahme: beim gehen guckt man im schnitt nach vorn
    mutating func nudge(yaw: Double, toward course: Double, gain: Double) {
        let err = Geo.wrap(course - bearing(yaw: yaw))
        offset = Geo.wrap(offset + err * gain)
    }

    /// vorzeichen tauschen ohne dass die aktuelle richtung springt
    mutating func setInverted(_ inverted: Bool, currentYaw yaw: Double) {
        let b = bearing(yaw: yaw)
        yawSign = inverted ? -1 : 1
        recenter(yaw: yaw, to: b)
    }
}

/// sammelt gps-kurse beim gehen und liefert ne richtung sobald die paar letzten
/// samples halbwegs übereinstimmen (= man läuft geradeaus)
struct CourseAligner {
    private(set) var samples: [Double] = []
    var needed = 4
    var maxSpread = Geo.rad(20)

    mutating func reset() { samples.removeAll() }

    mutating func add(course: Double) -> Double? {
        samples.append(course)
        if samples.count > needed { samples.removeFirst(samples.count - needed) }
        guard samples.count == needed else { return nil }
        let s = samples.reduce(0) { $0 + sin($1) }
        let c = samples.reduce(0) { $0 + cos($1) }
        let mean = atan2(s, c)
        let spread = samples.map { abs(Geo.wrap($0 - mean)) }.max() ?? .pi
        return spread <= maxSpread ? mean : nil
    }
}
