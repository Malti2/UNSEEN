import Foundation

/// doppelt aufs iphone in der hosentasche klopfen.
/// arbeitet auf userAcceleration (g) bei ~100hz und guckt auf den ruck zwischen zwei samples,
/// klopfen ist viel kantiger als schritte.
struct KnockDetector {
    var threshold: Double = 1.2      // ruck in g zwischen 2 samples
    var minGap: Double = 0.10        // zweites klopfen frühestens nach ...
    var maxGap: Double = 0.55        // ... und spätestens nach
    var refractory: Double = 0.8     // danach erstmal ruhe
    var ringTime: Double = 0.06      // nachschwingen eines klopfers zusammenfassen

    private var prev: Vec3?
    private var lastSpike: Double = -10
    private var pendingFirst: Double?
    private var lastFire: Double = -10

    init() {}

    /// true = doppelklopfen erkannt
    mutating func process(x: Double, y: Double, z: Double, t: Double) -> Bool {
        let a = Vec3(x: x, y: y, z: z)
        defer { prev = a }
        guard let p = prev else { return false }
        let jerk = (a - p).length
        guard jerk > threshold else { return false }

        // gehört noch zum selben klopfer
        if t - lastSpike < ringTime {
            lastSpike = t
            return false
        }
        lastSpike = t
        guard t - lastFire > refractory else { return false }

        if let first = pendingFirst, t - first >= minGap, t - first <= maxGap {
            pendingFirst = nil
            lastFire = t
            return true
        }
        pendingFirst = t
        return false
    }
}
