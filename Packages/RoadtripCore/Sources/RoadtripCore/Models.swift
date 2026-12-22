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

/// How stories are worded. The youngest listener still decides which stories are allowed.
public enum Wording: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Kids' wording for kid age bands, grown-ups' otherwise.
    case automatic
    case kids, grownUps
    /// For mixed-age cars: the kids' hook ("Look out the right window!"), then one grown-up fact.
    case mixed

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: "Match youngest"
        case .kids: "Kids"
        case .grownUps: "Grown-ups"
        case .mixed: "Mixed"
        }
    }
}

/// A stop's wording for one direction of travel. Anything left out keeps the stop's own value.
public struct DirectionalWording: Codable, Hashable, Sendable {
    /// Short name for this direction, e.g. "southbound". Becomes part of the story's id.
    public var label: String
    /// Direction of travel this applies to, in degrees (0 = north)…
    public var heading: Double
    /// …give or take this many degrees.
    public var spread: Double
    public var name: String?
    public var shortName: String?
    public var summary: String?
    public var kidSummary: String?
    /// Where to trigger instead, if the story should start somewhere else going this way.
    public var coordinate: Coordinate?
    public var reachMeters: Double?
    public var visibility: Visibility?
    public var wikipediaTitle: String?

    enum CodingKeys: String, CodingKey {
        case label, heading, spread, name, shortName, summary, kidSummary, coordinate, reachMeters
        case visibility = "visible"
        case wikipediaTitle = "wikipedia"
    }

    public init(label: String, heading: Double, spread: Double = 60, name: String? = nil, shortName: String? = nil,
                summary: String? = nil, kidSummary: String? = nil, coordinate: Coordinate? = nil,
                reachMeters: Double? = nil, visibility: Visibility? = nil, wikipediaTitle: String? = nil) {
        self.label = label
        self.heading = heading
        self.spread = spread
        self.name = name
        self.shortName = shortName
        self.summary = summary
        self.kidSummary = kidSummary
        self.coordinate = coordinate
        self.reachMeters = reachMeters
        self.visibility = visibility
        self.wikipediaTitle = wikipediaTitle
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try c.decode(String.self, forKey: .label)
        heading = try c.decode(Double.self, forKey: .heading)
        spread = try c.decodeIfPresent(Double.self, forKey: .spread) ?? 60
        name = try c.decodeIfPresent(String.self, forKey: .name)
        shortName = try c.decodeIfPresent(String.self, forKey: .shortName)
        summary = try c.decodeIfPresent(String.self, forKey: .summary)
        kidSummary = try c.decodeIfPresent(String.self, forKey: .kidSummary)
        coordinate = try c.decodeIfPresent(Coordinate.self, forKey: .coordinate)
        reachMeters = try c.decodeIfPresent(Double.self, forKey: .reachMeters)
        visibility = try c.decodeIfPresent(Visibility.self, forKey: .visibility)
        wikipediaTitle = try c.decodeIfPresent(String.self, forKey: .wikipediaTitle)
    }
}

