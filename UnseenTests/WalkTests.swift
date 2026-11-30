import XCTest
@testable import Unseen

/// quadrat 100 x 100 m, start unten links, gegen den uhrzeigersinn nicht nötig - einfach rundherum
private func square() -> RouteLine {
    RouteLine(points: [
        Vec3(x: 0, y: 0, z: 0), Vec3(x: 0, y: 100, z: 0), Vec3(x: 100, y: 100, z: 0),
        Vec3(x: 100, y: 0, z: 0), Vec3(x: 0, y: 0, z: 0),
    ])
}

final class RouteLineTests: XCTestCase {
    func testLengthAndPoint() {
        let l = square()
        XCTAssertEqual(l.length, 400, accuracy: 1e-9)
        let p = l.point(at: 150)
        XCTAssertEqual(p.x, 50, accuracy: 1e-9)
        XCTAssertEqual(p.y, 100, accuracy: 1e-9)
        XCTAssertEqual(l.bearing(at: 150), .pi / 2, accuracy: 1e-9)
    }

    func testProjection() {
        let l = square()
        let pr = l.project(Vec3(x: 10, y: 40, z: 0))
        XCTAssertEqual(pr.s, 40, accuracy: 1e-9)
        XCTAssertEqual(pr.distance, 10, accuracy: 1e-9)
    }

    func testWindowAvoidsReturnLeg() {
        // nahe am start: ohne fenster wär s=400 (ende) genauso nah
        let l = square()
        let pr = l.project(Vec3(x: 1, y: 1, z: 0), from: 0, to: 120)
        XCTAssertLessThan(pr.s, 5)
    }

    func testDropsDuplicates() {
        let l = RouteLine(points: [.zero, .zero, Vec3(x: 0, y: 10, z: 0)])
        XCTAssertEqual(l.points.count, 2)
    }
}

final class WalkTrackerTests: XCTestCase {
    private func walk(_ t: inout WalkTracker, along l: RouteLine, from a: Double, to b: Double, step: Double = 5,
                      offset: Double = 0) -> [WalkTracker.Event] {
        var ev: [WalkTracker.Event] = []
        var s = a
        let dir: Double = b >= a ? 1 : -1
        while dir > 0 ? s <= b : s >= b {
            let p = l.point(at: s) + Geo.direction(bearing: l.bearing(at: s) + .pi / 2) * offset
            ev += t.update(position: p, accuracy: 5)
            s += step * dir
        }
        return ev
    }

    func testFullLoopFiresCuesHalfwayFinished() {
        let l = square()
        var t = WalkTracker(line: l, cues: [RouteCue(s: 100, text: "rechts"), RouteCue(s: 200, text: "rechts")],
                            almostDoneDistance: 50)
        let ev = walk(&t, along: l, from: 0, to: 400)
        XCTAssertEqual(ev.filter { $0 == .cue("rechts") }.count, 2)
        XCTAssertTrue(ev.contains(.halfway))
        XCTAssertTrue(ev.contains(.almostDone))
        XCTAssertEqual(ev.last, .finished)
        XCTAssertFalse(ev.contains(.offRoute))
        XCTAssertFalse(ev.contains(.wrongDirection))
    }

    func testOffRouteAndBack() {
        let l = square()
        var t = WalkTracker(line: l, cues: [])
        _ = walk(&t, along: l, from: 0, to: 50)
        var ev: [WalkTracker.Event] = []
        ev += t.update(position: Vec3(x: -60, y: 50, z: 0), accuracy: 5)
        XCTAssertFalse(ev.contains(.offRoute), "ein ausreißer reicht nicht")
        ev += t.update(position: Vec3(x: -60, y: 52, z: 0), accuracy: 5)
        XCTAssertTrue(ev.contains(.offRoute))
        XCTAssertTrue(t.offRoute)
        // wiedereinstieg zeigt auf den weg
        let r = t.rejoinPoint(for: Vec3(x: -60, y: 52, z: 0))
        XCTAssertEqual(r.x, 0, accuracy: 1)
        ev = t.update(position: Vec3(x: 1, y: 55, z: 0), accuracy: 5)
        ev += t.update(position: Vec3(x: 1, y: 58, z: 0), accuracy: 5)
        XCTAssertTrue(ev.contains(.backOnRoute))
        XCTAssertFalse(t.offRoute)
    }

