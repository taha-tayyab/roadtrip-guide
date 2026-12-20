import XCTest
@testable import RoadtripCore

final class TownFactsTests: XCTestCase {
    let now = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 20).date!

    let burkeSummary = "Burke is a census-designated place (CDP) in Fairfax County, Virginia, United States. The population was 42,312 at the 2020 census."
    let burkeFull = "Burke is a census-designated place (CDP) in Fairfax County, Virginia, United States. The population was 42,312 at the 2020 census. Geography Burke is located in central Fairfax County. It has a total area of 8.2 square miles."
    let cliftonSummary = "Clifton is a town in Fairfax County, Virginia, United States. The population was 282 at the 2010 census."
    let cliftonFull = "Clifton is a town in Fairfax County, Virginia, United States. The population was 282 at the 2010 census. History The town was established in 1869 along the Orange and Alexandria Railroad. It was named for the Clifton estate of local landowner Harrison Clifton. The town was incorporated in 1902. Clifton has been used as a filming location for several movies."
    let havreSummary = "Havre de Grace is a city in Harford County, Maryland, United States. The population was 14,807 at the 2020 census."
    let havreFull = "Havre de Grace is a city in Harford County, Maryland, United States. The population was 14,807 at the 2020 census. History The town was laid out in 1782 and incorporated in 1785. During the War of 1812, the British attacked and burned much of the town in 1813. Havre de Grace was considered as a possible site for the national capital."

    func testBoilerplateOnlyTownIsSkipped() {
        XCTAssertNil(TownFacts.extract(summary: burkeSummary, fullText: burkeFull, now: now))
    }

    func testFactsFromFullArticle() throws {
        let facts = try XCTUnwrap(TownFacts.extract(summary: cliftonSummary, fullText: cliftonFull, now: now))
        XCTAssertEqual(facts.adult, "It was established in 1869. It's named after the Clifton estate of local landowner Harrison Clifton. "
                       + "About 300 people live here. Clifton has been used as a filming location for several movies.")
        XCTAssertEqual(facts.kid, "It started in 1869, about 160 years ago! It's named after the Clifton estate of local landowner Harrison Clifton.")
    }

    func testPrefersStrongFactsAndRoundsPopulation() throws {
        let facts = try XCTUnwrap(TownFacts.extract(summary: havreSummary, fullText: havreFull, now: now))
        XCTAssertEqual(facts.adult, "It was laid out in 1782. About 15,000 people live here. "
                       + "During the War of 1812, the British attacked and burned much of the town in 1813.")
        XCTAssertEqual(facts.kid, "It started in 1782, about 240 years ago! About 15,000 people live here.")
        XCTAssertEqual(TownFacts.grouped(1_234_567), "1,234,567")
        XCTAssertEqual(TownFacts.roundedPopulation(282), 300)
    }

    func testStatesSaidOnce() {
        let tidier = GeoTidier()
        XCTAssertEqual(tidier.tidy("Leesburg is in Loudoun County, Virginia, United States."), "Leesburg is in Loudoun County, Virginia.")
        XCTAssertEqual(tidier.tidy("Ashburn is in Loudoun County, Virginia, United States."), "Ashburn is in Loudoun County.")
        XCTAssertEqual(tidier.tidy("Wheeling is in Ohio County, West Virginia."), "Wheeling is in Ohio County, West Virginia.",
                       "West Virginia is not Virginia")
        XCTAssertEqual(tidier.tidy("Burke (CDP) is nearby."), "Burke is nearby.")
        tidier.reset()
        XCTAssertEqual(tidier.tidy("Vienna is in Fairfax County, Virginia."), "Vienna is in Fairfax County, Virginia.")
    }

    func testWikipediaTownsDropStateAndKeepPageID() throws {
        let json = """
        {"query":{"pages":[
          {"pageid":42,"title":"Clifton, Virginia","extract":"\(cliftonSummary)","coordinates":[{"lat":38.78,"lon":-77.39}]},
          {"pageid":43,"title":"Somewhere","extract":"Somewhere is an unincorporated community in Fauquier County, Virginia, along an old road.","coordinates":[{"lat":38.7,"lon":-77.8}]}
        ]}}
        """
        let pois = try WikipediaGeoSearch.pois(from: Data(json.utf8))
        XCTAssertEqual(pois.first?.name, "Clifton")
        XCTAssertEqual(pois.first?.kind, .town)
        XCTAssertEqual(pois.first?.pageID, 42)
        XCTAssertEqual(pois.last?.kind, .town, "detected from the first sentence when there's no description")
    }

    func testEngineNeedsFactsAndSpacesTowns() {
        let car = Coordinate(latitude: 42, longitude: -71)
        func town(_ id: String, ahead: Double, facts: TownFacts?) -> POI {
            POI(id: id, name: id, coordinate: Geo.destination(from: car, bearing: 0, distance: ahead), kind: .town,
                themes: [.history], summary: "A place with a long enough description here.", priority: 2,
                source: .wikipedia, townFacts: facts)
        }
        let facts = TownFacts(adult: "It was founded in 1700.", kid: "It started in 1700!")
        var prefs = UserPreferences(); prefs.frequency = .chatty
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var engine = TriggerEngine()

        let state = VehicleState(coordinate: car, speed: 20, course: 0, timestamp: t0)
        XCTAssertNil(engine.next(state: state, pois: [town("bare", ahead: 300, facts: nil)], preferences: prefs))
        XCTAssertEqual(engine.next(state: state, pois: [town("a", ahead: 300, facts: facts)], preferences: prefs)?.poi.id, "a")
        // Five minutes later: past the 45 s story gap but inside the 10 minute town gap.
        let later = VehicleState(coordinate: car, speed: 20, course: 0, timestamp: t0 + 300)
        XCTAssertNil(engine.next(state: later, pois: [town("b", ahead: 300, facts: facts)], preferences: prefs))
        let muchLater = VehicleState(coordinate: car, speed: 20, course: 0, timestamp: t0 + 700)
        XCTAssertEqual(engine.next(state: muchLater, pois: [town("b", ahead: 300, facts: facts)], preferences: prefs)?.poi.id, "b")
    }

    func testComposerUsesFactsAndTidies() {
        let poi = POI(id: "c", name: "Clifton", coordinate: Coordinate(latitude: 0, longitude: 0), kind: .town,
                      themes: [.history], summary: cliftonSummary, priority: 2, source: .wikipedia,
                      townFacts: TownFacts(adult: "It was established in 1869.", kid: "It started in 1869!"))
        let trigger = Trigger(poi: poi, relation: Relation(distance: 500, relativeBearing: 0, alongTrack: 500, crossTrack: 0, side: .ahead), score: 1)
        var prefs = UserPreferences()
        XCTAssertEqual(NarrationComposer(preferences: prefs).compose(trigger).text, "Coming up: Clifton. It was established in 1869.")
        prefs.ageBand = .kids
        XCTAssertEqual(NarrationComposer(preferences: prefs).compose(trigger).text, "We're coming into Clifton! It started in 1869!")
    }
}
