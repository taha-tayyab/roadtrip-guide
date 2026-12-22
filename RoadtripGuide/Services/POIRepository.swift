import Foundation
import Observation
import RoadtripCore

/// Points of interest near the vehicle: the curated set bundled with the app,
/// plus Wikipedia articles fetched for the stretch of road ahead.
///
/// Works offline (E9): the hand-written stops and their audio ship with the app, and every
/// Wikipedia place found on this trip is kept on the phone until New trip, so the drive home
/// and dead zones still have stories.
@MainActor
@Observable
final class POIRepository {
    private(set) var pois: [POI] = []
    private(set) var lastError: String?
    /// When the last Wikipedia lookup succeeded, and how many places it found worth keeping.
    private(set) var lastLookupAt: Date?
    private(set) var lastLookupCount = 0

    @ObservationIgnored private var byID: [String: POI] = [:]
    @ObservationIgnored private var lastFetchCenter: Coordinate?
    @ObservationIgnored private var isFetching = false
    /// Wikipedia towns we checked and found nothing worth saying about.
    @ObservationIgnored private var quietTowns: Set<String> = []

    /// Look this far ahead of the car when choosing where to search.
    private let lookahead = 4_000.0
    /// Search again after the search point has moved this far.
    private let refetchDistance = 3_000.0
    /// Keep at most this many Wikipedia places; past it, the farthest go first.
    private let maxKept = 5_000

    private static var tripFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("trip_places.json")
    }

    init() {
        for poi in Self.loadCurated() { byID[poi.id] = poi }
        if let data = try? Data(contentsOf: Self.tripFile),
           let kept = try? JSONDecoder().decode([POI].self, from: data) {
            for poi in kept where byID[poi.id] == nil { byID[poi.id] = poi }
        }
        pois = Array(byID.values)
    }

    /// New trip: forget the Wikipedia places kept from the last one.
    func forgetTripPlaces() {
        byID = byID.filter { $0.value.source == .curated }
        pois = Array(byID.values)
        quietTowns = []
        lastFetchCenter = nil
        try? FileManager.default.removeItem(at: Self.tripFile)
    }

    func refreshIfNeeded(state: VehicleState, preferences: UserPreferences) async {
        guard preferences.includeWikipedia, !isFetching else { return }

        let direction = state.travelDirection(minMovingSpeed: 2.5)
        let center = direction.map { Geo.destination(from: state.coordinate, bearing: $0, distance: lookahead) }
            ?? state.coordinate
        if let last = lastFetchCenter, Geo.distance(last, center) < refetchDistance { return }

        isFetching = true
        defer { isFetching = false }
        do {
            var request = URLRequest(url: WikipediaGeoSearch.url(near: center, radius: WikipediaGeoSearch.maxRadius))
            // Wikimedia asks API clients to identify themselves.
            request.setValue("RoadtripGuide/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            let found = try WikipediaGeoSearch.pois(from: data)
            lastFetchCenter = center
            lastError = nil
            lastLookupAt = Date()
            lastLookupCount = found.count
            merge(found.filter { $0.kind != .town }, near: state.coordinate)
            // Towns join only once we've found real facts about them in the full article.
            for town in found where town.kind == .town && byID[town.id] == nil && !quietTowns.contains(town.id) {
                if let enriched = await withFacts(town) {
                    merge([enriched], near: state.coordinate)
                } else {
                    quietTowns.insert(town.id)
                }
            }
        } catch {
            lastError = error.localizedDescription
            print("Wikipedia lookup failed: \(error.localizedDescription)")
        }
    }

    private func withFacts(_ town: POI) async -> POI? {
        var full: String?
        if let pageID = town.pageID {
            var request = URLRequest(url: WikipediaGeoSearch.fullExtractURL(pageID: pageID))
            request.setValue("RoadtripGuide/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await URLSession.shared.data(for: request) {
                full = try? WikipediaGeoSearch.fullExtract(from: data)
            }
        }
        guard let facts = TownFacts.extract(summary: town.summary, fullText: full) else { return nil }
        var enriched = town
        enriched.townFacts = facts
        // A town with real facts is as worth hearing as any other place.
        enriched.priority = 2
        return enriched
    }

    private func merge(_ found: [POI], near position: Coordinate) {
        for poi in found where byID[poi.id] == nil {
            byID[poi.id] = poi
        }
        let wiki = byID.values.filter { $0.source != .curated }
        if wiki.count > maxKept {
            let farthest = wiki.sorted { Geo.distance($0.coordinate, position) > Geo.distance($1.coordinate, position) }
            for poi in farthest.prefix(wiki.count - maxKept) { byID[poi.id] = nil }
        }
        pois = Array(byID.values)
        saveTripPlaces()
    }

    private func saveTripPlaces() {
        let wiki = byID.values.filter { $0.source != .curated }
        guard let data = try? JSONEncoder().encode(Array(wiki)) else { return }
        let file = Self.tripFile
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }

    private static func loadCurated() -> [POI] {
        guard let url = Bundle.main.url(forResource: "curated_pois", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        do {
            return try JSONDecoder().decode([POI].self, from: data)
        } catch {
            assertionFailure("curated_pois.json: \(error)")
            return []
        }
    }
}
