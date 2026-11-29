import XCTest
@testable import Unseen

final class GeoTests: XCTestCase {
    func testWrap() {
        XCTAssertEqual(Geo.wrap(0), 0, accuracy: 1e-9)
        XCTAssertEqual(Geo.wrap(3 * .pi), .pi, accuracy: 1e-9)
        XCTAssertEqual(Geo.wrap(-3 * .pi / 2), .pi / 2, accuracy: 1e-9)
        XCTAssertEqual(Geo.wrap(Geo.rad(370)), Geo.rad(10), accuracy: 1e-9)
    }

    func testENUNorthAndEast() {
        let n = Geo.enu(lat: 52.001, lon: 7.0, originLat: 52.0, originLon: 7.0)
        XCTAssertEqual(n.y, 111.3, accuracy: 0.5)
        XCTAssertEqual(n.x, 0, accuracy: 1e-6)
        let e = Geo.enu(lat: 52.0, lon: 7.001, originLat: 52.0, originLon: 7.0)
        XCTAssertEqual(e.x, 111.3 * cos(Geo.rad(52)), accuracy: 0.5)
    }

    func testBearing() {
        XCTAssertEqual(Geo.bearing(from: .zero, to: Vec3(x: 0, y: 10, z: 0)), 0, accuracy: 1e-9)
        XCTAssertEqual(Geo.bearing(from: .zero, to: Vec3(x: 10, y: 0, z: 0)), .pi / 2, accuracy: 1e-9)
        XCTAssertEqual(Geo.bearing(from: .zero, to: Vec3(x: -10, y: 0, z: 0)), -.pi / 2, accuracy: 1e-9)
    }

    func testDescribe() {
        XCTAssertEqual(Geo.describe(relative: 0), "vor dir")
        XCTAssertEqual(Geo.describe(relative: Geo.rad(40)), "rechts vorne")
        XCTAssertEqual(Geo.describe(relative: Geo.rad(-90)), "links von dir")
        XCTAssertEqual(Geo.describe(relative: Geo.rad(130)), "rechts hinten")
        XCTAssertEqual(Geo.describe(relative: Geo.rad(190)), "hinter dir")
    }

    func testSpokenDistance() {
        XCTAssertEqual(Geo.spokenDistance(5), "ganz nah")
        XCTAssertEqual(Geo.spokenDistance(38), "40 Meter")
        XCTAssertEqual(Geo.spokenDistance(143), "140 Meter")
    }
}

final class HeadingFusionTests: XCTestCase {
    func testRecenter() {
        var f = HeadingFusion()
        f.recenter(yaw: 1.3, to: Geo.rad(90))
        XCTAssertEqual(f.bearing(yaw: 1.3), Geo.rad(90), accuracy: 1e-9)
    }

    func testTurningLeftDecreasesBearing() {
        var f = HeadingFusion()
        f.recenter(yaw: 0, to: 0)
        // yaw ccw-positiv: links drehen -> yaw steigt -> bearing sinkt
        XCTAssertEqual(f.bearing(yaw: Geo.rad(30)), Geo.rad(-30), accuracy: 1e-9)
    }

    func testInvertKeepsCurrentBearing() {
        var f = HeadingFusion()
        f.recenter(yaw: 0.4, to: 1.0)
        f.setInverted(true, currentYaw: 0.4)
        XCTAssertEqual(f.bearing(yaw: 0.4), 1.0, accuracy: 1e-9)
        XCTAssertEqual(f.bearing(yaw: 0.5), 1.1, accuracy: 1e-9)
    }

    func testNudge() {
        var f = HeadingFusion()
        f.recenter(yaw: 0, to: 0)
        f.nudge(yaw: 0, toward: Geo.rad(20), gain: 0.5)
        XCTAssertEqual(f.bearing(yaw: 0), Geo.rad(10), accuracy: 1e-9)
    }

    func testCourseAlignerAcrossNorth() {
        var a = CourseAligner()
        XCTAssertNil(a.add(course: Geo.rad(355)))
        XCTAssertNil(a.add(course: Geo.rad(3)))
        XCTAssertNil(a.add(course: Geo.rad(358)))
        let m = a.add(course: Geo.rad(4))
        XCTAssertNotNil(m)
        XCTAssertEqual(abs(Geo.wrap(m ?? 1)), 0, accuracy: Geo.rad(5))
    }

    func testCourseAlignerRejectsZigzag() {
        var a = CourseAligner()
        for c in [0.0, 60, -60, 30] { _ = a.add(course: Geo.rad(c)) }
        XCTAssertNil(a.add(course: Geo.rad(-40)))
    }
}

final class KnockDetectorTests: XCTestCase {
    /// 100hz-strom, spikes an den angegebenen zeiten
    private func run(_ d: inout KnockDetector, seconds: Double, spikes: [Double], base: (Double) -> Double = { _ in 0 }) -> Int {
        var fired = 0
        var t = 0.0
        while t < seconds {
            var z = base(t)
            if spikes.contains(where: { abs($0 - t) < 0.005 }) { z += 2.5 }
            if d.process(x: 0, y: 0, z: z, t: t) { fired += 1 }
            t += 0.01
        }
        return fired
    }

    func testDoubleKnockFires() {
        var d = KnockDetector()
        XCTAssertEqual(run(&d, seconds: 2, spikes: [0.5, 0.75]), 1)
    }

    func testSingleKnockDoesNot() {
        var d = KnockDetector()
        XCTAssertEqual(run(&d, seconds: 2, spikes: [0.5]), 0)
    }

    func testTooSlowDoesNot() {
        var d = KnockDetector()
        XCTAssertEqual(run(&d, seconds: 3, spikes: [0.5, 1.5]), 0)
    }

    func testSmoothWalkingDoesNot() {
        var d = KnockDetector()
        // ~2 schritte/s, weiche kurve mit 1 g amplitude
        XCTAssertEqual(run(&d, seconds: 10, spikes: [], base: { sin(2 * .pi * 2 * $0) }), 0)
    }
}
