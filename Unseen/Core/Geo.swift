import Foundation

/// ENU-koordinaten in metern: x = ost, y = nord, z = oben
struct Vec3: Equatable {
    var x: Double
    var y: Double
    var z: Double

    static let zero = Vec3(x: 0, y: 0, z: 0)

    static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: Vec3, s: Double) -> Vec3 { Vec3(x: a.x * s, y: a.y * s, z: a.z * s) }

    var length: Double { (x * x + y * y + z * z).squareRoot() }
    var horizontalLength: Double { (x * x + y * y).squareRoot() }

    func lerp(to b: Vec3, _ t: Double) -> Vec3 { self + (b - self) * t }
}

enum Geo {
    static let earthRadius = 6_378_137.0

    static func rad(_ d: Double) -> Double { d * .pi / 180 }
    static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// winkel nach (-pi, pi]
    static func wrap(_ a: Double) -> Double {
        var r = a.truncatingRemainder(dividingBy: 2 * .pi)
        if r <= -.pi { r += 2 * .pi }
        if r > .pi { r -= 2 * .pi }
        return r
    }

    /// lokale tangentialebene um origin. für ein paar km völlig ok, kein cm-anspruch
    static func enu(lat: Double, lon: Double, originLat: Double, originLon: Double) -> Vec3 {
        let n = rad(lat - originLat) * earthRadius
        let e = rad(lon - originLon) * earthRadius * cos(rad(originLat))
        return Vec3(x: e, y: n, z: 0)
    }

    /// peilung a -> b, im uhrzeigersinn ab nord (bzw. ab "startblick"), rad
    static func bearing(from a: Vec3, to b: Vec3) -> Double {
        atan2(b.x - a.x, b.y - a.y)
    }

    /// einheitsvektor für peilung + elevation
    static func direction(bearing: Double, elevation: Double = 0) -> Vec3 {
        Vec3(x: sin(bearing) * cos(elevation), y: cos(bearing) * cos(elevation), z: sin(elevation))
    }

    /// relativer winkel (positiv = rechts) -> gesprochene richtung
    static func describe(relative a: Double) -> String {
        let w = wrap(a)
        let d = abs(deg(w))
        let side = w >= 0 ? "rechts" : "links"
        switch d {
        case ..<25: return "vor dir"
        case ..<65: return "\(side) vorne"
        case ..<115: return "\(side) von dir"
        case ..<155: return "\(side) hinten"
        default: return "hinter dir"
        }
    }

    static func spokenDistance(_ m: Double) -> String {
        if m < 12 { return "ganz nah" }
        let r = m < 100 ? (m / 5).rounded() * 5 : (m / 10).rounded() * 10
        return "\(Int(r)) Meter"
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }
}
