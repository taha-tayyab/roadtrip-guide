import Foundation

/// A GPS fix plus how the vehicle is moving.
public struct VehicleState: Sendable {
    public var coordinate: Coordinate
    /// Meters per second; negative when unknown.
    public var speed: Double
    /// GPS course over ground, degrees from true north; negative when unknown.
    public var course: Double
    /// Compass heading of the phone, degrees from true north.
    public var compassHeading: Double?
    public var timestamp: Date
    /// How far off the GPS course may be, in degrees; nil when unknown.
    public var courseAccuracy: Double?

    public init(coordinate: Coordinate, speed: Double, course: Double,
                compassHeading: Double? = nil, timestamp: Date = Date(), courseAccuracy: Double? = nil) {
        self.coordinate = coordinate
        self.speed = speed
        self.course = course
        self.compassHeading = compassHeading
        self.timestamp = timestamp
        self.courseAccuracy = courseAccuracy
    }

    /// Direction of travel. When moving, GPS course is the truth: a phone in a
    /// dash mount points wherever the mount points, so its compass says little
    /// about the car. When stopped or walking, fall back to the compass.
    public func travelDirection(minMovingSpeed: Double) -> Double? {
        if speed >= minMovingSpeed && course >= 0 { return course }
        return compassHeading
    }
}

public struct TriggerConfig: Sendable {
    /// Used only when no story length is given (see `TriggerEngine.next`).
    public var leadTimeSeconds: Double = 40
    public var minGapSeconds: Double = 120
    /// Below this speed (m/s, 5 mph) the vehicle counts as stopped and its course as unreliable.
    public var minMovingSpeed: Double = 2.24
    /// GPS courses less certain than this (degrees) aren't trusted for left and right.
    public var maxCourseError: Double = 25
    /// How long a good heading is kept after the car slows below 5 mph.
    public var headingMemorySeconds: Double = 600
    /// Within this angle of straight ahead, and this close to the line of travel, a place is "ahead".
    public var aheadAngle: Double = 20
    public var aheadMaxOffset: Double = 120
    /// When stopped, mention POIs within this radius.
    public var stationaryRadius: Double = 300
    /// Don't re-announce the same POI within this window. Unlimited by default: a place is
    /// told once per trip, including the drive home, until the trip is reset.
    public var repeatAfterSeconds: Double = .infinity
    /// Still announce a POI we're just passing (meters behind abeam).
    public var passedTolerance: Double = 30
    /// At most one Wikipedia town in this window, so a string of small places doesn't crowd out landmarks.
    public var townGapSeconds: Double = 600
    /// "What's around here?" reaches this far off the road…
    public var onDemandReach: Double = 2000
    /// …and this many seconds ahead.
    public var onDemandLeadSeconds: Double = 180
    /// "Next, in about N min", and preparing audio, look this far ahead. Five minutes is plenty to
    /// make a story's audio, and a straight-line guess further out than that is usually wrong.
    public var upcomingHorizonSeconds: Double = 300
    /// The curve the car is on is measured over this many seconds of GPS course.
    public var curveWindowSeconds: Double = 6
    /// Curves tighter than this (meters) are turns at a junction, not the road bending: they're
    /// ignored rather than extrapolated. Gentler than `maxCurveRadius` counts as straight.
    public var minCurveRadius: Double = 150
    public var maxCurveRadius: Double = 5000
    /// The curve is followed for at most this much turning (degrees); past it, a straight line.
    public var maxCurveTurn: Double = 90
    /// In dense areas (a city), Wikipedia places count only this close to the road, so a story
    /// is about something you can see rather than something three blocks over. Nil: no cap.
    public var wikipediaReachCap: Double?

    public init() {}
}

public struct Trigger: Sendable {
    public let poi: POI
    public let relation: Relation
    public let score: Double
}