/// Light or dark screen. Automatic follows sunrise and sunset where the car is.
public enum Appearance: String, Codable, CaseIterable, Identifiable, Sendable {
    case automatic, light, dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: "Sunrise & sunset"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// When a story starts, relative to its length (see `StoryLength.leadSeconds`).
public enum StoryTiming: String, Codable, CaseIterable, Identifiable, Sendable {
    case earlier, normal, later

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .earlier: "Earlier"
        case .normal: "Normal"
        case .later: "Later"
        }
    }

    /// Seconds added to the start time.
    public var shiftSeconds: Double {
        switch self {
        case .earlier: 8
        case .normal: 0
        case .later: -6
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
    /// Wikipedia only: the article's category is on the list approved for little kids (4–7).
    public var kidApproved: Bool?
    /// What the big title shows, when `name` is long ("Statue of Liberty", not the monument's full name).
    public var shortName: String?
    /// Wikipedia article title, for the photo and "Read more" of a hand-written stop.
    public var wikipediaTitle: String?
    /// Different wording (and optionally a different trigger point) for one direction of travel,
    /// e.g. a state line that should welcome you to whichever state you're entering.
    public var directions: [DirectionalWording]?

    enum CodingKeys: String, CodingKey {
        case id, name, coordinate, kind, themes, minAge, year, summary, kidSummary, reachMeters,
             priority, source, url, pageID, townFacts, kidApproved, shortName, directions
        case visibility = "visible"
        case wikipediaTitle = "wikipedia"
    }

    public init(id: String, name: String, coordinate: Coordinate, kind: POIKind, themes: Set<Theme>,
                minAge: Int = 0, year: Int? = nil, summary: String, kidSummary: String? = nil,
                reachMeters: Double? = nil, priority: Int = 2, source: POISource = .curated, url: URL? = nil,
                pageID: Int? = nil, townFacts: TownFacts? = nil, visibility: Visibility? = nil,
                kidApproved: Bool? = nil) {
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
        self.kidApproved = kidApproved
    }

    public var reach: Double { reachMeters ?? kind.defaultReach }

    /// This stop as told to a car travelling on `course` (degrees). A matching direction replaces
    /// the wording, and its id becomes "<id>~<label>", so it's a separate story: the drive home
    /// hears the other state's welcome even though the way out already heard this one.
    public func resolved(forCourse course: Double?) -> POI {
        guard let course, let directions,
              let match = directions.first(where: { abs(Geo.normalize180(course - $0.heading)) <= $0.spread })
        else { return self }
        var p = self
        p.id = "\(id)~\(match.label)"
        p.directions = nil
        if let v = match.name { p.name = v }
        if let v = match.shortName { p.shortName = v } else if match.name != nil { p.shortName = nil }
        if let v = match.summary { p.summary = v }
        if let v = match.kidSummary { p.kidSummary = v } else if match.summary != nil { p.kidSummary = nil }
        if let v = match.coordinate { p.coordinate = v }
        if let v = match.reachMeters { p.reachMeters = v }
        if let v = match.visibility { p.visibility = v }
        if let v = match.wikipediaTitle { p.wikipediaTitle = v }
        return p
    }

    /// The title on screen: the short name, without a leading "the", capitalized.
    public var displayTitle: String {
        var t = shortName ?? name
        if t.hasPrefix("the ") { t = String(t.dropFirst(4)) }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// The article to show and credit: Wikipedia places link to themselves; hand-written stops
    /// to their `wikipediaTitle`.
    public var articleURL: URL? {
        if let url { return url }
        guard let title = wikipediaTitle else { return nil }
        let path = title.replacingOccurrences(of: " ", with: "_")
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
        return URL(string: "https://en.wikipedia.org/wiki/\(path)")
    }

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
    /// When stories start, relative to their length.
    public var timing: StoryTiming = .normal
    /// AVSpeechUtterance rate (0...1, default speech is 0.5).
    public var speechRate: Float = 0.5
    public var wording: Wording = .automatic
    public var appearance: Appearance = .automatic

    public init() {}

    /// Kids' wording, grown-ups', or mixed, after resolving `.automatic`.
    public var effectiveWording: Wording {
        wording == .automatic ? (ageBand.usesKidText ? .kids : .grownUps) : wording
    }

    /// Settings saved by an older version keep working: anything missing takes its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = UserPreferences()
        ageBand = (try? c.decodeIfPresent(AgeBand.self, forKey: .ageBand)) ?? d.ageBand
        themes = (try? c.decodeIfPresent(Set<Theme>.self, forKey: .themes)) ?? d.themes
        frequency = (try? c.decodeIfPresent(NarrationFrequency.self, forKey: .frequency)) ?? d.frequency
        units = (try? c.decodeIfPresent(DistanceUnits.self, forKey: .units)) ?? d.units
        includeWikipedia = (try? c.decodeIfPresent(Bool.self, forKey: .includeWikipedia)) ?? d.includeWikipedia
        timing = (try? c.decodeIfPresent(StoryTiming.self, forKey: .timing)) ?? d.timing
        speechRate = (try? c.decodeIfPresent(Float.self, forKey: .speechRate)) ?? d.speechRate
        wording = (try? c.decodeIfPresent(Wording.self, forKey: .wording)) ?? d.wording
        appearance = (try? c.decodeIfPresent(Appearance.self, forKey: .appearance)) ?? d.appearance
    }

    public func allows(_ poi: POI) -> Bool {
        guard poi.minAge <= ageBand.representativeAge else { return false }
        guard poi.priority >= frequency.minPriority else { return false }
        // Fail closed for little kids: keyword filters can't catch everything, so Wikipedia
        // places must come from an approved category, not merely avoid bad words.
        if ageBand == .littleKids && poi.source == .wikipedia && poi.kidApproved != true { return false }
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
    /// The big title on screen.
    public var displayTitle: String? = nil
    /// Which side it was on when the story started.
    public var side: Side? = nil
    public var coordinate: Coordinate? = nil
    public var source: POISource? = nil
    /// "Coming up" for crossings and towns, rather than a side.
    public var isCrossing: Bool? = nil
    /// The whole story, for reading when parked.
    public var fullText: String? = nil
    /// For stories without a recording: the pieces to generate natural audio for (introduction
    /// without the distance, then the story). Pronunciations are applied when the audio is made.
    public var segments: [String]? = nil
    /// Read a little slower, as the recorded kids' clips are.
    public var kidVoice: Bool? = nil
}
