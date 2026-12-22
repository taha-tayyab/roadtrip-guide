import XCTest
@testable import RoadtripCore

/// Release step 3: what the driving screen needs from the core. Moving or parked, light or dark,
/// "Next, in about 6 min", "What's around here?", Mixed wording, and the trip recap.
final class DrivingScreenTests: XCTestCase {
    let car = Coordinate(latitude: 42, longitude: -71)
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func place(_ id: String, ahead: Double, right: Double, priority: Int = 3,
               kind: POIKind = .landmark) -> POI {
        let along = Geo.destination(from: car, bearing: 0, distance: ahead)
        let coord = Geo.destination(from: along, bearing: right >= 0 ? 90 : 270, distance: abs(right))
        return POI(id: id, name: id, coordinate: coord, kind: kind, themes: [.history],
                   summary: "A place with a long enough description. And a second sentence.",
                   priority: priority, source: .curated)
    }

    func state(speed: Double, at seconds: Double, course: Double = 0) -> VehicleState {
        VehicleState(coordinate: car, speed: speed, course: course, timestamp: t0 + seconds)
    }

    // MARK: Moving or parked

    func testRedLightIsNotParked() {
        var m = MotionTracker()
        XCTAssertEqual(m.update(state(speed: 25, at: 0)), .moving)
        XCTAssertEqual(m.update(state(speed: 0, at: 10)), .stopped)
        XCTAssertEqual(m.update(state(speed: 0, at: 50)), .stopped, "40 s at a light")
        XCTAssertEqual(m.update(state(speed: 0, at: 70)), .parked, "60 s stopped")
        XCTAssertEqual(m.stoppedFor(at: t0 + 100), 90)
        XCTAssertEqual(m.update(state(speed: 2.0, at: 80)), .parked, "creeping under 5 mph is still stopped")
        XCTAssertEqual(m.update(state(speed: 3, at: 90)), .moving)
        XCTAssertEqual(m.stoppedFor(at: t0 + 100), 0)
    }

    // MARK: Light and dark

    func testSunriseAndSunsetInBoston() throws {
        let boston = Coordinate(latitude: 42.36, longitude: -71.06)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
            cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
        }
        // Published times: June 21, 2026 sunrise 5:07, sunset 8:25; Dec 21 sunrise 7:10, sunset 4:15.
        let june = try XCTUnwrap(SolarTimes.sunriseSunset(on: at(2026, 6, 21, 12, 0), at: boston))
        XCTAssertEqual(june.sunrise.timeIntervalSince(at(2026, 6, 21, 5, 7)), 0, accuracy: 240)
        XCTAssertEqual(june.sunset.timeIntervalSince(at(2026, 6, 21, 20, 25)), 0, accuracy: 240)
        let dec = try XCTUnwrap(SolarTimes.sunriseSunset(on: at(2026, 12, 21, 12, 0), at: boston))
        XCTAssertEqual(dec.sunrise.timeIntervalSince(at(2026, 12, 21, 7, 10)), 0, accuracy: 240)
        XCTAssertEqual(dec.sunset.timeIntervalSince(at(2026, 12, 21, 16, 15)), 0, accuracy: 240)

