import XCTest
@testable import RoadtripCore

/// Release step 2: timing follows story length (E1), reliable sides (E4), recheck (E5),
/// gaps from the end of a story (E6), little kids fail closed (E7).
final class TimingAndTrustTests: XCTestCase {
    let car = Coordinate(latitude: 42, longitude: -71)
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func place(_ id: String, ahead: Double, right: Double, kind: POIKind = .landmark,
               source: POISource = .curated, kidApproved: Bool? = nil) -> POI {
        let along = Geo.destination(from: car, bearing: 0, distance: ahead)
        let coord = Geo.destination(from: along, bearing: right >= 0 ? 90 : 270, distance: abs(right))
        return POI(id: id, name: id, coordinate: coord, kind: kind, themes: [.history],
                   summary: "A place with a long enough description.", priority: 3, source: source,
                   kidApproved: kidApproved)
    }

    func north(speed: Double = 29, at seconds: Double = 0, course: Double = 0, accuracy: Double? = nil) -> VehicleState {
        VehicleState(coordinate: car, speed: speed, course: course, timestamp: t0 + seconds, courseAccuracy: accuracy)
    }

    // MARK: E1 start time follows story length

    func testLeadFollowsTheBriefsTable() {
        XCTAssertEqual(StoryLength.leadSeconds(storySeconds: 15), 19, accuracy: 0.01)
        XCTAssertEqual(StoryLength.leadSeconds(storySeconds: 30), 28, accuracy: 0.01)
        XCTAssertEqual(StoryLength.leadSeconds(storySeconds: 45), 37, accuracy: 0.01)
        XCTAssertEqual(StoryLength.leadSeconds(storySeconds: 60), 46, accuracy: 0.01)
        XCTAssertEqual(StoryLength.leadSeconds(storySeconds: 200), 60, "capped at a minute")
        XCTAssertEqual(StoryLength.leadSeconds(storySeconds: 30, timing: .earlier), 36, accuracy: 0.01)
        XCTAssertEqual(StoryLength.leadSeconds(storySeconds: 30, timing: .later), 22, accuracy: 0.01)
    }

    func testLongStoriesStartEarlier() {
        // 900 m ahead at 29 m/s (65 mph) is 31 s away.
        let spot = place("spot", ahead: 900, right: 150)
        var engine = TriggerEngine()
        XCTAssertNil(engine.next(state: north(), pois: [spot], preferences: UserPreferences(), storySeconds: { _ in 15 }),
                     "a 15 s story waits until 19 s out")
        XCTAssertNotNil(engine.next(state: north(), pois: [spot], preferences: UserPreferences(), storySeconds: { _ in 45 }),
                        "a 45 s story starts 37 s out")
    }

    func testRecordedLengthsDriveTheEstimate() throws {
        let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/audio/timings.json")
        let timings = try JSONDecoder().decode([String: ClipTiming].self, from: Data(contentsOf: audio))
        let fort = try XCTUnwrap(timings["fort-mchenry.a.body"])
        XCTAssertEqual(fort.s.count, 4, "four sentences")
        XCTAssertEqual(fort.sentenceStart(before: 10), fort.s[1])

        let poi = POI(id: "fort-mchenry", name: "Fort McHenry", coordinate: car, kind: .historicSite,
                      themes: [.military], summary: "Unused.", source: .curated)
        XCTAssertEqual(NarrationComposer(preferences: UserPreferences()).estimatedSeconds(for: poi, timings: timings),
                       fort.d + 2.8, accuracy: 0.01)
        // Without a recording, the phone voice's length is estimated from the words.
        let wiki = POI(id: "w", name: "Somewhere", coordinate: car, kind: .landmark, themes: [.history],
                       summary: String(repeating: "word ", count: 54) + "end.", source: .wikipedia)
        let estimate = NarrationComposer(preferences: UserPreferences()).estimatedSeconds(for: wiki)
        XCTAssertEqual(estimate, 24, accuracy: 3)
    }

    // MARK: E4 left and right only when direction is reliable

    func testSlowCarKeepsLastGoodHeading() {
        var engine = TriggerEngine()
        let spot = place("spot", ahead: 100, right: 150)
        _ = engine.next(state: north(), pois: [], preferences: UserPreferences())
        // Stopped at a light, phone course garbage: still "right", from the last good heading.
        let stopped = VehicleState(coordinate: car, speed: 0.5, course: 270, timestamp: t0 + 20)
        XCTAssertEqual(engine.relation(to: spot, from: stopped).side, .right)
        // With no good heading ever, there's no side at all.
        XCTAssertEqual(TriggerEngine().relation(to: spot, from: stopped).side, .around)
    }

