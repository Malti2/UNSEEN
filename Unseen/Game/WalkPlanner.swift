import Foundation
import MapKit

enum WalkGuidance: String, CaseIterable, Identifiable {
    case voice, sounds, both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .voice: return "Stimme"
        case .sounds: return "Klänge"
        case .both: return "Beides"
        }
    }

    var explanation: String {
        switch self {
        case .voice: return "Eine kurze Stimme sagt Abzweigungen an und meldet sich, wenn du falsch bist. Sonst ist Ruhe."
        case .sounds: return "Eine leise Melodie kommt aus der Richtung, in die es weitergeht. Abzweigungen klingen kurz aus der Ecke. Falsch gelaufen: ein dumpfer Ton von dort, wo der Weg ist."
        case .both: return "Leit-Melodie aus der richtigen Richtung, dazu kurze Ansagen bei Abzweigungen und Fehlern."
        }
    }

    var usesVoice: Bool { self != .sounds }
    var usesSounds: Bool { self != .voice }
}

struct WalkRoute {
    var start: CLLocationCoordinate2D
    var coordinates: [CLLocationCoordinate2D]
    var distance: Double
    var overlap: Double      // anteil doppelt gelaufener strecke
    var turnCount: Int

    var minutes: Double { distance / WalkPlanner.speed / 60 }
}

struct WalkConfig {
    var route: WalkRoute
    var guidance: WalkGuidance
    var simulate: Bool
    var music: Bool = false     // eigene musik läuft mit, wir mischen uns drüber
}

enum WalkPlannerError: LocalizedError {
    case noRoute
    var errorDescription: String? {
        "Keine passende Fußweg-Runde gefunden. Nochmal versuchen oder ein Stück weitergehen."
    }
}

/// baut einen rundweg ab startpunkt mit MapKit-fußgängerrouting.
/// - kreis durch den startpunkt, 3 wegpunkte drauf, 4 teilstrecken (parallel) routen
/// - sackgassen-stummel rausschneiden (hin, wenden, zurück)
/// - bis zu 3 richtungen probieren, bewertet nach längenfehler + doppelt gelaufener strecke
@MainActor
enum WalkPlanner {
    nonisolated static let speed = 1.25     // m/s, gemütlich spazieren (~4,5 km/h)
    nonisolated static let detour = 1.3     // echte wege sind länger als luftlinie

    static func plan(from start: CLLocationCoordinate2D, minutes: Double) async throws -> WalkRoute {
        let target = minutes * 60 * speed
        let baseDir = Double.random(in: 0..<(2 * .pi))
        let clockwise = Bool.random()
        var best: (route: WalkRoute, score: Double)?

        directions: for attempt in 0..<3 {
            let dir = baseDir + Double(attempt) * 2 * .pi / 3
            // umfang eines eingeschriebenen quadrats = 4·√2·r
            var radius = target / (detour * 4 * 2.0.squareRoot())
            for _ in 0..<2 {
                guard let r = try? await loop(from: start, radius: radius, direction: dir, clockwise: clockwise) else { break }
                let lenErr = abs(r.distance / target - 1)
                let score = lenErr + 1.5 * r.overlap
                if best == nil || score < best!.score { best = (r, score) }
                if lenErr < 0.15 && r.overlap < 0.12 { break directions }   // gut genug
                if lenErr < 0.15 { break }                                  // länge passt, aber zu viel doppelt -> andere richtung
                radius *= Geo.clamp(target / max(1, r.distance), 0.5, 2)
            }
        }
        guard let best else { throw WalkPlannerError.noRoute }
        return best.route
    }

    private static func loop(from start: CLLocationCoordinate2D, radius: Double,
                             direction: Double, clockwise: Bool) async throws -> WalkRoute {
        let center = Geo.direction(bearing: direction) * radius
        let back = direction + .pi
        let sign: Double = clockwise ? 1 : -1
        var w = [start]
        for k in 1...3 {
            let p = center + Geo.direction(bearing: back + sign * Double(k) * .pi / 2) * radius
            w.append(offset(start, by: p))
        }
        w.append(start)
        let wp = w

        async let l0 = legCoordinates(wp[0], wp[1])
        async let l1 = legCoordinates(wp[1], wp[2])
        async let l2 = legCoordinates(wp[2], wp[3])
        async let l3 = legCoordinates(wp[3], wp[4])
        let legs = try await [l0, l1, l2, l3]

        var coords: [CLLocationCoordinate2D] = []
        for l in legs { coords.append(contentsOf: coords.isEmpty ? l : Array(l.dropFirst())) }

        let enu = coords.map {
            Geo.enu(lat: $0.latitude, lon: $0.longitude, originLat: start.latitude, originLon: start.longitude)
        }
        let line = RouteLine(points: RouteShaper.removeSpurs(enu))
        return WalkRoute(
            start: start,
            coordinates: line.points.map { offset(start, by: $0) },
            distance: line.length,
            overlap: RouteShaper.overlapFraction(line.points),
            turnCount: RouteShaper.turnCues(line).count
        )
    }

    private static func legCoordinates(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) async throws -> [CLLocationCoordinate2D] {
        let req = MKDirections.Request()
        req.source = MKMapItem(location: CLLocation(latitude: a.latitude, longitude: a.longitude), address: nil)
        req.destination = MKMapItem(location: CLLocation(latitude: b.latitude, longitude: b.longitude), address: nil)
        req.transportType = .walking
        let resp = try await MKDirections(request: req).calculate()
        guard let r = resp.routes.first else { throw WalkPlannerError.noRoute }
        return r.polyline.allCoordinates
    }

    static func offset(_ o: CLLocationCoordinate2D, by v: Vec3) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: o.latitude + Geo.deg(v.y / Geo.earthRadius),
            longitude: o.longitude + Geo.deg(v.x / (Geo.earthRadius * cos(Geo.rad(o.latitude))))
        )
    }
}

extension MKMultiPoint {
    var allCoordinates: [CLLocationCoordinate2D] {
        var c = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&c, range: NSRange(location: 0, length: pointCount))
        return c
    }
}
