import Foundation

/// Is the car moving, slowing, or parked? The screen shows more only when it's safe to read.
/// Moving means above 5 mph. Parked means stopped for 60 seconds, so a red light never
/// opens up detailed content.
public struct MotionTracker: Sendable {
    public enum Motion: Equatable, Sendable { case moving, stopped, parked }

    public var movingSpeed: Double = 2.24
    public var parkedAfter: TimeInterval = 60
    public private(set) var stoppedSince: Date?
    public private(set) var motion: Motion = .parked

    public init() {}

    public mutating func update(_ state: VehicleState) -> Motion {
        if state.speed >= movingSpeed {
            stoppedSince = nil
            motion = .moving
        } else {
            let since = stoppedSince ?? state.timestamp
            stoppedSince = since
            motion = state.timestamp.timeIntervalSince(since) >= parkedAfter ? .parked : .stopped
        }
        return motion
    }

    /// How long the car has been stopped, if it is.
    public func stoppedFor(at date: Date) -> TimeInterval {
        stoppedSince.map { date.timeIntervalSince($0) } ?? 0
    }
}

/// Sunrise and sunset, for switching the screen between light and dark (NOAA's simplified formula,
/// accurate to a couple of minutes, which is plenty for a windshield).
public enum SolarTimes {
    /// Sunrise and sunset on the day containing `date` at this place. Nil in polar day or night.
    public static func sunriseSunset(on date: Date, at c: Coordinate) -> (sunrise: Date, sunset: Date)? {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        // The local solar day: shift by longitude so the "day" is the one people at `c` are in.
        let localSolarTime = date.addingTimeInterval(c.longitude / 15 * 3600)
        let dayStart = utc.startOfDay(for: localSolarTime)
        let dayOfYear = Double(utc.ordinality(of: .day, in: .year, for: dayStart) ?? 1)

        let gamma = 2 * Double.pi / 365 * (dayOfYear - 1)
        let eqTime = 229.18 * (0.000075 + 0.001868 * cos(gamma) - 0.032077 * sin(gamma)
                               - 0.014615 * cos(2 * gamma) - 0.040849 * sin(2 * gamma))
        let decl = 0.006918 - 0.399912 * cos(gamma) + 0.070257 * sin(gamma) - 0.006758 * cos(2 * gamma)
            + 0.000907 * sin(2 * gamma) - 0.002697 * cos(3 * gamma) + 0.00148 * sin(3 * gamma)
        let lat = c.latitude * .pi / 180
        let zenith = 90.833 * Double.pi / 180
        let cosHA = cos(zenith) / (cos(lat) * cos(decl)) - tan(lat) * tan(decl)
        guard (-1...1).contains(cosHA) else { return nil }
        let ha = acos(cosHA) * 180 / .pi
        let sunriseMinutes = 720 - 4 * (c.longitude + ha) - eqTime
        let sunsetMinutes = 720 - 4 * (c.longitude - ha) - eqTime
        return (dayStart.addingTimeInterval(sunriseMinutes * 60), dayStart.addingTimeInterval(sunsetMinutes * 60))
    }

    /// True between sunrise and sunset. Unknown (polar) days count as daytime in summer.
    public static func isDaytime(at date: Date, at c: Coordinate) -> Bool {
        guard let t = sunriseSunset(on: date, at: c) else {
            let month = Calendar(identifier: .gregorian).component(.month, from: date)
            return (c.latitude >= 0) == (4...9).contains(month)
        }
        return date >= t.sunrise && date < t.sunset
    }
}

/// What the trip added up to, for the end-of-trip screen and sharing.
public struct TripRecap: Equatable, Sendable {
    public var stories: [String]
    public var meters: Double
    public var saved: [String]

    public init(stories: [String], meters: Double, saved: [String]) {
        self.stories = stories
        self.meters = meters
        self.saved = saved
    }

    public func distanceText(units: DistanceUnits) -> String {
        switch units {
        case .imperial: return "\(Int((meters / 1609.344).rounded())) miles"
        case .metric: return "\(Int((meters / 1000).rounded())) km"
        }
    }

    /// Plain text to share: "Our road trip: 214 miles, 12 places. We passed: …"
    public func shareText(units: DistanceUnits) -> String {
        var lines = ["Our road trip with Roadtrip Guide: \(distanceText(units: units)), \(stories.count) places."]
        if !stories.isEmpty { lines.append("We passed: " + stories.joined(separator: ", ") + ".") }
        if !saved.isEmpty { lines.append("Saved for later: " + saved.joined(separator: ", ") + ".") }
        return lines.joined(separator: "\n")
    }
}
