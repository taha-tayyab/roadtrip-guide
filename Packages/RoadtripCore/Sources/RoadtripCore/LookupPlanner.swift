import Foundation

/// Decides when and where to ask Wikipedia for places, so dense cities are covered as well as
/// open country.
///
/// Wikipedia returns at most the 20 nearest articles. Out in the country those 20 cover the
/// full 10 km circle; downtown they may cover a few blocks. So each lookup records the area it
/// really covered, and the next one happens once the car's look-ahead point has used up most
/// of it: every few kilometers on a rural highway, every few hundred meters in a city.
public struct LookupPlanner: Sendable {
    /// Search this many seconds of driving ahead, within these limits (meters).
    public var lookaheadSeconds: Double = 120
    public var minLookahead: Double = 300
    public var maxLookahead: Double = 4000
    /// Search again once the look-ahead point is this fraction of the way to the edge of the last
    /// covered area.
    public var reuseFraction: Double = 0.6
    /// Never search more often than this, to be kind to Wikipedia.
    public var minIntervalSeconds: Double = 10
    /// A covered area smaller than this (meters) means a dense area, such as a city.
    public var denseRadius: Double = 2000

    public private(set) var coveredCenter: Coordinate?
    public private(set) var coveredRadius: Double?
    public private(set) var lastLookupAt: Date?

    public init() {}

    /// True after a lookup in a dense area.
    public var isDense: Bool { (coveredRadius ?? .infinity) < denseRadius }

    /// Where to search now, or nil if the last lookup still covers the road ahead.
    public func nextCenter(for state: VehicleState) -> Coordinate? {
        if let last = lastLookupAt, state.timestamp.timeIntervalSince(last) < minIntervalSeconds { return nil }
        guard let center = coveredCenter, let radius = coveredRadius else {
            return state.coordinate   // the first lookup covers where the car is
        }
        let ahead = lookaheadPoint(for: state)
        return Geo.distance(center, ahead) < reuseFraction * radius ? nil : ahead
    }

    public func lookaheadPoint(for state: VehicleState) -> Coordinate {
        guard let direction = state.travelDirection(minMovingSpeed: 2.5) else { return state.coordinate }
        let meters = min(maxLookahead, max(minLookahead, max(0, state.speed) * lookaheadSeconds))
        return Geo.destination(from: state.coordinate, bearing: direction, distance: meters)
    }

    /// Record a lookup: everything within the farthest place found is covered, or the whole
    /// search circle when Wikipedia returned fewer than its limit.
    public mutating func covered(center: Coordinate, found: [Coordinate], at date: Date,
                                 limit: Int = WikipediaGeoSearch.maxResults,
                                 searchRadius: Double = WikipediaGeoSearch.maxRadius) {
        coveredCenter = center
        lastLookupAt = date
        if found.count < limit {
            coveredRadius = searchRadius
        } else {
            let farthest = found.map { Geo.distance(center, $0) }.max() ?? searchRadius
            coveredRadius = max(150, farthest)
        }
    }

    /// A failed lookup still waits `minIntervalSeconds` before the next try.
    public mutating func failed(at date: Date) { lastLookupAt = date }

    public mutating func reset() { self = LookupPlanner() }
}
