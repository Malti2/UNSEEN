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
        case .voice: return "Eine Navigationsstimme sagt Abzweigungen an und meldet sich, wenn du falsch bist."
        case .sounds: return "Ein weicher Klang kommt immer aus der Richtung, in die es weitergeht. Bist du falsch, gibt's einen sanften Fehlerton."
        case .both: return "Leit-Klang aus der richtigen Richtung, dazu Ansagen bei Abzweigungen und Fehlern."
        }
    }

    var usesVoice: Bool { self != .sounds }
    var usesSounds: Bool { self != .voice }
}

struct WalkRoute {
    struct Cue {
        var coordinate: CLLocationCoordinate2D
        var approxDistance: Double
        var text: String
    }

    var start: CLLocationCoordinate2D
    var coordinates: [CLLocationCoordinate2D]
    var cues: [Cue]
    var distance: Double

    var minutes: Double { distance / WalkPlanner.speed / 60 }
}

struct WalkConfig {
    var route: WalkRoute
    var guidance: WalkGuidance
    var simulate: Bool
}

enum WalkPlannerError: LocalizedError {
    case noRoute
    var errorDescription: String? {
        "Keine passende Fußweg-Runde gefunden. Nochmal versuchen oder ein Stück weitergehen."
    }
}

/// baut einen rundweg ab startpunkt mit MapKit-fußgängerrouting.
/// idee: kreis durch den startpunkt, 3 wegpunkte drauf, 4 teilstrecken routen lassen.
/// passt die länge nicht, wird der radius skaliert und neu gerechnet.
@MainActor
enum WalkPlanner {
    nonisolated static let speed = 1.25     // m/s, gemütlich spazieren (~4,5 km/h)
    nonisolated static let detour = 1.3     // echte wege sind länger als luftlinie

    static func plan(from start: CLLocationCoordinate2D, minutes: Double) async throws -> WalkRoute {
        let target = minutes * 60 * speed
        // umfang eines eingeschriebenen quadrats = 4·√2·r
        var radius = target / (detour * 4 * 2.0.squareRoot())
        var direction = Double.random(in: 0..<(2 * .pi))
        let clockwise = Bool.random()
        var best: WalkRoute?

        for _ in 0..<4 {
            do {
                let r = try await loop(from: start, radius: radius, direction: direction, clockwise: clockwise)
                if let b = best {
                    if abs(r.distance - target) < abs(b.distance - target) { best = r }
                } else {
                    best = r
                }
                let ratio = r.distance / max(1, target)
                if abs(ratio - 1) < 0.12 { break }
                radius *= Geo.clamp(1 / ratio, 0.5, 2)
            } catch {
                // wegpunkt im see o.ä. -> andere richtung probieren
                direction += Geo.rad(70)
            }
        }
        guard let best else { throw WalkPlannerError.noRoute }
        return best
    }

    private static func loop(from start: CLLocationCoordinate2D, radius: Double,
                             direction: Double, clockwise: Bool) async throws -> WalkRoute {
        let center = Geo.direction(bearing: direction) * radius
        let back = direction + .pi
        let sign: Double = clockwise ? 1 : -1
        var waypoints = [start]
        for k in 1...3 {
            let p = center + Geo.direction(bearing: back + sign * Double(k) * .pi / 2) * radius
            waypoints.append(offset(start, by: p))
        }
        waypoints.append(start)

        var coords: [CLLocationCoordinate2D] = []
        var cues: [WalkRoute.Cue] = []
        var total = 0.0

        for i in 0..<(waypoints.count - 1) {
            let route = try await leg(from: waypoints[i], to: waypoints[i + 1])
            let pts = route.polyline.allCoordinates
            coords.append(contentsOf: coords.isEmpty ? pts : Array(pts.dropFirst()))

            var stepOffset = total
            let steps = route.steps
            for (j, step) in steps.enumerated() {
                defer { stepOffset += step.distance }
                let text = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                // letzter step jeder teilstrecke ist "ziel erreicht" am wegpunkt -> weg damit
                guard !text.isEmpty, j < steps.count - 1 else { continue }
                guard let first = step.polyline.allCoordinates.first else { continue }
                cues.append(WalkRoute.Cue(coordinate: first, approxDistance: stepOffset, text: text))
            }
            total += route.distance
        }
        return WalkRoute(start: start, coordinates: coords, cues: cues, distance: total)
    }

    private static func leg(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) async throws -> MKRoute {
        let req = MKDirections.Request()
        req.source = MKMapItem(location: CLLocation(latitude: a.latitude, longitude: a.longitude), address: nil)
        req.destination = MKMapItem(location: CLLocation(latitude: b.latitude, longitude: b.longitude), address: nil)
        req.transportType = .walking
        let resp = try await MKDirections(request: req).calculate()
        guard let r = resp.routes.first else { throw WalkPlannerError.noRoute }
        return r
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