/// Decides which point of interest, if any, to talk about right now.
///
/// A POI triggers when the vehicle will pass it within its lead time and it is within the
/// POI's reach of the line of travel. The lead time follows the story's length, so the name
/// is said before the place goes by and the story finishes as it passes.
public struct TriggerEngine: Sendable {
    public var config: TriggerConfig
    public private(set) var announced: [String: Date] = [:]
    public private(set) var lastNarrationAt: Date?
    /// When the last story finished playing. Gaps are measured from here.
    public private(set) var lastFinishedAt: Date?
    public private(set) var lastTownAt: Date?
    /// The last course we trusted, kept while the car is slow so sides stay right at a light.
    public private(set) var lastGoodCourse: (course: Double, at: Date)?
    /// Recent reliable courses, for measuring the curve the car is on.
    public private(set) var recentCourses: [(course: Double, at: Date)] = []

    public init(config: TriggerConfig = TriggerConfig()) {
        self.config = config
    }

    /// True when this fix's GPS course can be trusted for left and right.
    public func hasReliableCourse(_ state: VehicleState) -> Bool {
        state.speed >= config.minMovingSpeed && state.course >= 0
            && (state.courseAccuracy ?? 0) <= config.maxCourseError
    }

    /// Direction of travel for deciding sides: the GPS course when it's reliable, otherwise the
    /// last reliable one for a while. Never the compass: a phone in a mount points anywhere.
    public func direction(for state: VehicleState) -> Double? {
        if hasReliableCourse(state) { return state.course }
        if let good = lastGoodCourse, state.timestamp.timeIntervalSince(good.at) < config.headingMemorySeconds {
            return good.course
        }
        return nil
    }

    /// How sharply the car is turning, as 1/radius in meters (positive = bending right), or nil
    /// on a straight, at a junction turn, when slow, or when the course is unsure.
    public func curvature(for state: VehicleState) -> Double? {
        guard hasReliableCourse(state), recentCourses.count >= 3,
              let first = recentCourses.first, let last = recentCourses.last else { return nil }
        let seconds = last.at.timeIntervalSince(first.at)
        guard seconds >= config.curveWindowSeconds / 2 else { return nil }
        // A curve bends one way throughout; a wobble back and forth is GPS noise.
        var turn = 0.0
        for (a, b) in zip(recentCourses, recentCourses.dropFirst()) {
            let step = Geo.normalize180(b.course - a.course)
            if turn != 0, step * turn < 0, abs(step) > 2 { return nil }
            turn += step
        }
        let radiansPerSecond = turn * .pi / 180 / seconds
        guard radiansPerSecond != 0 else { return nil }
        let k = radiansPerSecond / state.speed
        let radius = 1 / abs(k)
        guard radius >= config.minCurveRadius, radius <= config.maxCurveRadius else { return nil }
        return k
    }

    /// How far a place reaches from the road, after the city cap.
    func reach(of poi: POI) -> Double {
        if poi.source == .wikipedia, let cap = config.wikipediaReachCap { return min(poi.reach, cap) }
        return poi.reach
    }

    /// Where a place is, with "ahead" for places nearly straight ahead on the line of travel.
    /// On a curve, "ahead" and the side are measured along the curve, not a straight line.
    public func relation(to poi: POI, from state: VehicleState) -> Relation {
        var rel = Geo.relation(from: state.coordinate, to: poi.coordinate, direction: direction(for: state))
        if let k = curvature(for: state), let x = rel.alongTrack, let y = rel.crossTrack,
           let curved = Self.alongCurve(x: x, y: y, curvature: k, maxTurn: config.maxCurveTurn) {
            rel = Relation(distance: rel.distance, relativeBearing: rel.relativeBearing,
                           alongTrack: curved.along, crossTrack: curved.cross,
                           side: Self.side(along: curved.along, cross: curved.cross))
        }
        if (rel.side == .left || rel.side == .right), let bearing = rel.relativeBearing, let cross = rel.crossTrack,
           abs(bearing) <= config.aheadAngle, abs(cross) <= config.aheadMaxOffset {
            rel = Relation(distance: rel.distance, relativeBearing: bearing, alongTrack: rel.alongTrack,
                           crossTrack: cross, side: .ahead)
        }
        return rel
    }

