import Foundation

public enum Theme: String, Codable, CaseIterable, Identifiable, Sendable {
    case history
    case military
    case indigenousHistory
    case nature
    case geology
    case architecture
    case artsAndLiterature
    case science
    case music
    case sportsAndRecreation
    case roadsideQuirky

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .history: "History"
        case .military: "Battles & Military"
        case .indigenousHistory: "Indigenous History"
        case .nature: "Nature & Wildlife"
        case .geology: "Geology & Landscapes"
        case .architecture: "Architecture"
        case .artsAndLiterature: "Arts & Literature"
        case .science: "Science & Engineering"
        case .music: "Music"
        case .sportsAndRecreation: "Sports & Recreation"
        case .roadsideQuirky: "Quirky Roadside Stops"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .history: "clock.arrow.circlepath"
        case .military: "shield.fill"
        case .indigenousHistory: "person.3.fill"
        case .nature: "leaf.fill"
        case .geology: "mountain.2.fill"
        case .architecture: "building.2.fill"
        case .artsAndLiterature: "book.fill"
        case .science: "atom"
        case .music: "music.note"
        case .sportsAndRecreation: "figure.run"
        case .roadsideQuirky: "sparkles"
        }
    }
}

public enum AgeBand: String, Codable, CaseIterable, Identifiable, Sendable {
    case littleKids, kids, teens, adults

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .littleKids: "Little kids (4–7)"
        case .kids: "Kids (8–12)"
        case .teens: "Teens (13–17)"
        case .adults: "Adults"
        }
    }

    /// Compared against `POI.minAge`. Pick the youngest listener.
    public var representativeAge: Int {
        switch self {
        case .littleKids: 5
        case .kids: 10
        case .teens: 15
        case .adults: 18
        }
    }

    /// Use the short, kid-friendly script when one exists.
    public var usesKidText: Bool { self == .littleKids || self == .kids }
}

public enum NarrationFrequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case chatty, balanced, quiet

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .chatty: "Chatty"
        case .balanced: "Balanced"
        case .quiet: "Highlights only"
        }
    }

    /// Minimum time between two narrations.
    public var minGapSeconds: Double {
        switch self {
        case .chatty: 45
        case .balanced: 120
        case .quiet: 300
        }
    }

    /// POIs below this priority are skipped.
    public var minPriority: Int {
        switch self {
        case .chatty: 1
        case .balanced: 2
        case .quiet: 4
        }
    }
}

public enum DistanceUnits: String, Codable, CaseIterable, Identifiable, Sendable {
    case imperial, metric
    public var id: String { rawValue }
}

public enum POIKind: String, Codable, Sendable {
    /// Something you can see from the road (monument, bridge, building).
    case landmark
    /// Where something happened; may be nothing to see.
    case historicSite
    case natural
    case town
    case roadside
    /// Something we drive over or through: a river, bridge, tunnel or state line.
    case crossing

    /// Whether it makes sense to say "look to your right".
    public var isVisible: Bool {
        switch self {
        case .landmark, .natural, .roadside, .crossing: true
        case .historicSite, .town: false
        }
    }

    /// How far from the road (meters) a POI of this kind is still worth mentioning,
    /// when the POI itself doesn't say.
    public var defaultReach: Double {
        switch self {
        case .landmark: 600
        case .historicSite: 1500
        case .natural: 2000
        case .town: 3000
        case .roadside: 400
        case .crossing: 2500
        }
    }

    public var symbol: String {
        switch self {
        case .landmark: "binoculars.fill"
        case .historicSite: "building.columns.fill"
        case .natural: "leaf.fill"
        case .town: "house.fill"
        case .roadside: "star.fill"
        case .crossing: "road.lanes"
        }
    }
}

/// Whether a place can actually be seen from the road we drive on.
public enum Visibility: String, Codable, Sendable {
    case yes, no
    /// Hidden by leaves in summer; visible roughly November through April.
    case seasonal

    public func isVisible(on date: Date, calendar: Calendar = .current) -> Bool {
        switch self {
        case .yes: return true
        case .no: return false
        case .seasonal: return [11, 12, 1, 2, 3, 4].contains(calendar.component(.month, from: date))
        }
    }
}

public enum POISource: String, Codable, Sendable {
    case curated, wikipedia
}

public struct POI: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var coordinate: Coordinate
    public var kind: POIKind
    public var themes: Set<Theme>
    /// Youngest listener this is appropriate for.
    public var minAge: Int
    public var year: Int?
    /// Full script for teens and adults.
    public var summary: String
    /// Optional script written for kids. Without one, kids hear the first sentence of `summary`.
    public var kidSummary: String?
    /// Max distance from the road (meters) at which to mention it. Defaults to `kind.defaultReach`.
    public var reachMeters: Double?
    /// 1 (filler) ... 5 (must mention).
    public var priority: Int
    public var source: POISource
    public var url: URL?
    /// Wikipedia page id, for fetching the full article.
    public var pageID: Int?
    /// For towns from Wikipedia: what to say instead of census boilerplate. Loaded on demand.
    public var townFacts: TownFacts?
    /// Hand-checked: can you see it from the road? Stored as "visible" in curated_pois.json.
    public var visibility: Visibility?

    enum CodingKeys: String, CodingKey {
        case id, name, coordinate, kind, themes, minAge, year, summary, kidSummary, reachMeters,
             priority, source, url, pageID, townFacts
        case visibility = "visible"
    }

    public init(id: String, name: String, coordinate: Coordinate, kind: POIKind, themes: Set<Theme>,
                minAge: Int = 0, year: Int? = nil, summary: String, kidSummary: String? = nil,
                reachMeters: Double? = nil, priority: Int = 2, source: POISource = .curated, url: URL? = nil,
                pageID: Int? = nil, townFacts: TownFacts? = nil, visibility: Visibility? = nil) {
        self.id = id
        self.name = name
        self.coordinate = coordinate
        self.kind = kind
        self.themes = themes
        self.minAge = minAge
        self.year = year
        self.summary = summary
        self.kidSummary = kidSummary
        self.reachMeters = reachMeters
        self.priority = priority
        self.source = source
        self.url = url
        self.pageID = pageID
        self.townFacts = townFacts
        self.visibility = visibility
    }

    public var reach: Double { reachMeters ?? kind.defaultReach }

    /// Only say "look" or "you'll see" for places marked visible from the road.
    /// Unmarked places (all of Wikipedia) count as hidden: we only know they're nearby.
    public func isVisible(on date: Date) -> Bool {
        visibility?.isVisible(on: date) ?? false
    }
}

public struct UserPreferences: Codable, Equatable, Sendable {
    public var ageBand: AgeBand = .adults
    public var themes: Set<Theme> = Set(Theme.allCases)
    public var frequency: NarrationFrequency = .balanced
    public var units: DistanceUnits = .imperial
    public var includeWikipedia = true
    /// Seconds of warning before passing a POI.
    public var leadTimeSeconds: Double = 40
    /// AVSpeechUtterance rate (0...1, default speech is 0.5).
    public var speechRate: Float = 0.5

    public init() {}

    public func allows(_ poi: POI) -> Bool {
        guard poi.minAge <= ageBand.representativeAge else { return false }
        guard poi.priority >= frequency.minPriority else { return false }
        return poi.themes.isEmpty || !poi.themes.isDisjoint(with: themes)
    }
}

public struct Narration: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var poiID: String
    public var title: String
    public var text: String
    public var timestamp: Date
    public var sourceURL: URL?
    /// Recorded audio to play instead of the phone's voice: file names (no extension) in the app's audio folder.
    public var clips: [String]? = nil
}
