import Foundation

public struct Coordinate: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Where a point of interest sits relative to the vehicle.
public enum Side: String, Codable, Sendable {
    case ahead, right, left, behind
    /// No reliable direction of travel (parked, walking slowly with no compass).
    case around
}

public struct Relation: Equatable, Sendable {
    /// Straight-line distance in meters.
    public var distance: Double
    /// Bearing to the POI relative to the direction of travel, -180...180 (positive = right).
    public var relativeBearing: Double?
    /// Meters ahead (+) or behind (-) along the direction of travel.
    public var alongTrack: Double?
    /// Meters to the right (+) or left (-) of the line of travel.
    public var crossTrack: Double?
    public var side: Side
}

public enum Geo {
    public static let earthRadius = 6_371_000.0

    static func rad(_ d: Double) -> Double { d * .pi / 180 }
    static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Great-circle distance in meters (haversine).
    public static func distance(_ a: Coordinate, _ b: Coordinate) -> Double {
        let dLat = rad(b.latitude - a.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let h = sin(dLat / 2) * sin(dLat / 2)
            + cos(rad(a.latitude)) * cos(rad(b.latitude)) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from `a` to `b`, degrees clockwise from true north (0..<360).
    public static func bearing(from a: Coordinate, to b: Coordinate) -> Double {
        let lat1 = rad(a.latitude), lat2 = rad(b.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return normalize360(deg(atan2(y, x)))
    }

    /// The point `distance` meters away from `a` along `bearing`.
    public static func destination(from a: Coordinate, bearing: Double, distance: Double) -> Coordinate {
        let angular = distance / earthRadius
        let theta = rad(bearing)
        let lat1 = rad(a.latitude), lon1 = rad(a.longitude)
        let lat2 = asin(sin(lat1) * cos(angular) + cos(lat1) * sin(angular) * cos(theta))
        let lon2 = lon1 + atan2(sin(theta) * sin(angular) * cos(lat1),
                                cos(angular) - sin(lat1) * sin(lat2))
        return Coordinate(latitude: deg(lat2), longitude: normalize180(deg(lon2)))
    }

    public static func normalize360(_ d: Double) -> Double {
        let r = d.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    public static func normalize180(_ d: Double) -> Double {
        let r = normalize360(d)
        return r > 180 ? r - 360 : r
    }

    /// Positions `target` relative to an observer at `origin` travelling along `direction`.
    /// Meters within `roadHalfWidth` of the line of travel count as "ahead"/"behind".
    public static func relation(from origin: Coordinate,
                                to target: Coordinate,
                                direction: Double?,
                                roadHalfWidth: Double = 40) -> Relation {
        let d = distance(origin, target)
        guard let direction else {
            return Relation(distance: d, relativeBearing: nil, alongTrack: nil, crossTrack: nil, side: .around)
        }
        let rel = normalize180(bearing(from: origin, to: target) - direction)
        let along = d * cos(rad(rel))
        let cross = d * sin(rad(rel))
        let side: Side
        if along < -roadHalfWidth && abs(cross) < abs(along) {
            side = .behind
        } else if abs(cross) <= roadHalfWidth {
            side = along >= 0 ? .ahead : .behind
        } else {
            side = cross > 0 ? .right : .left
        }
        return Relation(distance: d, relativeBearing: rel, alongTrack: along, crossTrack: cross, side: side)
    }
}
