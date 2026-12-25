import Foundation

/// Request and response for Wikipedia's geosearch: articles with coordinates
/// near a point, with their intro text. Free, no key, worldwide.
/// The app's network layer fetches `url(...)`; this type does the rest.
public enum WikipediaGeoSearch {
    /// Wikipedia caps geosearch at 10 km and intro extracts at 20 pages per request.
    public static let maxRadius = 10_000.0
    public static let maxResults = 20

    public static func url(near center: Coordinate, radius: Double, language: String = "en") -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "\(language).wikipedia.org"
        components.path = "/w/api.php"
        components.queryItems = [
            .init(name: "action", value: "query"),
            .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"),
            .init(name: "generator", value: "geosearch"),
            .init(name: "ggscoord", value: "\(center.latitude)|\(center.longitude)"),
            .init(name: "ggsradius", value: String(Int(min(radius, maxRadius)))),
            .init(name: "ggslimit", value: String(maxResults)),
            .init(name: "prop", value: "coordinates|description|extracts|info"),
            .init(name: "colimit", value: "max"),
            .init(name: "inprop", value: "url"),
            .init(name: "exintro", value: "1"),
            .init(name: "explaintext", value: "1"),
            .init(name: "exsentences", value: "4"),
            .init(name: "exlimit", value: String(maxResults)),
        ]
        return components.url!
    }

    /// The whole article as plain text (Wikipedia returns at most one full extract per request).
    public static func fullExtractURL(pageID: Int, language: String = "en") -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "\(language).wikipedia.org"
        components.path = "/w/api.php"
        components.queryItems = [
            .init(name: "action", value: "query"),
            .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"),
            .init(name: "prop", value: "extracts"),
            .init(name: "explaintext", value: "1"),
            .init(name: "exsectionformat", value: "plain"),
            .init(name: "exchars", value: "4000"),
            .init(name: "pageids", value: String(pageID)),
        ]
        return components.url!
    }

    public static func fullExtract(from data: Data) throws -> String? {
        try JSONDecoder().decode(Response.self, from: data).query?.pages?.first?.extract
    }

    public struct Response: Decodable {
        public struct Query: Decodable { public var pages: [Page]? }
        public struct Page: Decodable {
            public struct Coord: Decodable { public var lat: Double; public var lon: Double }
            public var pageid: Int
            public var title: String
            public var description: String?
            public var extract: String?
            public var fullurl: URL?
            public var coordinates: [Coord]?
        }
        public var query: Query?
    }

    public static func pois(from data: Data) throws -> [POI] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        return (response.query?.pages ?? []).compactMap(poi(from:))
    }

    /// Where every returned article is, kept or not: how much ground the lookup covered.
    public static func coordinates(from data: Data) throws -> [Coordinate] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        return (response.query?.pages ?? []).compactMap { page in
            page.coordinates?.first.map { Coordinate(latitude: $0.lat, longitude: $0.lon) }
        }
    }

    static func poi(from page: Response.Page) -> POI? {
        guard let coord = page.coordinates?.first,
              let extract = page.extract?.trimmingCharacters(in: .whitespacesAndNewlines),
              extract.count > 40,
              ContentClassifier.isWorthNarrating(title: page.title, description: page.description)
        else { return nil }

        let themes = ContentClassifier.themes(title: page.title, description: page.description, extract: extract)
        let guessed = ContentClassifier.kind(description: page.description, themes: themes, extract: extract)
        guard let sight = ContentClassifier.sightline(title: page.title, description: page.description, kind: guessed)
        else { return nil }
        let kind = sight.kind
        return POI(
            id: "wiki-\(page.pageid)",
            // "Clifton, Virginia" is just "Clifton" out loud; the state is said once, elsewhere.
            name: kind == .town ? String(page.title.prefix { $0 != "," }) : page.title,
            coordinate: Coordinate(latitude: coord.lat, longitude: coord.lon),
            kind: kind,
            themes: themes.isEmpty ? [.history] : themes,
            minAge: ContentClassifier.minimumAge(for: page.title + " " + extract),
            summary: extract,
            reachMeters: sight.reach,
            priority: kind == .town ? 1 : 2,
            source: .wikipedia,
            url: page.fullurl,
            pageID: page.pageid,
            kidApproved: kind == .town || ContentClassifier.isKidApprovedCategory(description: page.description)
        )
    }
}
