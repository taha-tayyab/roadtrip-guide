import XCTest
@testable import RoadtripCore

final class ContentTests: XCTestCase {
    func testSpokenDistances() {
        XCTAssertEqual(NarrationComposer.spokenDistance(90, units: .imperial), "300 feet")
        XCTAssertEqual(NarrationComposer.spokenDistance(400, units: .imperial), "a quarter mile")
        XCTAssertEqual(NarrationComposer.spokenDistance(800, units: .imperial), "half a mile")
        XCTAssertEqual(NarrationComposer.spokenDistance(1_600, units: .imperial), "a mile")
        XCTAssertEqual(NarrationComposer.spokenDistance(4_000, units: .imperial), "2.5 miles")
        XCTAssertEqual(NarrationComposer.spokenDistance(320, units: .metric), "300 meters")
        XCTAssertEqual(NarrationComposer.spokenDistance(3_000, units: .metric), "3 kilometers")
    }

    func testComposerPicksScriptByAge() {
        let poi = POI(id: "x", name: "Old North Bridge",
                      coordinate: Coordinate(latitude: 0, longitude: 0), kind: .landmark, themes: [.history],
                      summary: "On April 19, 1775, militia fired on British troops here. Many details follow.",
                      kidSummary: "This little bridge is famous!", visibility: .yes)
        let relation = Relation(distance: 500, relativeBearing: 30, alongTrack: 450, crossTrack: 200, side: .right)
        let trigger = Trigger(poi: poi, relation: relation, score: 1)

        var prefs = UserPreferences()
        let adult = NarrationComposer(preferences: prefs).compose(trigger)
        XCTAssertEqual(adult.text, "Coming up on your right, in about a quarter mile: Old North Bridge. "
                       + "On April 19, 1775, militia fired on British troops here. Many details follow.")

        prefs.ageBand = .kids
        let kid = NarrationComposer(preferences: prefs).compose(trigger)
        XCTAssertEqual(kid.text, "Look out the right window! That's Old North Bridge. This little bridge is famous!")
    }

    func testCrossingsAnnounceWithoutSide() {
        let river = POI(id: "r", name: "the Susquehanna River", coordinate: Coordinate(latitude: 0, longitude: 0),
                        kind: .crossing, themes: [.nature], summary: "A long river. It is very long indeed.")
        let relation = Relation(distance: 600, relativeBearing: 20, alongTrack: 560, crossTrack: 200, side: .right)
        var prefs = UserPreferences()
        let adult = NarrationComposer(preferences: prefs).compose(Trigger(poi: river, relation: relation, score: 1))
        XCTAssertTrue(adult.text.hasPrefix("Coming up: the Susquehanna River."))
        prefs.ageBand = .littleKids
        let kid = NarrationComposer(preferences: prefs).compose(Trigger(poi: river, relation: relation, score: 1))
        XCTAssertTrue(kid.text.hasPrefix("Here comes the Susquehanna River!"))
    }

    func testFirstSentenceSkipsAbbreviations() {
        XCTAssertEqual(ContentClassifier.firstSentence(of: "Mt. Washington is the highest peak in the Northeast. It is windy."),
                       "Mt. Washington is the highest peak in the Northeast.")
    }

    func testClassifier() {
        let themes = ContentClassifier.themes(title: "Fort Ticonderoga", description: "18th-century fort in New York",
                                              extract: "A large star fort built during the French and Indian War on Lake Champlain.")
        XCTAssertTrue(themes.contains(.military))
        XCTAssertTrue(themes.contains(.nature))
        XCTAssertFalse(themes.contains(.music))
        XCTAssertFalse(ContentClassifier.matchesAny(["war"], in: "Walk toward Warren"), "whole words only")

        XCTAssertEqual(ContentClassifier.minimumAge(for: "A quiet pond with ducks."), 0)
        XCTAssertEqual(ContentClassifier.minimumAge(for: "Eight militiamen were killed."), 8)
        XCTAssertEqual(ContentClassifier.minimumAge(for: "Site of the 1890 massacre."), 13)

        XCTAssertFalse(ContentClassifier.isWorthNarrating(title: "Lincoln High School", description: "public school in Massachusetts"))
        XCTAssertFalse(ContentClassifier.isWorthNarrating(title: "Massachusetts Route 2A", description: nil))
        XCTAssertEqual(ContentClassifier.kind(description: "town in Middlesex County, Massachusetts", themes: [.history]), .town)
    }

    func testWikipediaParsing() throws {
        let json = """
        {"batchcomplete":true,"query":{"pages":[
          {"pageid":123,"title":"Walden Pond","description":"lake in Concord, Massachusetts",
           "extract":"Walden Pond is a lake in Concord, Massachusetts. Henry David Thoreau lived on its shore.",
           "fullurl":"https://en.wikipedia.org/wiki/Walden_Pond","coordinates":[{"lat":42.439,"lon":-71.3381}]},
          {"pageid":456,"title":"Concord-Carlisle High School","description":"public high school",
           "extract":"Concord-Carlisle High School is a public high school serving two towns.",
           "coordinates":[{"lat":42.45,"lon":-71.36}]},
          {"pageid":789,"title":"No Coordinates","extract":"This page has an extract but no coordinates at all."}
        ]}}
        """
        let pois = try WikipediaGeoSearch.pois(from: Data(json.utf8))
        XCTAssertEqual(pois.map(\.id), ["wiki-123"])
        XCTAssertEqual(pois.first?.kind, .natural)
        XCTAssertEqual(pois.first?.source, .wikipedia)
    }

    func testCuratedJSONDecodes() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RoadtripGuide/Resources/curated_pois.json")
        let pois = try JSONDecoder().decode([POI].self, from: Data(contentsOf: url))
        XCTAssertFalse(pois.isEmpty)
        XCTAssertEqual(Set(pois.map(\.id)).count, pois.count, "ids must be unique")
    }
}
