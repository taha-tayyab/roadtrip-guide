import Foundation

/// Plays a recorded drive through the trigger engine in drive time (stories take as long as they
/// take, while the car keeps moving) and checks each story against what actually happened.
/// This is how the brief's targets are measured: names said before passing, and sides right.
public enum DriveReplay {
    public struct Story: Sendable {
        public var poiID: String
        public var name: String
        public var startedAt: Date
        /// When the place's name has been said: the end of the introduction.
        public var nameAt: Date
        public var endsAt: Date
        /// When the car was closest to the place, if it got there during the drive.
        public var passedAt: Date?
        public var saidSide: Side
        /// Which side the place was actually on when the car went by (nil when too close to call).
        public var actualSide: Side?
    }

    public struct Report: Sendable {
        public var stories: [Story]
        /// Share of stories, among places the car went past, whose name came before passing.
        public var namedBeforePassing: Double
        /// Share of "left"/"right" calls that matched the side the place was on when passed.
        public var sidesCorrect: Double
        public var repeats: Int
    }

    public static func run(states: [VehicleState], pois: [POI], preferences: UserPreferences,
                           timings: [String: ClipTiming] = [:], config: TriggerConfig = TriggerConfig()) -> Report {
        var engine = TriggerEngine(config: config)
        engine.config.minGapSeconds = preferences.frequency.minGapSeconds
        let composer = NarrationComposer(preferences: preferences)
        var stories: [Story] = []
        var busyUntil = Date.distantPast

        for state in states {
            engine.observe(state)
            guard state.timestamp >= busyUntil else { continue }
            guard let trigger = engine.next(state: state, pois: pois, preferences: preferences,
                                            storySeconds: { composer.estimatedSeconds(for: $0, timings: timings) })
            else { continue }
            let length = composer.estimatedSeconds(for: trigger.poi, timings: timings)
            let intro = trigger.poi.source == .curated && !timings.isEmpty
                ? StoryLength.recordedIntroSeconds
                : StoryLength.spokenSeconds(composer.introduction(for: trigger, kid: preferences.effectiveWording != .grownUps,
                                                                  visible: trigger.poi.isVisible(on: state.timestamp)),
                                            rate: preferences.speechRate)
            let start = state.timestamp
            busyUntil = start + length
            engine.finished(at: busyUntil)
            stories.append(Story(poiID: trigger.poi.id, name: trigger.poi.name, startedAt: start,
                                 nameAt: start + intro, endsAt: busyUntil, passedAt: nil,
                                 saidSide: trigger.relation.side, actualSide: nil))
        }

        // Where was each place when the car went closest to it?
        let byID = Dictionary(pois.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for i in stories.indices {
            guard let poi = byID[stories[i].poiID] else { continue }
            let after = states.filter { $0.timestamp >= stories[i].startedAt }
            guard let closest = after.min(by: { Geo.distance($0.coordinate, poi.coordinate) < Geo.distance($1.coordinate, poi.coordinate) }),
                  closest.timestamp < (after.last?.timestamp ?? closest.timestamp) else { continue }
            stories[i].passedAt = closest.timestamp
            if closest.course >= 0 {
                let rel = Geo.relation(from: closest.coordinate, to: poi.coordinate, direction: closest.course)
                if let cross = rel.crossTrack, abs(cross) > 40 { stories[i].actualSide = cross > 0 ? .right : .left }
            }
        }

        let passed = stories.filter { $0.passedAt != nil }
        let named = passed.filter { $0.nameAt <= $0.passedAt! }.count
        let sideCalls = stories.filter { ($0.saidSide == .left || $0.saidSide == .right) && $0.actualSide != nil }
        let rightCalls = sideCalls.filter { $0.saidSide == $0.actualSide }.count
        return Report(stories: stories,
                      namedBeforePassing: passed.isEmpty ? 1 : Double(named) / Double(passed.count),
                      sidesCorrect: sideCalls.isEmpty ? 1 : Double(rightCalls) / Double(sideCalls.count),
                      repeats: stories.count - Set(stories.map(\.poiID)).count)
    }
}
