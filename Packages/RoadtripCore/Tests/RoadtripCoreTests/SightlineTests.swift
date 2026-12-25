import XCTest
@testable import RoadtripCore

/// Wikipedia places are told only when they could be seen from the road.
final class SightlineTests: XCTestCase {
    func sight(_ title: String, _ description: String?, _ kind: POIKind = .historicSite) -> (kind: POIKind, reach: Double)? {
        ContentClassifier.sightline(title: title, description: description, kind: kind)
    }

    func testBoatsAndIndoorThingsAreNeverTold() {
        XCTAssertNil(sight("Oliver's Gift (log canoe)", "Historic log canoe"))
        XCTAssertNil(sight("Edna E. Lockwood", "Skipjack in Maryland"))
        XCTAssertNil(sight("USS Constellation", "Sloop-of-war museum ship"))
    }

    func testCreeksOnlyWhenYouCrossThem() throws {
        let creek = try XCTUnwrap(sight("Weems Creek", "Tributary of the Severn River in Maryland", .natural))
        XCTAssertEqual(creek.kind, .crossing)
        XCTAssertEqual(creek.reach, 80)
        XCTAssertEqual(try XCTUnwrap(sight("Rock Creek", nil, .natural)).reach, 80)
        let river = try XCTUnwrap(sight("Severn River (Maryland)", "River in Maryland, United States", .natural))
        XCTAssertEqual(river.kind, .crossing)
        XCTAssertEqual(river.reach, 150)
        // Walden Pond is a lake, whatever its name says.
        XCTAssertEqual(try XCTUnwrap(sight("Walden Pond", "lake in Concord, Massachusetts", .natural)).reach, 400)
    }

    func testTallThingsCountFromFurther() throws {
        XCTAssertEqual(try XCTUnwrap(sight("Sugarloaf Mountain (Maryland)", "Mountain in Frederick County, Maryland", .natural)).reach, 4000)
        XCTAssertEqual(try XCTUnwrap(sight("Thomas Point Shoal Light", "Lighthouse in Maryland", .landmark)).reach, 1500)
    }

    func testBuildingsOnlyBesideTheRoad() throws {
        XCTAssertEqual(try XCTUnwrap(sight("Hammond–Harwood House", "Historic house in Annapolis, Maryland")).reach, 200)
        // Names that only look like water or mountains.
        XCTAssertEqual(try XCTUnwrap(sight("Mount Vernon", "Plantation and house of George Washington")).reach, 200)
        XCTAssertEqual(try XCTUnwrap(sight("Bull Run Battlefield", "Civil War battlefield in Virginia")).reach, 200)
        XCTAssertEqual(try XCTUnwrap(sight("Riverside Inn", "Historic inn on the Severn River")).reach, 200)
        // Towns keep their reach: you drive into them.
        XCTAssertEqual(try XCTUnwrap(sight("Crownsville", "Census-designated place in Maryland", .town)).reach, POIKind.town.defaultReach)
    }
}
