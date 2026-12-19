import XCTest
@testable import RoadtripCore

final class GeoTests: XCTestCase {
    let lexingtonGreen = Coordinate(latitude: 42.4494, longitude: -71.2306)
    let oldNorthBridge = Coordinate(latitude: 42.4688, longitude: -71.3511)

    func testDistanceLexingtonToConcord() {
        let d = Geo.distance(lexingtonGreen, oldNorthBridge)
        XCTAssertEqual(d, 10_120, accuracy: 100)
    }

    func testCardinalBearings() {
        let origin = Coordinate(latitude: 0, longitude: 0)
        XCTAssertEqual(Geo.bearing(from: origin, to: Coordinate(latitude: 1, longitude: 0)), 0, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(from: origin, to: Coordinate(latitude: 0, longitude: 1)), 90, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(from: origin, to: Coordinate(latitude: -1, longitude: 0)), 180, accuracy: 0.01)
        XCTAssertEqual(Geo.bearing(from: origin, to: Coordinate(latitude: 0, longitude: -1)), 270, accuracy: 0.01)
    }

    func testDestinationRoundTrip() {
        let p = Geo.destination(from: lexingtonGreen, bearing: 37, distance: 2_500)
        XCTAssertEqual(Geo.distance(lexingtonGreen, p), 2_500, accuracy: 1)
        XCTAssertEqual(Geo.bearing(from: lexingtonGreen, to: p), 37, accuracy: 0.1)
    }

    func testNormalize() {
        XCTAssertEqual(Geo.normalize360(-10), 350)
        XCTAssertEqual(Geo.normalize360(725), 5)
        XCTAssertEqual(Geo.normalize180(190), -170)
        XCTAssertEqual(Geo.normalize180(-190), 170)
    }

    func testRelationSides() {
        let car = Coordinate(latitude: 42, longitude: -71)
        let ahead = Geo.destination(from: car, bearing: 0, distance: 500)
        let right = Geo.destination(from: ahead, bearing: 90, distance: 200)
        let left = Geo.destination(from: ahead, bearing: 270, distance: 200)
        let behind = Geo.destination(from: car, bearing: 180, distance: 500)

        XCTAssertEqual(Geo.relation(from: car, to: ahead, direction: 0).side, .ahead)
        XCTAssertEqual(Geo.relation(from: car, to: right, direction: 0).side, .right)
        XCTAssertEqual(Geo.relation(from: car, to: left, direction: 0).side, .left)
        XCTAssertEqual(Geo.relation(from: car, to: behind, direction: 0).side, .behind)
        // Driving south flips left and right.
        XCTAssertEqual(Geo.relation(from: car, to: Geo.destination(from: car, bearing: 90, distance: 300),
                                    direction: 180).side, .left)
        XCTAssertEqual(Geo.relation(from: car, to: right, direction: nil).side, .around)

        let r = Geo.relation(from: car, to: right, direction: 0)
        XCTAssertEqual(r.alongTrack ?? 0, 500, accuracy: 5)
        XCTAssertEqual(r.crossTrack ?? 0, 200, accuracy: 5)
    }
}
