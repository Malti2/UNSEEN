import Foundation

/// polylinie in ENU mit kumulierter länge. alles horizontal, z wird ignoriert
struct RouteLine {
    struct Projection {
        var s: Double        // position entlang der route (m)
        var distance: Double // seitlicher abstand (m)
        var point: Vec3      // nächster punkt auf der route
    }

    let points: [Vec3]
    let cumulative: [Double]

    init(points raw: [Vec3]) {
        var pts: [Vec3] = []
        for p in raw {
            let flat = Vec3(x: p.x, y: p.y, z: 0)
            if let l = pts.last, (flat - l).horizontalLength < 0.5 { continue }
            pts.append(flat)
        }
        points = pts
        var c: [Double] = [0]
        if pts.count > 1 {
            for i in 1..<pts.count { c.append(c[i - 1] + (pts[i] - pts[i - 1]).horizontalLength) }
        }
        cumulative = c
    }

    var length: Double { cumulative.last ?? 0 }

    func point(at s: Double) -> Vec3 {
        guard points.count > 1 else { return points.first ?? .zero }
        let s = Geo.clamp(s, 0, length)
        let i = segmentIndex(s)
        let segLen = cumulative[i + 1] - cumulative[i]
        let t = segLen > 0 ? (s - cumulative[i]) / segLen : 0
        return points[i].lerp(to: points[i + 1], t)
    }

    /// laufrichtung an stelle s
    func bearing(at s: Double) -> Double {
        guard points.count > 1 else { return 0 }
        let i = segmentIndex(Geo.clamp(s, 0, length))
        return Geo.bearing(from: points[i], to: points[i + 1])
    }

    /// nächster punkt auf der route, nur im abschnitt [s0, s1] gesucht.
    /// das fenster ist wichtig: bei rundwegen liegen hin- und rückweg oft nebeneinander
    func project(_ p: Vec3, from s0: Double = 0, to s1: Double = .greatestFiniteMagnitude) -> Projection {
        guard points.count > 1 else {
            let q = points.first ?? .zero
            return Projection(s: 0, distance: (p - q).horizontalLength, point: q)
        }
        let a = Geo.clamp(s0, 0, length)
        let b = Geo.clamp(s1, 0, length)
        let start = point(at: a)
        var best = Projection(s: a, distance: Vec3(x: p.x - start.x, y: p.y - start.y, z: 0).horizontalLength, point: start)
        guard b > a else { return best }

        for i in segmentIndex(a)...segmentIndex(b) {
            let p0 = points[i], p1 = points[i + 1]
            let segLen = cumulative[i + 1] - cumulative[i]
            guard segLen > 0 else { continue }
            let dx = p1.x - p0.x, dy = p1.y - p0.y
            var t = ((p.x - p0.x) * dx + (p.y - p0.y) * dy) / (dx * dx + dy * dy)
            let tMin = max(0, (a - cumulative[i]) / segLen)
            let tMax = min(1, (b - cumulative[i]) / segLen)
            t = Geo.clamp(t, tMin, tMax)
            let q = Vec3(x: p0.x + dx * t, y: p0.y + dy * t, z: 0)
            let d = Vec3(x: p.x - q.x, y: p.y - q.y, z: 0).horizontalLength
            if d < best.distance {
                best = Projection(s: cumulative[i] + t * segLen, distance: d, point: q)
            }
        }
        return best
    }

    private func segmentIndex(_ s: Double) -> Int {
        var lo = 0, hi = cumulative.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if cumulative[mid] <= s { lo = mid } else { hi = mid - 1 }
        }
        return min(lo, points.count - 2)
    }
}

struct RouteCue {
    var s: Double
    var text: String
    var delta: Double = 0   // abbiegewinkel rad, + = rechts
}

/// verfolgt den fortschritt auf der route und meldet ereignisse.
/// rein, ohne audio/ui -> testbar
struct WalkTracker {
    enum Event: Equatable {
        case cue(String)
        case offRoute
        case backOnRoute
        case wrongDirection
        case halfway
        case almostDone
        case finished
    }