    func testUncertainCourseIsNotTrusted() {
        let engine = TriggerEngine()
        XCTAssertFalse(engine.hasReliableCourse(north(accuracy: 40)))
        XCTAssertTrue(engine.hasReliableCourse(north(accuracy: 10)))
        XCTAssertFalse(engine.hasReliableCourse(north(speed: 2)), "below 5 mph")
    }

    func testNearlyStraightAheadIsAhead() {
        let engine = TriggerEngine()
        XCTAssertEqual(engine.relation(to: place("a", ahead: 800, right: 90), from: north()).side, .ahead)
        // 17° off, but 300 m to the side: we'll pass it on the right, so say so.
        XCTAssertEqual(engine.relation(to: place("b", ahead: 1_000, right: 300), from: north()).side, .right)
    }

    // MARK: E5 recheck before speaking

    func testRecheckDropsPassedOrTurnedAwayPlaces() {
        let engine = TriggerEngine()
        let spot = place("spot", ahead: 400, right: 100)
        XCTAssertNotNil(engine.recheck(spot, state: north()))
        // After a long navigation prompt, the place is behind.
        let later = VehicleState(coordinate: Geo.destination(from: car, bearing: 0, distance: 900),
                                 speed: 29, course: 0, timestamp: t0 + 30)
        XCTAssertNil(engine.recheck(spot, state: later))
        // Turned off east two kilometers back: the place is behind us now.
        let turned = VehicleState(coordinate: Geo.destination(from: car, bearing: 90, distance: 2_000),
                                  speed: 29, course: 90, timestamp: t0 + 60)
        XCTAssertNil(engine.recheck(spot, state: turned))
    }

    // MARK: E6 gap from the end of the last story

    func testGapRunsFromTheEndOfTheStory() {
        var engine = TriggerEngine()   // balanced: 120 s
        let prefs = UserPreferences()
        let a = place("a", ahead: 300, right: 100), b = place("b", ahead: 400, right: -100)
        XCTAssertNotNil(engine.next(state: north(speed: 20), pois: [a, b], preferences: prefs))
        engine.finished(at: t0 + 50)   // a 50-second story
        XCTAssertNil(engine.next(state: north(speed: 20, at: 130), pois: [a, b], preferences: prefs),
                     "only 80 s since it ended")
        XCTAssertNotNil(engine.next(state: north(speed: 20, at: 171), pois: [a, b], preferences: prefs))
    }

    // MARK: E7 fail closed for little kids

    func testLittleKidsOnlyHearApprovedWikipediaPlaces() {
        var prefs = UserPreferences()
        prefs.ageBand = .littleKids
        XCTAssertFalse(prefs.allows(place("w", ahead: 0, right: 0, source: .wikipedia)))
        XCTAssertTrue(prefs.allows(place("w", ahead: 0, right: 0, source: .wikipedia, kidApproved: true)))
        XCTAssertTrue(prefs.allows(place("c", ahead: 0, right: 0)), "hand-written stops are checked by people")
        prefs.ageBand = .kids
        XCTAssertTrue(prefs.allows(place("w", ahead: 0, right: 0, source: .wikipedia)))
    }

    func testCategoriesAreApprovedFromTheDescription() throws {
        XCTAssertTrue(ContentClassifier.isKidApprovedCategory(description: "Bridge in Cupertino, California, US"))
        XCTAssertTrue(ContentClassifier.isKidApprovedCategory(description: "Historical museum in California, U.S."))
        XCTAssertFalse(ContentClassifier.isKidApprovedCategory(description: "Apple headquarters in Cupertino, California, US"))
        XCTAssertFalse(ContentClassifier.isKidApprovedCategory(description: nil), "no description: not approved")
    }

    // MARK: Odds and ends

    func testSentenceStartForResuming() {
        let text = "First one here. Second one is longer! Third."
        XCTAssertEqual(StoryLength.sentenceStart(in: text, before: 25), 16)
        XCTAssertEqual(StoryLength.sentenceStart(in: text, before: 5), 0)
        XCTAssertEqual(StoryLength.sentenceStart(in: text, before: 40), 38)
    }

    func testOldSavedSettingsStillLoad() throws {
        let old = #"{"ageBand":"kids","themes":["history"],"frequency":"chatty","units":"metric","includeWikipedia":false,"leadTimeSeconds":55,"speechRate":0.45}"#
        let prefs = try JSONDecoder().decode(UserPreferences.self, from: Data(old.utf8))
        XCTAssertEqual(prefs.ageBand, .kids)
        XCTAssertEqual(prefs.frequency, .chatty)
        XCTAssertEqual(prefs.timing, .normal)
        XCTAssertFalse(prefs.includeWikipedia)
    }
}