        XCTAssertTrue(SolarTimes.isDaytime(at: at(2026, 12, 21, 12, 0), at: boston))
        XCTAssertFalse(SolarTimes.isDaytime(at: at(2026, 12, 21, 17, 0), at: boston))
        XCTAssertFalse(SolarTimes.isDaytime(at: at(2026, 12, 21, 6, 30), at: boston))
        XCTAssertTrue(SolarTimes.isDaytime(at: at(2026, 6, 21, 20, 0), at: boston))
        // Late evening is still the same local day, even though it's tomorrow in UTC.
        XCTAssertFalse(SolarTimes.isDaytime(at: at(2026, 6, 21, 23, 30), at: boston))
    }

    func testPolarDaysDontCrash() {
        let north = Coordinate(latitude: 78, longitude: 15)
        let june = Date(timeIntervalSince1970: 1_782_000_000)   // late June 2026
        XCTAssertNil(SolarTimes.sunriseSunset(on: june, at: north))
        XCTAssertTrue(SolarTimes.isDaytime(at: june, at: north))
    }

    // MARK: Next, in about 6 min

    func testNextPlaceAndMinutesAway() throws {
        let soon = place("soon", ahead: 3000, right: 100)
        let later = place("later", ahead: 9000, right: -100)
        let offRoad = place("off-road", ahead: 1000, right: 5000)
        let behind = place("behind", ahead: -2000, right: 50)
        let engine = TriggerEngine()
        let next = try XCTUnwrap(engine.upcoming(state: state(speed: 25, at: 0),
                                                 pois: [later, offRoad, behind, soon],
                                                 preferences: UserPreferences()))
        XCTAssertEqual(next.poi.id, "soon")
        XCTAssertEqual(next.seconds, 120, accuracy: 2)
        XCTAssertEqual(TriggerEngine.upcomingPhrase(seconds: next.seconds), "in about 2 min")
        XCTAssertEqual(TriggerEngine.upcomingPhrase(seconds: 360), "in about 6 min")
        XCTAssertEqual(TriggerEngine.upcomingPhrase(seconds: 70), "in about a minute")
        XCTAssertEqual(TriggerEngine.upcomingPhrase(seconds: 20), "coming up")
    }

    func testNextSkipsPlacesAlreadyHeardAndParkedCars() {
        let soon = place("soon", ahead: 3000, right: 100)
        var engine = TriggerEngine()
        engine.record(soon, at: t0)
        XCTAssertNil(engine.upcoming(state: state(speed: 25, at: 10), pois: [soon], preferences: UserPreferences()))
        XCTAssertNil(TriggerEngine().upcoming(state: state(speed: 0, at: 10), pois: [soon],
                                              preferences: UserPreferences()), "no direction when parked")
    }

    // MARK: What's around here?

    func testWhatsAroundHereIgnoresTheWait() throws {
        let first = place("first", ahead: 400, right: 100)
        let farther = place("farther", ahead: 3500, right: 900)   // 140 s ahead, 900 m off the road
        var engine = TriggerEngine()
        let prefs = UserPreferences()
        XCTAssertEqual(engine.next(state: state(speed: 25, at: 0), pois: [first, farther], preferences: prefs)?.poi.id,
                       "first")
        XCTAssertNil(engine.next(state: state(speed: 25, at: 5), pois: [first, farther], preferences: prefs),
                     "too soon for another story, and too far away anyway")
        let asked = try XCTUnwrap(engine.onDemand(state: state(speed: 25, at: 5), pois: [first, farther],
                                                  preferences: prefs))
        XCTAssertEqual(asked.poi.id, "farther", "on demand: the wait is ignored and the net is wider")
        XCTAssertNil(engine.onDemand(state: state(speed: 25, at: 6), pois: [first, farther], preferences: prefs),
                     "nothing left to tell")
    }

    func testWhatsAroundHereWhenParked() {
        let museum = place("museum", ahead: 1200, right: 300)
        var engine = TriggerEngine()
        XCTAssertNil(engine.next(state: state(speed: 0, at: 0), pois: [museum], preferences: UserPreferences()),
                     "too far to bring up on its own")
        XCTAssertEqual(engine.onDemand(state: state(speed: 0, at: 0), pois: [museum],
                                       preferences: UserPreferences())?.poi.id, "museum")
    }

    func testWhatsAroundHereStillRespectsAge() {
        var gory = place("gory", ahead: 500, right: 100)
        gory.minAge = 13
        var prefs = UserPreferences()
        prefs.ageBand = .littleKids
        var engine = TriggerEngine()
        XCTAssertNil(engine.onDemand(state: state(speed: 25, at: 0), pois: [gory], preferences: prefs))
    }

    // MARK: Mixed wording

    func testMixedIsTheKidHookThenOneGrownUpFact() {
        var p = place("bridge", ahead: 500, right: 120)
        p.name = "the Big Bridge"
        p.summary = "Opened in 1931, it carries fourteen lanes. It took four years to build."
        p.kidSummary = "It's so long it would take you an hour to walk across!"
        p.visibility = .yes
        let trigger = TriggerEngine().candidates(state: state(speed: 25, at: 0), pois: [p],
                                                 preferences: UserPreferences(), storySeconds: { _ in 30 }).first!
        var prefs = UserPreferences()
        prefs.ageBand = .kids
        prefs.wording = .mixed
        let n = NarrationComposer(preferences: prefs).compose(trigger, at: t0)
        XCTAssertEqual(n.text, "Look out the right window! That's the Big Bridge. Opened in 1931, it carries fourteen lanes.")
        XCTAssertEqual(n.clips, ["bridge.k.right", "bridge.m.body"])
        XCTAssertEqual(n.displayTitle, "Big Bridge")
        XCTAssertEqual(n.side, .right)
        XCTAssertEqual(n.fullText, p.summary, "parked, you can read the whole thing")

        prefs.wording = .grownUps
        XCTAssertEqual(NarrationComposer(preferences: prefs).compose(trigger, at: t0).clips,
                       ["bridge.a.right", "bridge.a.body"], "grown-ups wording even with kids aboard")
        prefs.wording = .automatic
        XCTAssertEqual(NarrationComposer(preferences: prefs).compose(trigger, at: t0).clips,
                       ["bridge.k.right", "bridge.k.body"])
    }

    func testEveryStopHasAMixedRecording() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let pois = try JSONDecoder().decode([POI].self, from: Data(contentsOf:
            root.appendingPathComponent("RoadtripGuide/Resources/curated_pois.json")))
        let timings = try JSONDecoder().decode([String: ClipTiming].self, from: Data(contentsOf:
            root.appendingPathComponent("docs/audio/timings.json")))
        for poi in pois {
            XCTAssertNotNil(timings["\(poi.id).m.body"], "\(poi.id) has no Mixed recording")
            XCTAssertLessThanOrEqual(poi.displayTitle.count, 28, "\(poi.id): title too long for two lines at 40 pt")
        }
    }

    func testOldSettingsGetDefaultWordingAndAppearance() throws {
        let old = #"{"ageBand":"adults","themes":["history"],"frequency":"balanced","units":"imperial","includeWikipedia":true}"#
        let prefs = try JSONDecoder().decode(UserPreferences.self, from: Data(old.utf8))
        XCTAssertEqual(prefs.wording, .automatic)
        XCTAssertEqual(prefs.appearance, .automatic)
        XCTAssertEqual(prefs.effectiveWording, .grownUps)
    }

    // MARK: Titles and links

    func testShortTitlesAndArticleLinks() {
        var p = place("liberty", ahead: 0, right: 0)
        p.name = "the Statue of Liberty National Monument"
        p.shortName = "Statue of Liberty"
        p.wikipediaTitle = "Statue of Liberty"
        XCTAssertEqual(p.displayTitle, "Statue of Liberty")
        XCTAssertEqual(p.articleURL?.absoluteString, "https://en.wikipedia.org/wiki/Statue_of_Liberty")
        p.shortName = nil
        XCTAssertEqual(p.displayTitle, "Statue of Liberty National Monument")
    }

    func testScreenTextKeepsEveryState() {
        let tidier = GeoTidier()
        _ = tidier.tidy("Paterson, New Jersey")
        XCTAssertEqual(tidier.tidy("Clifton, New Jersey", rememberStates: false, dropSpoken: false), "Clifton, New Jersey",
                       "on screen, the state stays")
        XCTAssertEqual(tidier.tidy("Newark, New Jersey"), "Newark", "spoken: said once per trip")
    }

    // MARK: Trip recap

    func testRecapToShare() {
        let recap = TripRecap(stories: ["Fort McHenry", "the Pentagon"], meters: 344_000, saved: ["Fort McHenry"])
        XCTAssertEqual(recap.distanceText(units: .imperial), "214 miles")
        XCTAssertEqual(recap.distanceText(units: .metric), "344 km")
        XCTAssertEqual(recap.shareText(units: .imperial), """
            Our road trip with Roadtrip Guide: 214 miles, 2 places.
            We passed: Fort McHenry, the Pentagon.
            Saved for later: Fort McHenry.
            """)
    }
}