    func testWrongDirection() {
        let l = square()
        var t = WalkTracker(line: l, cues: [])
        _ = walk(&t, along: l, from: 0, to: 150)
        let ev = walk(&t, along: l, from: 150, to: 100)
        XCTAssertTrue(ev.contains(.wrongDirection))
        XCTAssertTrue(t.wrongWay)
        // carrot liegt dann hinter einem (in routenrichtung)
        XCTAssertGreaterThan(t.carrot(ahead: 25).x, l.point(at: t.progress).x)
        _ = walk(&t, along: l, from: 100, to: 160)
        XCTAssertFalse(t.wrongWay)
    }

    func testFirstCueAtStart() {
        let l = square()
        var t = WalkTracker(line: l, cues: [RouteCue(s: 0, text: "los")])
        XCTAssertEqual(t.update(position: .zero, accuracy: 5), [.cue("los")])
    }
}

final class RouteShaperTests: XCTestCase {
    func testRemovesDeadEndSpur() {
        // 100 m nord, 50 m stichweg ost und zurück, dann weiter 100 m nord
        let pts = [Vec3(x: 0, y: 0, z: 0), Vec3(x: 0, y: 100, z: 0), Vec3(x: 50, y: 100, z: 0),
                   Vec3(x: 0, y: 100, z: 0), Vec3(x: 0, y: 200, z: 0)]
        let cleaned = RouteLine(points: RouteShaper.removeSpurs(pts))
        XCTAssertEqual(cleaned.length, 200, accuracy: 12)
        XCTAssertLessThan(cleaned.points.map { $0.x }.max() ?? 99, 15)
    }

    func testKeepsRealLoop() {
        let sq = [Vec3(x: 0, y: 0, z: 0), Vec3(x: 0, y: 100, z: 0), Vec3(x: 100, y: 100, z: 0),
                  Vec3(x: 100, y: 0, z: 0), Vec3(x: 0, y: 0, z: 0)]
        XCTAssertEqual(RouteLine(points: RouteShaper.removeSpurs(sq)).length, 400, accuracy: 6)
    }

    func testOverlap() {
        let sq = [Vec3(x: 0, y: 0, z: 0), Vec3(x: 0, y: 200, z: 0), Vec3(x: 200, y: 200, z: 0),
                  Vec3(x: 200, y: 0, z: 0), Vec3(x: 0, y: 0, z: 0)]
        XCTAssertLessThan(RouteShaper.overlapFraction(sq), 0.05)
        // 400 m raus, gleiche strecke zurück
        let outBack = [Vec3(x: 0, y: 0, z: 0), Vec3(x: 0, y: 400, z: 0), Vec3(x: 0, y: 0, z: 0)]
        XCTAssertGreaterThan(RouteShaper.overlapFraction(outBack), 0.8)
    }

    func testTurnCuesOnSquare() {
        let line = RouteLine(points: [Vec3(x: 0, y: 0, z: 0), Vec3(x: 0, y: 100, z: 0), Vec3(x: 100, y: 100, z: 0),
                                      Vec3(x: 100, y: 0, z: 0), Vec3(x: 0, y: 0, z: 0)])
        let cues = RouteShaper.turnCues(line)
        XCTAssertEqual(cues.map(\.text), ["rechts abbiegen", "rechts abbiegen", "rechts abbiegen"])
        XCTAssertEqual(cues[0].s, 100, accuracy: 6)
    }

    func testStraightHasNoCues() {
        let line = RouteLine(points: [Vec3(x: 0, y: 0, z: 0), Vec3(x: 0, y: 300, z: 0)])
        XCTAssertTrue(RouteShaper.turnCues(line).isEmpty)
    }
}

final class MelodyWalkerTests: XCTestCase {
    func testStaysInRangeHasRestsAndVaries() {
        var w = MelodyWalker(noteCount: 10, seed: 42)
        var notes: [Int] = []
        var rests = 0
        for _ in 0..<400 {
            let s = w.next()
            if let n = s.note { notes.append(n) } else { rests += 1 }
            XCTAssertGreaterThan(s.gap, 0)
        }
        XCTAssertTrue(notes.allSatisfy { (0..<10).contains($0) })
        XCTAssertGreaterThan(rests, 20)
        XCTAssertGreaterThanOrEqual(Set(notes).count, 7, "soll den tonraum nutzen")
        // keine sprünge größer als 3 (schritte max 2 + mitte-zug 1)
        for (a, b) in zip(notes, notes.dropFirst()) { XCTAssertLessThanOrEqual(abs(a - b), 3) }
    }

    func testSeedsDiffer() {
        var a = MelodyWalker(seed: 1), b = MelodyWalker(seed: 2)
        let sa = (0..<30).map { _ in a.next() }, sb = (0..<30).map { _ in b.next() }
        XCTAssertNotEqual(sa, sb)
    }
}
