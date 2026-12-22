import XCTest
@testable import RoadtripCore

/// Following curves, the five-minute look-ahead, and keeping up in a city.
final class CurvesAndCityTests: XCTestCase {
    let start = Coordinate(latitude: 42, longitude: -71)
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    /// A point `s` meters along a right-hand curve of radius `r` heading north from `start`,
    /// `offset` meters to the right of it (negative: left, the outside of the curve).
    func onRightCurve(s: Double, r: Double, offset: Double = 0) -> Coordinate {
        let a = s / r
        let rr = r - offset
        let x = rr * sin(a), y = r - rr * cos(a)   // x north, y east
        let north = Geo.destination(from: start, bearing: 0, distance: x)
        return Geo.destination(from: north, bearing: y >= 0 ? 90 : 270, distance: abs(y))
    }

    /// Feeds the engine fixes along that curve, one a second, and returns the last one.
    func driveCurve(_ engine: inout TriggerEngine, r: Double, speed: Double, seconds: Int) -> VehicleState {
        var state = VehicleState(coordinate: start, speed: speed, course: 0, timestamp: t0)
        for i in 0...seconds {
            let s = Double(i) * speed
            let course = (s / r) * 180 / .pi
            state = VehicleState(coordinate: onRightCurve(s: s, r: r), speed: speed, course: course,
                                 timestamp: t0.addingTimeInterval(Double(i)))
            engine.observe(state)
        }
        return state
    }

    func place(_ id: String, at c: Coordinate, source: POISource = .curated, reach: Double? = nil) -> POI {
        POI(id: id, name: id, coordinate: c, kind: .landmark, themes: [.history], minAge: 0,
            summary: "A test place with a long enough description.", reachMeters: reach, priority: 3, source: source)
    }

    func testAlongCurveMeasuresTheRoadNotAStraightLine() throws {
        // On a 1 km right curve, a place on the road 500 m along is straight-line 122 m to the right.
        let a = 0.5, r = 1000.0
        let onRoad = try XCTUnwrap(TriggerEngine.alongCurve(x: r * sin(a), y: r - r * cos(a),
                                                            curvature: 1 / r, maxTurn: 90))
        XCTAssertEqual(onRoad.along, 500, accuracy: 1)
        XCTAssertEqual(onRoad.cross, 0, accuracy: 1)
        // 100 m inside the curve is on the right.
        let inside = try XCTUnwrap(TriggerEngine.alongCurve(x: 900 * sin(a), y: r - 900 * cos(a),
                                                            curvature: 1 / r, maxTurn: 90))
        XCTAssertEqual(inside.cross, 100, accuracy: 1)
        // Left-hand curve: the mirror image.
        let left = try XCTUnwrap(TriggerEngine.alongCurve(x: 900 * sin(a), y: -(r - 900 * cos(a)),
                                                          curvature: -1 / r, maxTurn: 90))
        XCTAssertEqual(left.along, 500, accuracy: 1)   // measured along the road
        XCTAssertEqual(left.cross, -100, accuracy: 1)
        // Past a quarter turn, no guess.
        XCTAssertNil(TriggerEngine.alongCurve(x: -10, y: 1500, curvature: 1 / r, maxTurn: 90))
    }

    func testCurveGetsTheSideRight() throws {
        var engine = TriggerEngine()
        let state = driveCurve(&engine, r: 1000, speed: 25, seconds: 6)
        let k = try XCTUnwrap(engine.curvature(for: state))
        XCTAssertEqual(1 / k, 1000, accuracy: 50)
        // 150 m outside the curve (the driver's left), 700 m further on. In a straight line from
        // here it looks to the right.
        let s = 150 + 700.0
        let outside = place("outside", at: onRightCurve(s: s, r: 1000, offset: -150))
        let straight = Geo.relation(from: state.coordinate, to: outside.coordinate, direction: state.course)
        XCTAssertEqual(straight.side, .right)
        let rel = engine.relation(to: outside, from: state)
        XCTAssertEqual(rel.side, .left)
        XCTAssertEqual(try XCTUnwrap(rel.crossTrack), -150, accuracy: 15)
        XCTAssertEqual(try XCTUnwrap(rel.alongTrack), 700, accuracy: 20)
    }

    func testCurveBringsAPlaceIntoReachThatAStraightLineMisses() {
        var engine = TriggerEngine()
        // A tighter 400 m curve at 20 m/s; a place 80 m inside it, 600 m on, that counts within
        // 200 m of the road. A straight line puts it 300+ m away.
        let state = driveCurve(&engine, r: 400, speed: 20, seconds: 5)
        let s = 100 + 600.0
        let onRoad = place("bend", at: onRightCurve(s: s, r: 400, offset: 80), reach: 200)
        let straight = Geo.relation(from: state.coordinate, to: onRoad.coordinate, direction: state.course)
        XCTAssertGreaterThan(abs(straight.crossTrack ?? 0), 300)
        let trigger = engine.next(state: state, pois: [onRoad], preferences: UserPreferences(),
                                  storySeconds: { _ in 60 })
        XCTAssertEqual(trigger?.poi.id, "bend")
        XCTAssertEqual(trigger?.relation.side, .right)
    }