    /// A place's position measured along a circular path: meters along it, and meters right (+)
    /// or left (-) of it. `x`, `y` are straight-line ahead and right. Nil past `maxTurn` degrees.
    static func alongCurve(x: Double, y: Double, curvature k: Double, maxTurn: Double)
        -> (along: Double, cross: Double)? {
        let r = 1 / k                       // the curve's center is at (0, r): right when r > 0
        let dx = x, dy = y - r
        let angle = atan2(r * dx, -r * dy)  // turn from the car to the place, about the center
        guard abs(angle) <= maxTurn * .pi / 180 else { return nil }
        let along = angle * r
        let cross = (abs(r) - (dx * dx + dy * dy).squareRoot()) * (r > 0 ? 1 : -1)
        return (along, cross)
    }

    static func side(along: Double, cross: Double, roadHalfWidth: Double = 40) -> Side {
        if along < -roadHalfWidth && abs(cross) < abs(along) { return .behind }
        if abs(cross) <= roadHalfWidth { return along >= 0 ? .ahead : .behind }
        return cross > 0 ? .right : .left
    }

    /// Every POI that could be mentioned now, best first. Ignores the gap between narrations.
    /// `storySeconds` gives each story's length; without it, every story uses `config.leadTimeSeconds`.
    public func candidates(state: VehicleState, pois: [POI], preferences: UserPreferences,
                           storySeconds: ((POI) -> Double)? = nil) -> [Trigger] {
        candidates(state: state, pois: pois, preferences: preferences, storySeconds: storySeconds, wide: false)
    }

    /// `wide` is for "What's around here?": places further off the road and further ahead count too.
    func candidates(state: VehicleState, pois: [POI], preferences: UserPreferences,
                    storySeconds: ((POI) -> Double)?, wide: Bool) -> [Trigger] {
        let now = state.timestamp
        let moving = hasReliableCourse(state)

        let course = direction(for: state)
        var result: [Trigger] = []
        for base in pois {
            let poi = base.resolved(forCourse: course)
            guard preferences.allows(poi) else { continue }
            if let last = announced[poi.id], now.timeIntervalSince(last) < config.repeatAfterSeconds {
                continue
            }
            if poi.kind == .town && poi.source == .wikipedia {
                // Only towns with something to say, and not too many of them.
                guard poi.townFacts != nil else { continue }
                if let lastTown = lastTownAt, now.timeIntervalSince(lastTown) < config.townGapSeconds { continue }
            }
            let rel = relation(to: poi, from: state)

            if moving, let along = rel.alongTrack, let cross = rel.crossTrack {
                let reach = wide ? max(reach(of: poi), config.onDemandReach) : reach(of: poi)
                guard abs(cross) <= reach, along > -config.passedTolerance else { continue }
                let lead = wide ? config.onDemandLeadSeconds
                    : storySeconds.map { StoryLength.leadSeconds(storySeconds: $0(poi), timing: preferences.timing) }
                    ?? config.leadTimeSeconds
                guard along / state.speed <= lead else { continue }
            } else {
                let radius = wide ? max(reach(of: poi), config.onDemandReach)
                                  : min(reach(of: poi), config.stationaryRadius)
                guard rel.distance <= radius else { continue }
            }

            let themeMatches = Double(poi.themes.intersection(preferences.themes).count)
            let score = Double(poi.priority) * 10 + themeMatches * 3 - rel.distance / 250
            result.append(Trigger(poi: poi, relation: rel, score: score))
        }
        return result.sorted { $0.score > $1.score }
    }

    /// The POI to narrate now, or nil. Records it as announced.
    public mutating func next(state: VehicleState, pois: [POI], preferences: UserPreferences,
                              storySeconds: ((POI) -> Double)? = nil) -> Trigger? {
        observe(state)
        // The gap runs from the end of the last story, so a long story doesn't eat into it.
        let lastStory = [lastNarrationAt, lastFinishedAt].compactMap { $0 }.max()
        if let lastStory, state.timestamp.timeIntervalSince(lastStory) < config.minGapSeconds {
            return nil
        }
        guard let best = candidates(state: state, pois: pois, preferences: preferences,
                                    storySeconds: storySeconds).first else {
            return nil
        }
        record(best.poi, at: state.timestamp)
        return best
    }