    let line: RouteLine
    let cues: [RouteCue]
    var cueLead = 35.0              // so viele meter vorher ansagen
    var almostDoneDistance: Double  // "noch 5 minuten"

    private(set) var progress = 0.0
    private(set) var maxProgress = 0.0
    private(set) var offRoute = false
    private(set) var wrongWay = false
    private(set) var finished = false
    private(set) var lastDistance = 0.0
    private(set) var nextCueIndex = 0

    private var offCount = 0
    private var onCount = 0
    private var saidHalf = false
    private var saidAlmost = false

    init(line: RouteLine, cues: [RouteCue], almostDoneDistance: Double = 375) {
        self.line = line
        self.cues = cues.sorted { $0.s < $1.s }
        self.almostDoneDistance = almostDoneDistance
    }

    var remaining: Double { max(0, line.length - maxProgress) }

    var upcoming: RouteCue? { nextCueIndex < cues.count ? cues[nextCueIndex] : nil }

    var nextCue: (text: String, distance: Double)? {
        guard nextCueIndex < cues.count else { return nil }
        return (cues[nextCueIndex].text, max(0, cues[nextCueIndex].s - progress))
    }

    /// punkt ein stück voraus auf der route (für den leit-klang)
    func carrot(ahead: Double) -> Vec3 { line.point(at: min(line.length, progress + ahead)) }

    /// wo man wieder auf die route kommt, wenn man daneben ist
    func rejoinPoint(for p: Vec3) -> Vec3 {
        line.project(p, from: progress - 20, to: progress + 250).point
    }

    mutating func update(position p: Vec3, accuracy: Double) -> [Event] {
        guard !finished, line.length > 0 else { return [] }
        var ev: [Event] = []

        // toleranz wächst mit gps-ungenauigkeit, aber gedeckelt
        let tol = max(20, min(accuracy, 35) + 12)

        var proj = line.project(p, from: progress - 40, to: progress + 120)
        if proj.distance > tol {
            // abkürzung genommen? weiter vorne suchen (aber nicht bis zum ende, das liegt beim rundweg am start)
            let ahead = line.project(p, from: progress, to: progress + 400)
            if ahead.distance <= tol { proj = ahead }
        }
        lastDistance = proj.distance

        if proj.distance <= tol {
            onCount += 1
            offCount = 0
            if offRoute, onCount >= 2 {
                offRoute = false
                ev.append(.backOnRoute)
            }
            if !offRoute {
                progress = proj.s
                if progress < maxProgress - 30 {
                    if !wrongWay {
                        wrongWay = true
                        ev.append(.wrongDirection)
                    }
                } else if progress >= maxProgress - 10 {
                    wrongWay = false
                }
                maxProgress = max(maxProgress, progress)
            }
        } else {
            offCount += 1
            onCount = 0
            // 2 fixes in folge, sonst nervt jeder gps-ausreißer
            if !offRoute, offCount >= 2 {
                offRoute = true
                ev.append(.offRoute)
            }
        }

        guard !offRoute else { return ev }

        while nextCueIndex < cues.count, cues[nextCueIndex].s < progress - 15 { nextCueIndex += 1 }
        if !wrongWay, nextCueIndex < cues.count, cues[nextCueIndex].s - progress <= cueLead {
            ev.append(.cue(cues[nextCueIndex].text))
            nextCueIndex += 1
        }

        if !saidHalf, maxProgress >= line.length / 2 {
            saidHalf = true
            ev.append(.halfway)
        }
        if !saidAlmost, line.length > almostDoneDistance * 2, line.length - maxProgress <= almostDoneDistance {
            saidAlmost = true
            ev.append(.almostDone)
        }
        if maxProgress >= line.length - 20 {
            finished = true
            ev.append(.finished)
        }
        return ev
    }
}
