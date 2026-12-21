import XCTest
@testable import RoadtripCore

/// The brief's release targets, measured by replaying drives in drive time.
final class DriveReplayTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    func load() throws -> (pois: [POI], timings: [String: ClipTiming]) {
        let pois = try JSONDecoder().decode([POI].self, from: Data(contentsOf: Self.repo
            .appendingPathComponent("RoadtripGuide/Resources/curated_pois.json")))
        let timings = try JSONDecoder().decode([String: ClipTiming].self, from: Data(contentsOf: Self.repo
            .appendingPathComponent("docs/audio/timings.json")))
        return (pois, timings)
    }

    func route(_ points: [(Double, Double)], mph: Double, start: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> [VehicleState] {
        var track: [TrackPoint] = []
        var t = start
        for (i, p) in points.enumerated() {
            let c = Coordinate(latitude: p.0, longitude: p.1)
            if i > 0 {
                let prev = track.last!.coordinate
                t = t + Geo.distance(prev, c) / (mph * 0.44704)
            }
            track.append(TrackPoint(coordinate: c, time: t))
        }
        return GPX.states(from: GPX.densify(track, maxGap: 1))
    }

    func report(_ name: String, _ states: [VehicleState], age: AgeBand = .adults, frequency: NarrationFrequency = .chatty) throws -> DriveReplay.Report {
        let (pois, timings) = try load()
        var prefs = UserPreferences()
        prefs.ageBand = age
        prefs.frequency = frequency
        let report = DriveReplay.run(states: states, pois: pois, preferences: prefs, timings: timings)
        print("\(name) [\(age), \(frequency)]: \(report.stories.count) stories, named before passing \(Int(report.namedBeforePassing * 100))%, sides right \(Int(report.sidesCorrect * 100))%")
        for s in report.stories {
            let early = s.passedAt.map { Int($0.timeIntervalSince(s.nameAt)) }
            print("   \(s.name): said \(s.saidSide), was \(s.actualSide.map { "\($0)" } ?? "-"), name \(early.map { "\($0) s before passing" } ?? "(not passed)")")
        }
        return report
    }

    /// Baltimore up I-95 to the Delaware line: the web app's test drive.
    let i95: [(Double, Double)] = [(39.235, -76.684), (39.270, -76.627), (39.262, -76.580), (39.300, -76.530),
                                   (39.400, -76.400), (39.530, -76.180), (39.580, -76.0855), (39.620, -75.880),
                                   (39.6387, -75.7887), (39.680, -75.650)]

    func testI95MeetsTheTargets() throws {
        for age in [AgeBand.adults, .littleKids] {
            for mph in [55.0, 70.0] {
                let r = try report("I-95 at \(Int(mph)) mph", route(i95, mph: mph), age: age)
                XCTAssertGreaterThanOrEqual(r.stories.count, 4)
                XCTAssertGreaterThanOrEqual(r.namedBeforePassing, 0.9)
                XCTAssertGreaterThanOrEqual(r.sidesCorrect, 0.98)
                XCTAssertEqual(r.repeats, 0)
            }
        }
    }

    func testLexingtonOutAndBackHasNoRepeats() throws {
        let text = try String(contentsOf: Self.repo.appendingPathComponent("RoadtripGuide/Simulation/LexingtonToConcord.gpx"),
                              encoding: .utf8)
        let out = GPX.densify(GPX.parse(text))
        // The drive home the next day, retracing the route.
        let back = out.reversed().enumerated().map { i, p in
            TrackPoint(coordinate: p.coordinate, time: out.last!.time.addingTimeInterval(86_400 + Double(i) * 2))
        }
        let r = try report("Lexington and back", GPX.states(from: out + back))
        XCTAssertEqual(r.repeats, 0)
        XCTAssertGreaterThanOrEqual(r.namedBeforePassing, 0.9)
        XCTAssertGreaterThanOrEqual(r.sidesCorrect, 0.98)
    }

    /// Point DRIVE_GPX at a recorded drive (Trip log › Recorded drives › Share) to measure it:
    ///   DRIVE_GPX=/path/to/drive.gpx swift test --filter DriveReplayTests/testRecordedDrive
    func testRecordedDrive() throws {
        guard let path = ProcessInfo.processInfo.environment["DRIVE_GPX"] else { throw XCTSkip("set DRIVE_GPX to measure a drive") }
        let states = GPX.states(from: GPX.parse(try String(contentsOfFile: path, encoding: .utf8)))
        for age in [AgeBand.adults, .littleKids] { _ = try report(path, states, age: age, frequency: .balanced) }
    }
}
