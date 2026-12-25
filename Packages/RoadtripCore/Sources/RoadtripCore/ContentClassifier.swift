import Foundation

/// Heuristics for content that isn't hand-curated (Wikipedia): which themes it
/// belongs to, what kind of place it is, and how old a listener should be.
///
/// These are keyword rules, deliberately conservative. They are a first filter,
/// not a guarantee; curated POIs set their own `minAge` and kid scripts.
public enum ContentClassifier {
    static let themeKeywords: [Theme: [String]] = [
        .history: ["historic", "history", "colonial", "century", "founded", "settled", "revolution",
                   "revolutionary", "tavern", "homestead", "national historic", "monument", "memorial"],
        .military: ["battle", "battlefield", "war", "fort", "militia", "regiment", "siege", "army",
                    "soldiers", "minutemen", "minuteman"],
        .indigenousHistory: ["tribe", "tribal", "native american", "indigenous", "indian reservation",
                             "mound", "mounds", "pueblo", "first nations"],
        .nature: ["park", "forest", "lake", "pond", "river", "creek", "wildlife", "refuge", "preserve",
                  "trail", "falls", "waterfall", "bay", "beach", "wetland", "marsh"],
        .geology: ["mountain", "mount", "canyon", "gorge", "cliff", "glacial", "volcano", "volcanic",
                   "cave", "caves", "butte", "mesa", "peak", "summit", "quarry", "fossil", "fossils"],
        .architecture: ["church", "cathedral", "bridge", "house", "mansion", "lighthouse", "courthouse",
                        "architect", "architecture", "capitol", "mill", "covered bridge"],
        .artsAndLiterature: ["author", "writer", "novelist", "poet", "museum", "artist", "painter",
                             "sculptor", "novel", "literary"],
        .science: ["observatory", "laboratory", "dam", "engineering", "railroad", "railway", "canal",
                   "nasa", "invention", "inventor", "telescope"],
        .music: ["musician", "singer", "music", "concert", "jazz", "blues", "country music"],
        .sportsAndRecreation: ["stadium", "ballpark", "arena", "golf", "ski", "racetrack", "speedway",
                               "hall of fame"],
        .roadsideQuirky: ["roadside", "world's largest", "largest", "giant", "oddity", "diner", "amusement"],
    ]

    /// Topics that need a teenage listener.
    static let matureKeywords = ["massacre", "murder", "murdered", "lynching", "lynched", "executed",
                                 "execution", "hanged", "genocide", "torture", "tortured", "rape",
                                 "suicide", "serial killer", "brothel", "assassination", "assassinated",
                                 "mass shooting"]
    /// Death and war: fine for older kids, skipped for little ones.
    static let moderateKeywords = ["killed", "casualties", "died", "death", "deaths", "battle", "war",
                                   "prison", "wounded", "shipwreck", "disaster"]

    static let townDescriptions = ["town in", "city in", "village in", "census-designated place",
                                   "neighborhood", "unincorporated community", "hamlet"]
    /// Places not worth interrupting a drive for.
    static let excludedDescriptions = ["school", "highway", "road in", "street in", "station", "apartment",
                                       "office building", "shopping", "mall", "company", "hospital",
                                       "radio", "television", "interchange"]

    /// Kinds of place whose Wikipedia articles may be read to little kids (4–7). Matched on the
    /// article's short description only; an article without one is not approved (fail closed).
    static let kidApprovedCategories = [
        "park", "museum", "zoo", "aquarium", "lake", "river", "creek", "pond", "bay", "beach", "island",
        "bridge", "mountain", "peak", "hill", "waterfall", "lighthouse", "library", "stadium", "ballpark",
        "forest", "garden", "farm", "nature", "preserve", "reserve", "wildlife", "observatory", "planetarium",
        "statue", "castle", "dam", "canal", "trail", "carousel", "amusement", "railroad", "railway", "airport",
    ]

    public static func isKidApprovedCategory(description: String?) -> Bool {
        guard let description, !description.isEmpty else { return false }
        return matchesAny(kidApprovedCategories, in: description)
    }

    public static func themes(title: String, description: String?, extract: String?) -> Set<Theme> {
        let text = [title, description ?? "", extract ?? ""].joined(separator: " ")
        var found: Set<Theme> = []
        for (theme, keywords) in themeKeywords where matchesAny(keywords, in: text) {
            found.insert(theme)
        }
        return found
    }

    public static func minimumAge(for text: String) -> Int {
        if matchesAny(matureKeywords, in: text) { return 13 }
        if matchesAny(moderateKeywords, in: text) { return 8 }
        return 0
    }

