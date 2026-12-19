import XCTest
@testable import RoadtripCore

final class TriggerEngineTests: XCTestCase {
    let car = Coordinate(latitude: 42, longitude: -71)
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func poi(_ id: String, ahead: Double, right: Double, kind: POIKind = .landmark,
             minAge: Int = 0, priority: Int = 3, themes: Set<Theme> = [.history]) -> POI {
        let along = Geo.destination(from: car, bearing: 0, distance: ahead)
        let coord = Geo.destination(from: along, bearing: right >= 0 ? 90 : 270, distance: abs(right))
        return POI(id: id, name: id, coordinate: coord, kind: kind, themes: themes, minAge: minAge,
                   summary: "A test place with a long enough description.", priority: priority)
    }

    func northbound(speed: Double = 20, at date: Date? = nil) -> VehicleState {
        VehicleState(coordinate: car, speed: speed, course: 0, timestamp: date ?? t0)
    }

    func testTriggersWhenPassingSoon() {
        var engine = TriggerEngine()
        let trigger = engine.next(state: northbound(), pois: [poi("monument", ahead: 500, right: 150)],
                                  preferences: UserPreferences())
        XCTAssertEqual(trigger?.poi.id, "monument")
        XCTAssertEqual(trigger?.relation.side, .right)
    }

    func testTooFarAheadWaits() {
        var engine = TriggerEngine()
        // 2 km at 20 m/s = 100 s, beyond the 40 s lead time.
        XCTAssertNil(engine.next(state: northbound(), pois: [poi("far", ahead: 2_000, right: 100)],
                                 preferences: UserPreferences()))
        // At highway speed (33 m/s ≈ 75 mph) a closer one is in range.
        XCTAssertNotNil(engine.next(state: northbound(speed: 33), pois: [poi("near", ahead: 1_200, right: 100)],
                                    preferences: UserPreferences()))
    }

    func testOutOfReachAndBehindIgnored() {
        var engine = TriggerEngine()
        let pois = [
            poi("offroad", ahead: 300, right: 2_000),   // landmark reach is 600 m
            poi("passed", ahead: -400, right: 100),
        ]
        XCTAssertNil(engine.next(state: northbound(), pois: pois, preferences: UserPreferences()))
    }

    func testHistoricSitesReachFarther() {
        var engine = TriggerEngine()
        let site = poi("battlefield", ahead: 300, right: -1_200, kind: .historicSite)
        let trigger = engine.next(state: northbound(), pois: [site], preferences: UserPreferences())
        XCTAssertEqual(trigger?.relation.side, .left)
    }

    func testGapBetweenNarrationsAndNoRepeats() {
        var engine = TriggerEngine()
        let prefs = UserPreferences()   // balanced: 120 s gap
        let a = poi("a", ahead: 300, right: 100)
        let b = poi("b", ahead: 400, right: -100)
        XCTAssertNotNil(engine.next(state: northbound(), pois: [a, b], preferences: prefs))
        XCTAssertNil(engine.next(state: northbound(at: t0 + 30), pois: [a, b], preferences: prefs))
        let later = engine.next(state: northbound(at: t0 + 200), pois: [a, b], preferences: prefs)
        XCTAssertNotNil(later)
        XCTAssertNil(engine.next(state: northbound(at: t0 + 400), pois: [a, b], preferences: prefs),
                     "both already announced")
    }

    func testAgeAndThemeFilters() {
        var prefs = UserPreferences()
        prefs.ageBand = .littleKids
        let grim = poi("grim", ahead: 300, right: 100, minAge: 13)
        XCTAssertNil(TriggerEngine().candidates(state: northbound(), pois: [grim], preferences: prefs).first)

        prefs = UserPreferences()
        prefs.themes = [.nature]
        let battle = poi("battle", ahead: 300, right: 100, themes: [.military])
        let lake = poi("lake", ahead: 300, right: -100, kind: .natural, themes: [.nature])
        let found = TriggerEngine().candidates(state: northbound(), pois: [battle, lake], preferences: prefs)
        XCTAssertEqual(found.map(\.poi.id), ["lake"])
    }

    func testPriorityWins() {
        let minor = poi("minor", ahead: 200, right: 80, priority: 2)
        let major = poi("major", ahead: 500, right: 200, priority: 5)
        var prefs = UserPreferences()
        prefs.frequency = .chatty
        let found = TriggerEngine().candidates(state: northbound(), pois: [minor, major], preferences: prefs)
        XCTAssertEqual(found.first?.poi.id, "major")
    }

    func testStoppedUsesRadius() {
        let parked = VehicleState(coordinate: car, speed: 0, course: -1, compassHeading: nil, timestamp: t0)
        let close = poi("close", ahead: 150, right: 100)
        let far = poi("far", ahead: 900, right: 0)
        let found = TriggerEngine().candidates(state: parked, pois: [close, far], preferences: UserPreferences())
        XCTAssertEqual(found.map(\.poi.id), ["close"])
        XCTAssertEqual(found.first?.relation.side, .around)
    }

    func testCourseBeatsCompassWhenMoving() {
        let state = VehicleState(coordinate: car, speed: 20, course: 0, compassHeading: 270, timestamp: t0)
        XCTAssertEqual(state.travelDirection(minMovingSpeed: 2.5), 0)
        let slow = VehicleState(coordinate: car, speed: 1, course: 0, compassHeading: 270, timestamp: t0)
        XCTAssertEqual(slow.travelDirection(minMovingSpeed: 2.5), 270)
    }
}
