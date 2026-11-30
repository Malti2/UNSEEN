import Foundation

/// nachbearbeitung von routen: stummel raus, doppelt gelaufene strecke messen, abbiegungen finden.
/// alles in ENU, rein, testbar
enum RouteShaper {
    /// gleichmäßige punkte im abstand `spacing`
    static func resample(_ pts: [Vec3], spacing: Double) -> [Vec3] {
        let line = RouteLine(points: pts)
        guard line.length > spacing else { return line.points }
        var out: [Vec3] = []
        var s = 0.0
        while s < line.length {
            out.append(line.point(at: s))
            s += spacing
        }
        out.append(line.point(at: line.length))
        return out
    }

    /// schneidet hin-und-zurück-stummel raus (sackgassen, wende an einem wegpunkt).
    /// erkennt: route kommt an denselben punkt zurück und ist dazwischen den weg nur zurückgelaufen.
    /// echte schleifen (um einen block rum) bleiben drin.
    static func removeSpurs(_ input: [Vec3], tolerance: Double = 15, minReach: Double = 25,
                            maxSpurFraction: Double = 0.45) -> [Vec3] {
        var pts = resample(input, spacing: 5)
        guard pts.count > 8 else { return pts }
        let total = cumulative(pts).last ?? 0
        var changed = true
        var passes = 0
        while changed && passes < 25 {
            changed = false
            passes += 1
            let cum = cumulative(pts)
            let n = pts.count
            search: for i in 0..<n {
                var j = n - 1
                while j > i + 3 {
                    let len = cum[j] - cum[i]
                    if len >= 2 * minReach, len <= total * maxSpurFraction,
                       dist(pts[i], pts[j]) < tolerance,
                       reach(pts, i, j) >= minReach,
                       isRetrace(pts, i, j, tolerance) {
                        pts.removeSubrange((i + 1)..<j)
                        changed = true
                        break search
                    }
                    j -= 1
                }
            }
        }
        return pts
    }

    /// anteil der strecke, der woanders auf der route nochmal gelaufen wird (0...1).
    /// start-/zielbereich zählt nicht, raus und rein über dieselbe straße ist ok
    static func overlapFraction(_ pts: [Vec3], tolerance: Double = 12, minGap: Double = 60,
                                ignoreNearStart: Double = 60) -> Double {
        let p = resample(pts, spacing: 10)
        guard p.count > 4 else { return 1 }
        let cum = cumulative(p)
        let total = cum.last ?? 0
        var counted = 0
        var overlapped = 0
        for k in p.indices {
            if cum[k] < ignoreNearStart || total - cum[k] < ignoreNearStart { continue }
            counted += 1
            for m in p.indices where abs(cum[m] - cum[k]) > minGap && dist(p[k], p[m]) < tolerance {
                overlapped += 1
                break
            }
        }
        return counted > 0 ? Double(overlapped) / Double(counted) : 0
    }

    /// abbiegungen aus der geometrie. text ohne "gleich"/"in x metern", das baut der aufrufer
    static func turnCues(_ line: RouteLine, arm: Double = 15, threshold: Double = Geo.rad(45)) -> [RouteCue] {
        guard line.length > arm * 3 else { return [] }
        var raw: [(s: Double, delta: Double)] = []
        var s = arm
        while s < line.length - arm {
            let a = line.point(at: s - arm), b = line.point(at: s), c = line.point(at: s + arm)
            let d = Geo.wrap(Geo.bearing(from: b, to: c) - Geo.bearing(from: a, to: b))
            raw.append((s, d))
            s += 5
        }

        var cues: [RouteCue] = []
        var lastS = -100.0
        var i = 0
        while i < raw.count {
            guard abs(raw[i].delta) >= threshold else { i += 1; continue }
            // zusammenhängende kurve in dieselbe richtung -> stärkste stelle nehmen
            let right = raw[i].delta > 0
            var j = i
            var best = i
            while j < raw.count, abs(raw[j].delta) >= threshold * 0.6, (raw[j].delta > 0) == right {
                if abs(raw[j].delta) > abs(raw[best].delta) { best = j }
                j += 1
            }
            if raw[best].s - lastS > 20 {
                cues.append(RouteCue(s: raw[best].s, text: turnText(raw[best].delta), delta: raw[best].delta))
                lastS = raw[best].s
            }
            i = max(j, i + 1)
        }
        return cues
    }

    static func turnText(_ d: Double) -> String {
        let side = d > 0 ? "rechts" : "links"
        switch abs(Geo.deg(d)) {
        case ..<70: return "halb \(side)"
        case ..<140: return "\(side) abbiegen"
        default: return "scharf \(side)"
        }
    }

    // MARK: helfer

    static func cumulative(_ p: [Vec3]) -> [Double] {
        var c: [Double] = [0]
        if p.count > 1 {
            for i in 1..<p.count { c.append(c[i - 1] + dist(p[i], p[i - 1])) }
        }
        return c
    }

    private static func dist(_ a: Vec3, _ b: Vec3) -> Double {
        Vec3(x: a.x - b.x, y: a.y - b.y, z: 0).horizontalLength
    }

    /// wie weit der abschnitt maximal vom einstiegspunkt weggeht. ecken gehen kaum weg, stummel schon
    private static func reach(_ p: [Vec3], _ i: Int, _ j: Int) -> Double {
        var m = 0.0
        for k in i...j { m = max(m, dist(p[i], p[k])) }
        return m
    }

    /// erste hälfte des abschnitts liegt fast komplett auf der zweiten = zurückgelaufen
    private static func isRetrace(_ p: [Vec3], _ i: Int, _ j: Int, _ tol: Double) -> Bool {
        let mid = (i + j) / 2
        guard mid > i, j > mid else { return false }
        var hits = 0
        var count = 0
        for k in (i + 1)...mid {
            count += 1
            for m in mid...j where dist(p[k], p[m]) < tol {
                hits += 1
                break
            }
        }
        return count > 0 && Double(hits) / Double(count) >= 0.7
    }
}