    func testJunctionTurnAndWobbleAreNotCurves() {
        // A 90° turn in 4 s at 8 m/s: a radius of about 20 m, so a junction, not a bend.
        var turning = TriggerEngine()
        for i in 0...4 {
            turning.observe(VehicleState(coordinate: start, speed: 8, course: Double(i) * 22.5,
                                         timestamp: t0.addingTimeInterval(Double(i))))
        }
        XCTAssertNil(turning.curvature(for: VehicleState(coordinate: start, speed: 8, course: 90,
                                                         timestamp: t0.addingTimeInterval(4))))
        // GPS wobbling either side of straight.
        var wobbling = TriggerEngine()
        let courses = [0.0, 3, -2, 4, -3, 2]
        for (i, c) in courses.enumerated() {
            wobbling.observe(VehicleState(coordinate: start, speed: 25, course: (c + 360).truncatingRemainder(dividingBy: 360),
                                          timestamp: t0.addingTimeInterval(Double(i))))
        }
        XCTAssertNil(wobbling.curvature(for: VehicleState(coordinate: start, speed: 25, course: 2,
                                                          timestamp: t0.addingTimeInterval(5))))
        // Slowing for a light forgets the curve.
        var engine = TriggerEngine()
        _ = driveCurve(&engine, r: 1000, speed: 25, seconds: 6)
        engine.observe(VehicleState(coordinate: start, speed: 1, course: -1, timestamp: t0.addingTimeInterval(7)))
        XCTAssertTrue(engine.recentCourses.isEmpty)
    }

    func testUpNextLooksFiveMinutesAhead() {
        let engine = TriggerEngine()
        let state = VehicleState(coordinate: start, speed: 25, course: 0, timestamp: t0)
        let soon = place("soon", at: Geo.destination(from: start, bearing: 0, distance: 25 * 240))
        let later = place("later", at: Geo.destination(from: start, bearing: 0, distance: 25 * 600))
        let list = engine.upcomingList(state: state, pois: [later, soon], preferences: UserPreferences())
        XCTAssertEqual(list.map(\.poi.id), ["soon"])
    }

    func testCityCapsWikipediaReachOnly() {
        var engine = TriggerEngine()
        engine.config.wikipediaReachCap = 300
        let state = VehicleState(coordinate: start, speed: 10, course: 0, timestamp: t0)
        let ahead = Geo.destination(from: start, bearing: 0, distance: 200)
        let blocksOver = Geo.destination(from: ahead, bearing: 90, distance: 450)
        let wiki = place("wiki", at: blocksOver, source: .wikipedia)
        XCTAssertTrue(engine.candidates(state: state, pois: [wiki], preferences: UserPreferences()).isEmpty)
        let curated = place("curated", at: blocksOver)
        XCTAssertEqual(engine.candidates(state: state, pois: [curated], preferences: UserPreferences()).first?.poi.id,
                       "curated")
        engine.config.wikipediaReachCap = nil
        XCTAssertFalse(engine.candidates(state: state, pois: [wiki], preferences: UserPreferences()).isEmpty)
    }

    func testLookupsKeepUpInACityAndRelaxInTheCountry() throws {
        var planner = LookupPlanner()
        var state = VehicleState(coordinate: start, speed: 10, course: 0, timestamp: t0)
        // The first lookup is where the car is.
        let first = try XCTUnwrap(planner.nextCenter(for: state))
        XCTAssertEqual(Geo.distance(first, start), 0, accuracy: 1)

        // Downtown: 20 articles within 400 m. That's all a lookup covers there.
        let dense = (0..<20).map { Geo.destination(from: first, bearing: Double($0) * 18, distance: 20 + Double($0) * 19) }
        planner.covered(center: first, found: dense, at: t0)
        XCTAssertTrue(planner.isDense)
        XCTAssertEqual(try XCTUnwrap(planner.coveredRadius), 381, accuracy: 1)
        // At 10 m/s the look-ahead is 1.2 km out, past the covered area, but not within 10 s.
        state.timestamp = t0.addingTimeInterval(5)
        XCTAssertNil(planner.nextCenter(for: state))
        state.timestamp = t0.addingTimeInterval(11)
        XCTAssertNotNil(planner.nextCenter(for: state))

        // Open country: Wikipedia found only 6, so the whole 10 km circle is covered.
        var rural = LookupPlanner()
        rural.covered(center: start, found: Array(dense.prefix(6)), at: t0)
        XCTAssertFalse(rural.isDense)
        let highway = { (meters: Double) in
            VehicleState(coordinate: Geo.destination(from: self.start, bearing: 0, distance: meters),
                         speed: 30, course: 0, timestamp: self.t0.addingTimeInterval(600))
        }
        XCTAssertNil(rural.nextCenter(for: highway(1000)))       // look-ahead 4 km out: still covered
        XCTAssertNotNil(rural.nextCenter(for: highway(2500)))    // 6.5 km out: past 60% of 10 km
    }
}
