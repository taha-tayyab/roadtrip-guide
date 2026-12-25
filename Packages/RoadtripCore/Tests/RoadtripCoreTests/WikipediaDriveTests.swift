import XCTest
@testable import RoadtripCore

/// Real Wikipedia results (saved December 2026) for Cupertino, where Xcode's Freeway Drive runs.
/// Guards the whole path from an API response to a spoken story.
final class WikipediaDriveTests: XCTestCase {
    func fixturePOIs() throws -> [POI] {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        var pois: [String: POI] = [:]
        for name in ["cupertino-homestead", "cupertino-deanza", "cupertino-east"] {
            let found = try WikipediaGeoSearch.pois(from: Data(contentsOf: dir.appendingPathComponent("\(name).json")))
            XCTAssertGreaterThan(found.count, 8, name)
            for p in found { pois[p.id] = p }
        }
        return Array(pois.values)
    }

    func testDrivingEastOnHomesteadTellsStories() throws {
        let pois = try fixturePOIs()
        let start = Coordinate(latitude: 37.3375, longitude: -122.0650)
        let end = Coordinate(latitude: 37.3375, longitude: -121.9950)
        let course = Geo.bearing(from: start, to: end), speed = 34.4   // 77 mph
        var engine = TriggerEngine()
        let prefs = UserPreferences()   // Balanced, adults
        var told: [Narration] = []
        var t = 0.0
        while t * speed < Geo.distance(start, end) {
            let state = VehicleState(coordinate: Geo.destination(from: start, bearing: course, distance: t * speed),
                                     speed: speed, course: course, timestamp: Date(timeIntervalSince1970: t))
            if let trigger = engine.next(state: state, pois: pois, preferences: prefs) {
                told.append(NarrationComposer(preferences: prefs).compose(trigger, at: state.timestamp))
            }
            t += 1
        }
        // Only places close enough to see count now, so a straight line through Cupertino hears
        // one or two, not every article within a mile.
        XCTAssertGreaterThanOrEqual(told.count, 1, told.map(\.title).joined(separator: ", "))
        for story in told {
            XCTAssertTrue(story.text.hasPrefix("Nearby"), "Wikipedia places are never pointed at: \(story.text)")
            XCTAssertNil(story.clips)
        }
    }
}
