import XCTest
@testable import RoadtripCore

/// Release step 4: one voice everywhere (A3), names said right (A4), wording that matches the
/// direction of travel (E8), and everything needed offline on the phone (E9).
final class OneVoiceTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    func curated() throws -> [POI] {
        try JSONDecoder().decode([POI].self, from: Data(contentsOf:
            Self.root.appendingPathComponent("RoadtripGuide/Resources/curated_pois.json")))
    }

    func timings() throws -> [String: ClipTiming] {
        try JSONDecoder().decode([String: ClipTiming].self, from: Data(contentsOf:
            Self.root.appendingPathComponent("docs/audio/timings.json")))
    }

    /// A car `metersBefore` short of `c`, heading `course`.
    func car(approaching c: Coordinate, course: Double, metersBefore: Double = 800, at seconds: Double = 0) -> VehicleState {
        VehicleState(coordinate: Geo.destination(from: c, bearing: course + 180, distance: metersBefore),
                     speed: 29, course: course, timestamp: t0 + seconds)
    }

    // MARK: E8 direction of travel

    func testStateLinesWelcomeYouToTheStateYouAreEntering() throws {
        let pois = try curated()
        let line = try XCTUnwrap(pois.first { $0.id == "pennsylvania-line" })
        var engine = TriggerEngine()
        let prefs = UserPreferences()

        let north = try XCTUnwrap(engine.next(state: car(approaching: line.coordinate, course: 40), pois: [line],
                                              preferences: prefs, storySeconds: { _ in 30 }))
        XCTAssertEqual(north.poi.id, "pennsylvania-line")
        XCTAssertEqual(north.poi.name, "Pennsylvania")

        // The drive home, two days later, at the same spot.
        engine.finished(at: t0 + 30)
        let south = try XCTUnwrap(engine.next(state: car(approaching: line.coordinate, course: 220, at: 172_800),
                                              pois: [line], preferences: prefs, storySeconds: { _ in 30 }))
        XCTAssertEqual(south.poi.id, "pennsylvania-line~southbound", "a separate story, so memory doesn't block it")
        XCTAssertEqual(south.poi.name, "Delaware")
        let n = NarrationComposer(preferences: prefs).compose(south, at: t0)
        XCTAssertTrue(n.text.hasPrefix("Coming up: Delaware. Delaware calls itself the First State"), n.text)
        XCTAssertEqual(n.clips, ["pennsylvania-line~southbound.a.x", "pennsylvania-line~southbound.a.body"])
    }

    func testEveryDirectionHasRecordings() throws {
        let timings = try timings()
        for poi in try curated() {
            for d in poi.directions ?? [] {
                let id = "\(poi.id)~\(d.label)"
                for clip in ["a.x", "k.x", "a.body", "k.body", "m.body"] where poi.kind == .crossing || poi.kind == .town {
                    XCTAssertNotNil(timings["\(id).\(clip)"], "\(id).\(clip) is not recorded")
                }
                // The other way, it's still the stop's own wording.
                let course = Geo.normalize360(d.heading + 180)
                XCTAssertEqual(poi.resolved(forCourse: course).id, poi.id)
                XCTAssertEqual(poi.resolved(forCourse: d.heading).id, id)
            }
        }
    }

    func testDirectionCanMoveTheTriggerPoint() {
        let spot = Coordinate(latitude: 42, longitude: -71)
        let moved = Geo.destination(from: spot, bearing: 0, distance: 5000)
        var poi = POI(id: "exit", name: "Exit 1", coordinate: spot, kind: .landmark, themes: [.history],
                      summary: "Northbound you see it here.", priority: 3)
        poi.directions = [DirectionalWording(label: "southbound", heading: 180, summary: "Southbound you see it later.",
                                             coordinate: moved)]
        let south = poi.resolved(forCourse: 175)
        XCTAssertEqual(south.coordinate, moved)
        XCTAssertEqual(south.summary, "Southbound you see it later.")
        XCTAssertNil(south.kidSummary)
        XCTAssertEqual(poi.resolved(forCourse: nil).id, "exit", "no direction yet: the stop's own wording")
    }

    // MARK: A4 names said correctly

    func testPronunciationsChangeOnlyWholeWords() {
        let list = Pronunciations(["Schuylkill": "Skookill", "Pepe": "Peppy", "Havre de Grace": "Havver de Grace",
                                   "Grace": "Gracie"])
        XCTAssertEqual(list.apply(to: "Crossing the Schuylkill River at Frank Pepe's."),
                       "Crossing the Skookill River at Frank Peppy's.")
        XCTAssertEqual(list.apply(to: "Havre de Grace sits here."), "Havver de Grace sits here.", "longest first")
        XCTAssertEqual(list.apply(to: "Pepperoni and Gracefully"), "Pepperoni and Gracefully", "never inside a word")
        let mine = list.merging(Pronunciations(["Pepe": "", "Bowie": "Booey"]))
        XCTAssertNil(mine.entries["Pepe"], "an empty value removes a bundled entry")
        XCTAssertEqual(mine.entries["Bowie"], "Booey")
    }

    func testBundledPronunciationsAreUsedInRecordings() throws {
        let list = try JSONDecoder().decode(Pronunciations.self, from: Data(contentsOf:
            Self.root.appendingPathComponent("RoadtripGuide/Resources/pronunciations.json")))
        XCTAssertEqual(list.entries["Schuylkill"], "Skookill")
        let manifest = try JSONDecoder().decode([String: String].self, from: Data(contentsOf:
            Self.root.appendingPathComponent("docs/audio/manifest.json")))
        let said = try XCTUnwrap(manifest["udvar-hazy.a.left"])
        XCTAssertTrue(said.contains("Oodvar Hahzee"), said)
        XCTAssertFalse(manifest.values.contains { $0.contains("Udvar-Hazy") }, "every clip uses the list")
    }

    // MARK: A3 one voice: audio prepared ahead for stories without a recording

    func wikiPlace(ahead: Double, right: Double) -> POI {
        let car = Coordinate(latitude: 42, longitude: -71)
        let along = Geo.destination(from: car, bearing: 0, distance: ahead)
        return POI(id: "wiki-1", name: "Old Mill", coordinate: Geo.destination(from: along, bearing: 90, distance: right),
                   kind: .landmark, themes: [.history],
                   summary: "The Old Mill ground corn for Paterson, New Jersey, from 1790. It still turns today.",
                   priority: 3, source: .wikipedia)
    }

    func testGeneratedStoriesHaveSegmentsWithoutTheDistance() throws {
        let place = wikiPlace(ahead: 900, right: 150)
        let state = VehicleState(coordinate: Coordinate(latitude: 42, longitude: -71), speed: 29, course: 0, timestamp: t0)
        let engine = TriggerEngine()
        let trigger = engine.previewTrigger(for: place, state: state)
        let n = NarrationComposer(preferences: UserPreferences()).compose(trigger, at: t0)
        XCTAssertNil(n.clips)
        XCTAssertTrue(n.text.hasPrefix("Nearby, off to your right, in about half a mile: Old Mill."), n.text)
        XCTAssertEqual(n.segments, ["Nearby, off to your right: Old Mill.",
                                    "The Old Mill ground corn for Paterson, New Jersey, from 1790. It still turns today."])
        XCTAssertEqual(n.kidVoice, false)
    }

    func testPreparingAheadMatchesWhatPlaysLater() throws {
        let place = wikiPlace(ahead: 6000, right: 150)
        let tidier = GeoTidier()
        let composer = NarrationComposer(preferences: UserPreferences(), tidier: tidier)
        let engine = TriggerEngine()
        let far = VehicleState(coordinate: Coordinate(latitude: 42, longitude: -71), speed: 29, course: 0, timestamp: t0)
        let ahead = composer.compose(engine.previewTrigger(for: place, state: far), at: t0, preview: true)
        XCTAssertTrue(tidier.spokenStates.isEmpty, "preparing audio doesn't count as saying the state")

        let near = VehicleState(coordinate: Geo.destination(from: far.coordinate, bearing: 0, distance: 5200),
                                speed: 29, course: 0, timestamp: t0 + 180)
        let played = composer.compose(engine.previewTrigger(for: place, state: near), at: t0 + 180)
        XCTAssertEqual(ahead.segments, played.segments, "same words, so the prepared audio is used")
        XCTAssertEqual(tidier.spokenStates, ["New Jersey"])

        // A second story in New Jersey drops the state, in both the preview and the real thing.
        let again = composer.compose(engine.previewTrigger(for: place, state: near), at: t0, preview: true)
        XCTAssertEqual(again.segments?.last, "The Old Mill ground corn for Paterson, from 1790. It still turns today.")
    }

    func testUpcomingListIsSoonestFirst() {
        let car = VehicleState(coordinate: Coordinate(latitude: 42, longitude: -71), speed: 29, course: 0, timestamp: t0)
        var far = wikiPlace(ahead: 9000, right: 100); far.id = "far"
        var near = wikiPlace(ahead: 2000, right: 100); near.id = "near"
        var mid = wikiPlace(ahead: 5000, right: -100); mid.id = "mid"
        let list = TriggerEngine().upcomingList(state: car, pois: [far, near, mid], preferences: UserPreferences(), limit: 2)
        XCTAssertEqual(list.map(\.poi.id), ["near", "mid"])
    }
}
