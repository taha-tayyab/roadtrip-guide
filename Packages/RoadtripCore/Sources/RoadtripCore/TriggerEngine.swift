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

    public init(coordinate: Coordinate, speed: Double, course: Double,
                compassHeading: Double? = nil, timestamp: Date = Date()) {
        self.coordinate = coordinate
        self.speed = speed
        self.course = course
        self.compassHeading = compassHeading
        self.timestamp = timestamp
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
    public var leadTimeSeconds: Double = 40
    public var minGapSeconds: Double = 120
    /// Below this speed (m/s, ~9 km/h) we treat the vehicle as stopped.
    public var minMovingSpeed: Double = 2.5
    /// When stopped, mention POIs within this radius.
    public var stationaryRadius: Double = 300
    /// Don't re-announce the same POI within this window. Unlimited by default: a place is
    /// told once per trip, including the drive home, until the trip is reset.
    public var repeatAfterSeconds: Double = .infinity
    /// Still announce a POI we're just passing (meters behind abeam).
    public var passedTolerance: Double = 30
    /// At most one Wikipedia town in this window, so a string of small places doesn't crowd out landmarks.
    public var townGapSeconds: Double = 600

    public init() {}
}

public struct Trigger: Sendable {
    public let poi: POI
    public let relation: Relation
    public let score: Double
}

/// Decides which point of interest, if any, to talk about right now.
///
/// A POI triggers when the vehicle will pass it within `leadTimeSeconds`
/// and it is within the POI's reach of the line of travel. Picking the time to
/// pass rather than a fixed radius means the warning comes earlier on the
/// highway and later in town.
public struct TriggerEngine: Sendable {
    public var config: TriggerConfig
    public private(set) var announced: [String: Date] = [:]
    public private(set) var lastNarrationAt: Date?
    public private(set) var lastTownAt: Date?

    public init(config: TriggerConfig = TriggerConfig()) {
        self.config = config
    }

    /// Every POI that could be mentioned now, best first. Ignores the gap between narrations.
    public func candidates(state: VehicleState, pois: [POI], preferences: UserPreferences) -> [Trigger] {
        let now = state.timestamp
        let direction = state.travelDirection(minMovingSpeed: config.minMovingSpeed)
        let moving = state.speed >= config.minMovingSpeed && direction != nil

        var result: [Trigger] = []
        for poi in pois where preferences.allows(poi) {
            if let last = announced[poi.id], now.timeIntervalSince(last) < config.repeatAfterSeconds {
                continue
            }
            if poi.kind == .town && poi.source == .wikipedia {
                // Only towns with something to say, and not too many of them.
                guard poi.townFacts != nil else { continue }
                if let lastTown = lastTownAt, now.timeIntervalSince(lastTown) < config.townGapSeconds { continue }
            }
            let rel = Geo.relation(from: state.coordinate, to: poi.coordinate, direction: direction)

            if moving, let along = rel.alongTrack, let cross = rel.crossTrack {
                guard abs(cross) <= poi.reach, along > -config.passedTolerance else { continue }
                let secondsToAbeam = along / state.speed
                guard secondsToAbeam <= config.leadTimeSeconds else { continue }
            } else {
                guard rel.distance <= min(poi.reach, config.stationaryRadius) else { continue }
            }

            let themeMatches = Double(poi.themes.intersection(preferences.themes).count)
            let score = Double(poi.priority) * 10 + themeMatches * 3 - rel.distance / 250
            result.append(Trigger(poi: poi, relation: rel, score: score))
        }
        return result.sorted { $0.score > $1.score }
    }

    /// The POI to narrate now, or nil. Records it as announced.
    public mutating func next(state: VehicleState, pois: [POI], preferences: UserPreferences) -> Trigger? {
        if let last = lastNarrationAt, state.timestamp.timeIntervalSince(last) < config.minGapSeconds {
            return nil
        }
        guard let best = candidates(state: state, pois: pois, preferences: preferences).first else {
            return nil
        }
        record(best.poi, at: state.timestamp)
        return best
    }

    public mutating func record(_ poi: POI, at date: Date) {
        announced[poi.id] = date
        lastNarrationAt = date
        if poi.kind == .town { lastTownAt = date }
    }

    /// Carry on a trip saved earlier (e.g. after the app restarts, or on the drive home).
    public mutating func restore(announced saved: [String: Date]) {
        announced = saved
    }

    public mutating func reset() {
        announced = [:]
        lastNarrationAt = nil
        lastTownAt = nil
    }
}