    public static func isWorthNarrating(title: String, description: String?) -> Bool {
        let lowerTitle = title.lowercased()
        if lowerTitle.hasPrefix("route ") || lowerTitle.hasPrefix("interstate ")
            || lowerTitle.contains(" route ") || lowerTitle.contains("list of") {
            return false
        }
        guard let description = description?.lowercased() else { return true }
        return !excludedDescriptions.contains { description.contains($0) }
    }

    /// How close to the road a Wikipedia place must be to be seen from it, and what kind of place
    /// it really is; nil if it can't be seen from a road at all (a boat, a painting). Wikipedia
    /// says nothing about sightlines, so this goes by what the place is: a creek only when you
    /// cross it, a building only when it's beside the road, a mountain from miles away.
    public static func sightline(title: String, description: String?, kind: POIKind) -> (kind: POIKind, reach: Double)? {
        // What the place IS: the head of its description ("Tributary of the Severn River" →
        // "tributary", "Historic log canoe") and the last word of its title ("Weems Creek").
        let desc = (description ?? "").lowercased()
        let head = desc.replacingOccurrences(of: #" (in|of|on|near|at|along|for|from) .*$"#, with: "",
                                             options: .regularExpression)
        let titleWords = title.lowercased().replacingOccurrences(of: #"\s*\(.*\)$"#, with: "", options: .regularExpression)
            .split(separator: " ")
        let last = titleWords.last.map(String.init) ?? ""
        func any(_ words: String, in text: String) -> Bool {
            text.regexMatches(#"\b("# + words + #")\b"#, caseInsensitive: true)
        }
        // Things that move or live indoors: a log canoe in a museum shed is no roadside sight.
        if any("boat|ship|canoe|skipjack|bugeye|schooner|sloop|yacht|vessel|steamboat|steamship|tugboat|lightship|locomotive|aircraft|airplane|painting|manuscript",
               in: head + " " + title.lowercased()) {
            return nil
        }
        if kind == .town { return (kind, kind.defaultReach) }
        // The description says what it is ("lake in Concord" for Walden Pond); the title's last
        // word ("Weems Creek") only when the description says nothing we know.
        let rules: [(words: String, kind: POIKind, reach: Double)] = [
            ("creek|run|brook|branch|stream|tributary|cove|inlet|gut|pond|millpond|marsh|swamp|slough", .crossing, 80),
            ("mountain|peak|summit|ridge|knob|butte|mesa|monadnock", .natural, 4000),
            ("lighthouse|tower|skyscraper|stadium|bridge|dam|smokestack", .landmark, 1500),
            ("river", .crossing, 150),
            ("lake|reservoir|bay|harbor|harbour|sound|estuary", .natural, 400),
        ]
        for (fromTitle, text) in [(false, head), (true, last)] {
            for rule in rules where any(rule.words, in: text) {
                // A name ending "Ridge" or "Mount" is often a town or a house: mountains only by description.
                if fromTitle && rule.reach == 4000 { continue }
                return (rule.kind, rule.reach)
            }
        }
        return (kind, 200)              // buildings, sites, parks: right beside the road
    }

    public static func kind(description: String?, themes: Set<Theme>, extract: String? = nil) -> POIKind {
        let description = description?.lowercased() ?? ""
        if townDescriptions.contains(where: { description.contains($0) }) { return .town }
        // Many small places have no description; their first sentence gives them away.
        if let extract, extract.regexMatches(#"^[^.]*\b(is|was) an? (census-designated place|unincorporated community|town|city|village|borough|township|hamlet)\b"#,
                                             caseInsensitive: true) {
            return .town
        }
        if themes.contains(.roadsideQuirky) { return .roadside }
        if themes.contains(.military) || themes.contains(.indigenousHistory) { return .historicSite }
        if themes.contains(.nature) || themes.contains(.geology) { return .natural }
        if themes.contains(.history) && !themes.contains(.architecture) { return .historicSite }
        return .landmark
    }

    /// First sentence, without being fooled by "St." or "Mt.".
    public static func firstSentence(of text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            let ch = trimmed[index]
            let next = trimmed.index(after: index)
            if ".!?".contains(ch), next == trimmed.endIndex || trimmed[next] == " " {
                let sentence = String(trimmed[...index])
                let lastWord = sentence.dropLast().split(separator: " ").last.map(String.init) ?? ""
                let looksLikeAbbreviation = ch == "." && lastWord.count <= 3
                    && (lastWord.first?.isUppercase ?? false)
                if !looksLikeAbbreviation && sentence.count >= 20 {
                    return sentence
                }
            }
            index = next
        }
        return trimmed
    }

    static func matchesAny(_ keywords: [String], in text: String) -> Bool {
        let lower = text.lowercased()
        let words = Set(lower.split { !$0.isLetter && $0 != "'" }.map(String.init))
        return keywords.contains { $0.contains(" ") ? lower.contains($0) : words.contains($0) }
    }
}