    /// "What's around here?": the best place nearby right now, ignoring the wait between stories
    /// and reaching further than usual. Records it as announced. Nil if there's nothing to tell.
    public mutating func onDemand(state: VehicleState, pois: [POI], preferences: UserPreferences) -> Trigger? {
        observe(state)
        guard let best = candidates(state: state, pois: pois, preferences: preferences,
                                    storySeconds: nil, wide: true).first else { return nil }
        record(best.poi, at: state.timestamp)
        return best
    }

    /// The next place the car will reach that has a story waiting, and roughly how many seconds
    /// away it is, for "Next, in about 6 min". Nil when parked, unsure of direction, or nothing is ahead.
    public func upcoming(state: VehicleState, pois: [POI], preferences: UserPreferences)
        -> (poi: POI, seconds: Double)? {
        upcomingList(state: state, pois: pois, preferences: preferences, limit: 1).first
    }

    /// The next few places with stories waiting, soonest first, as told in this direction.
    /// Used to prepare their audio a few minutes before it's needed.
    public func upcomingList(state: VehicleState, pois: [POI], preferences: UserPreferences,
                             limit: Int = 3) -> [(poi: POI, seconds: Double)] {
        guard hasReliableCourse(state), state.speed > 0 else { return [] }
        let course = direction(for: state)
        var found: [(poi: POI, seconds: Double)] = []
        for base in pois {
            let poi = base.resolved(forCourse: course)
            guard preferences.allows(poi), announced[poi.id] == nil else { continue }
            if poi.kind == .town && poi.source == .wikipedia && poi.townFacts == nil { continue }
            let rel = relation(to: poi, from: state)
            guard let along = rel.alongTrack, let cross = rel.crossTrack,
                  abs(cross) <= reach(of: poi), along > 0 else { continue }
            let seconds = along / state.speed
            guard seconds <= config.upcomingHorizonSeconds else { continue }
            found.append((poi, seconds))
        }
        return Array(found.sorted { $0.seconds < $1.seconds }.prefix(limit))
    }

    /// How a place would be introduced from here, for preparing its audio before it triggers.
    public func previewTrigger(for poi: POI, state: VehicleState) -> Trigger {
        Trigger(poi: poi, relation: relation(to: poi, from: state), score: 0)
    }

    /// "in about 6 min", "in about a minute", or "coming up".
    public static func upcomingPhrase(seconds: Double) -> String {
        if seconds < 45 { return "coming up" }
        let minutes = Int((seconds / 60).rounded())
        return minutes <= 1 ? "in about a minute" : "in about \(minutes) min"
    }

    /// Remembers the latest reliable course. Call for every fix (next() does).
    public mutating func observe(_ state: VehicleState) {
        if hasReliableCourse(state) {
            lastGoodCourse = (state.course, state.timestamp)
            recentCourses.append((state.course, state.timestamp))
            recentCourses.removeAll { state.timestamp.timeIntervalSince($0.at) > config.curveWindowSeconds }
        } else {
            recentCourses.removeAll()
        }
    }

    /// Is this place still worth telling about right now? Nil if the car has passed it or turned
    /// away; otherwise where it is now. Use before playing a story that had to wait.
    public func recheck(_ poi: POI, state: VehicleState) -> Relation? {
        let rel = relation(to: poi, from: state)
        if hasReliableCourse(state), let along = rel.alongTrack, let cross = rel.crossTrack {
            guard abs(cross) <= reach(of: poi), along > -config.passedTolerance else { return nil }
        } else if rel.distance > reach(of: poi) {
            return nil
        }
        return rel
    }

    public mutating func record(_ poi: POI, at date: Date) {
        announced[poi.id] = date
        lastNarrationAt = date
        if poi.kind == .town { lastTownAt = date }
    }

    /// The story that started last has finished (or was skipped).
    public mutating func finished(at date: Date) {
        lastFinishedAt = date
    }

    /// Carry on a trip saved earlier (e.g. after the app restarts, or on the drive home).
    public mutating func restore(announced saved: [String: Date]) {
        announced = saved
    }

    public mutating func reset() {
        announced = [:]
        lastNarrationAt = nil
        lastFinishedAt = nil
        lastTownAt = nil
        lastGoodCourse = nil
    }
}
