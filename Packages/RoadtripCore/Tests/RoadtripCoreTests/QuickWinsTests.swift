import XCTest
@testable import RoadtripCore

/// Release step 1: visibility wording, recorded clips, trip-long memory, and drive recording/replay.
final class QuickWinsTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    func curated() throws -> [POI] {
        try JSONDecoder().decode([POI].self, from: Data(contentsOf: Self.repo
            .appendingPathComponent("RoadtripGuide/Resources/curated_pois.json")))
    }

    func place(_ visibility: Visibility?, source: POISource = .curated, kind: POIKind = .landmark) -> POI {
        POI(id: "p", name: "the Old Mill", coordinate: Coordinate(latitude: 0, longitude: 0), kind: kind,
            themes: [.history], summary: "A mill. It ground corn for two hundred years.",
            kidSummary: "This mill made flour!", source: source, visibility: visibility)
    }

    let right = Relation(distance: 500, relativeBearing: 30, alongTrack: 450, crossTrack: 200, side: .right)
    let july = Date(timeIntervalSince1970: 1_783_000_000)      // mid 2026
    let january = Date(timeIntervalSince1970: 1_768_000_000)   // January 2026

    func compose(_ poi: POI, kid: Bool = false, side: Relation? = nil, at date: Date? = nil) -> Narration {
        var prefs = UserPreferences()
        if kid { prefs.ageBand = .littleKids }
        return NarrationComposer(preferences: prefs)
            .compose(Trigger(poi: poi, relation: side ?? right, score: 1), at: date ?? july)
    }

    // MARK: Never point at something people can't see

    func testHiddenPlacesAreOnlyNearby() {
        XCTAssertTrue(compose(place(.no)).text.hasPrefix("Nearby, off to your right, in about a quarter mile: the Old Mill."))
        let kid = compose(place(.no), kid: true).text
        XCTAssertTrue(kid.contains("off to the right") && kid.contains("the Old Mill"), kid)
        XCTAssertFalse(kid.contains("Guess what"))
        let ahead = Relation(distance: 900, relativeBearing: 5, alongTrack: 900, crossTrack: 50, side: .ahead)
        XCTAssertTrue(compose(place(.no), side: ahead).text.hasPrefix("Nearby, up ahead, in about half a mile: the Old Mill."))
        XCTAssertTrue(compose(place(.yes)).text.hasPrefix("Coming up on your right, in about a quarter mile: the Old Mill."))
    }

    func testWikipediaPlacesDefaultToNearby() {
        XCTAssertTrue(compose(place(nil, source: .wikipedia)).text.hasPrefix("Nearby, off to your right"))
    }

    func testSeasonalPlacesShowWhenLeavesAreDown() {
        XCTAssertTrue(compose(place(.seasonal), at: january).text.hasPrefix("Coming up on your right"))
        XCTAssertTrue(compose(place(.seasonal), at: july).text.hasPrefix("Nearby, off to your right"))
    }

    // MARK: Recorded clips

    func testClipsMatchTheSpokenIntroduction() {
        XCTAssertEqual(compose(place(.yes)).clips, ["p.a.right", "p.a.body"])
        XCTAssertEqual(compose(place(.no), kid: true).clips, ["p.k.near-right", "p.k.body"])
        XCTAssertEqual(compose(place(.yes, kind: .crossing)).clips, ["p.a.x", "p.a.body"])
        XCTAssertNil(compose(place(nil, source: .wikipedia)).clips, "Wikipedia has no recordings")
        let behind = Relation(distance: 100, relativeBearing: 170, alongTrack: -20, crossTrack: 30, side: .behind)
        XCTAssertNil(compose(place(.yes), side: behind).clips, "no recording says 'we just passed'")
    }

    func testEveryStopIsMarkedAndRecorded() throws {
        let audio = Self.repo.appendingPathComponent("docs/audio")
        let sides: [Side] = [.left, .right, .ahead, .around]
        for poi in try curated() {
            XCTAssertNotNil(poi.visibility, "\(poi.id) needs a visible mark")
            for date in [january, july] {
                for kid in [false, true] {
                    for side in sides {
                        let rel = Relation(distance: 400, relativeBearing: 0, alongTrack: side == .around ? nil : 400,
                                           crossTrack: side == .around ? nil : 100, side: side)
                        for clip in compose(poi, kid: kid, side: rel, at: date).clips ?? [] {
                            XCTAssertTrue(FileManager.default.fileExists(atPath: audio.appendingPathComponent("\(clip).mp3").path),
                                          "missing recording \(clip).mp3")
                        }
                    }
                }
            }
        }
        for greeting in ["greet.a", "greet.k"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: audio.appendingPathComponent("\(greeting).mp3").path))
        }
    }

    // MARK: Trip-long memory

    func testNoRepeatsOnTheDriveHome() {
        let car = Coordinate(latitude: 42, longitude: -71)
        let spot = Geo.destination(from: Geo.destination(from: car, bearing: 0, distance: 400), bearing: 90, distance: 100)
        let poi = POI(id: "mill", name: "the Mill", coordinate: spot, kind: .landmark, themes: [.history],
                      summary: "A mill with a long enough story.", priority: 3)
        let day1 = Date(timeIntervalSince1970: 1_000_000)
        var engine = TriggerEngine()
        XCTAssertNotNil(engine.next(state: VehicleState(coordinate: car, speed: 20, course: 0, timestamp: day1),
                                    pois: [poi], preferences: UserPreferences()))

        // The app restarts overnight and restores what was heard.
        var tomorrow = TriggerEngine()
        tomorrow.restore(announced: engine.announced)
        XCTAssertNil(tomorrow.next(state: VehicleState(coordinate: car, speed: 20, course: 0,
                                                       timestamp: day1 + 26 * 3600),
                                   pois: [poi], preferences: UserPreferences()))
    }

    // MARK: Drive recording and replay

    func testGPXRoundTrip() {
        let t = Date(timeIntervalSince1970: 1_700_000_000)
        let points = [
            TrackPoint(coordinate: Coordinate(latitude: 39.2780, longitude: -76.6227), time: t, speed: 29.5, course: 45),
            TrackPoint(coordinate: Coordinate(latitude: 39.2790, longitude: -76.6210), time: t + 1),
        ]
        let parsed = GPX.parse(GPX.document(name: "Drive <test> & more", points: points))
        XCTAssertEqual(parsed, points)
        // A drive cut off mid-file (no footer) still reads.
        XCTAssertEqual(GPX.parse(GPX.header(name: "x") + points.map(GPX.line).joined()).count, 2)
    }

    func testSampleRouteReplaysPastLexingtonGreen() throws {
        let text = try String(contentsOf: Self.repo.appendingPathComponent("RoadtripGuide/Simulation/LexingtonToConcord.gpx"),
                              encoding: .utf8)
        let points = GPX.densify(GPX.parse(text))
        XCTAssertGreaterThan(points.count, 300)
        let states = GPX.states(from: points)
        XCTAssertTrue(states.dropFirst().allSatisfy { $0.speed > 5 && $0.course >= 0 }, "speed and course are derived")

        let pois = try curated()
        var engine = TriggerEngine()
        var prefs = UserPreferences()
        prefs.frequency = .chatty
        var told: [String] = []
        for state in states {
            if let trigger = engine.next(state: state, pois: pois, preferences: prefs) { told.append(trigger.poi.id) }
        }
        XCTAssertEqual(told.first, "lexington-battle-green")
        XCTAssertTrue(told.contains("old-north-bridge"), "told: \(told)")
    }
}
