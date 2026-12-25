import Foundation

/// Turns a trigger into the words the narrator says.
public struct NarrationComposer: Sendable {
    public var preferences: UserPreferences
    /// Shared across a trip so each state is named only once.
    public let tidier: GeoTidier

    public init(preferences: UserPreferences, tidier: GeoTidier = GeoTidier()) {
        self.preferences = preferences
        self.tidier = tidier
    }

    /// `preview: true` composes without changing trip state (which states have been named),
    /// to prepare a story's audio a few minutes before it plays.
    public func compose(_ trigger: Trigger, at date: Date = Date(), preview: Bool = false) -> Narration {
        let poi = trigger.poi
        let wording = preferences.effectiveWording
        let kidIntro = wording != .grownUps
        let raw = rawBody(for: poi, wording: wording)
        let body = poi.source == .wikipedia ? tidier.tidy(raw, rememberStates: !preview) : raw
        let visible = poi.isVisible(on: date)
        let text = "\(introduction(for: trigger, kid: kidIntro, visible: visible)) \(body)"
        var clips: [String]?
        var segments: [String]?
        if poi.source == .curated, let variant = Self.clipVariant(for: trigger, visible: visible) {
            clips = ["\(poi.id).\(kidIntro ? "k" : "a").\(variant)", "\(poi.id).\(Self.bodyClipCode(wording)).body"]
        } else {
            // No recording: natural audio is generated for these, without the distance, like the
            // recorded introductions, so it can be prepared minutes ahead.
            segments = [introduction(for: trigger, kid: kidIntro, visible: visible, withDistance: false), body]
        }
        var n = Narration(poiID: poi.id, title: poi.name, text: text, timestamp: date, sourceURL: poi.articleURL, clips: clips)
        n.displayTitle = poi.displayTitle
        n.side = trigger.relation.side
        n.coordinate = poi.coordinate
        n.source = poi.source
        n.isCrossing = poi.kind == .town || poi.kind == .crossing
        n.fullText = fullText(for: poi)
        n.segments = segments
        n.kidVoice = kidIntro
        return n
    }

    /// "k", "a" or "m": which recorded story matches the wording.
    static func bodyClipCode(_ wording: Wording) -> String {
        switch wording {
        case .kids: "k"
        case .mixed: "m"
        case .grownUps, .automatic: "a"
        }
    }

    /// The story itself, before state names are tidied.
    func rawBody(for poi: POI, kid: Bool) -> String {
        rawBody(for: poi, wording: kid ? .kids : .grownUps)
    }

    /// Mixed is the kids' hook (in the introduction) followed by one grown-up fact.
    func rawBody(for poi: POI, wording: Wording) -> String {
        switch wording {
        case .mixed:
            if let facts = poi.townFacts { return ContentClassifier.firstSentence(of: facts.adult) }
            return ContentClassifier.firstSentence(of: poi.summary)
        case .kids:
            if let facts = poi.townFacts { return facts.kid }
            if poi.source == .wikipedia { return ContentClassifier.firstSentence(of: poi.summary) }
            return poi.kidSummary ?? ContentClassifier.firstSentence(of: poi.summary)
        case .grownUps, .automatic:
            if let facts = poi.townFacts { return facts.adult }
            return poi.summary
        }
    }

    /// The whole story to read when parked: the grown-up text, tidied.
    public func fullText(for poi: POI) -> String {
        let raw = rawBody(for: poi, wording: .grownUps)
        return poi.source == .wikipedia ? tidier.tidy(raw, rememberStates: false, dropSpoken: false) : raw
    }

    /// Which recorded introduction matches the spoken one (see tools/render_audio.py).
    /// Recorded intros leave out the distance; nil when there's no recording for this case.
    static func clipVariant(for trigger: Trigger, visible: Bool) -> String? {
        if trigger.poi.kind == .town || trigger.poi.kind == .crossing { return "x" }
        switch trigger.relation.side {
        case .left, .right, .ahead: return (visible ? "" : "near-") + trigger.relation.side.rawValue
        case .around: return "around"
        case .behind: return nil
        }
    }

    func introduction(for trigger: Trigger, kid: Bool, visible: Bool, withDistance: Bool = true) -> String {
        let name = trigger.poi.name
        let rel = trigger.relation
        let ahead = rel.alongTrack ?? rel.distance
        let distancePhrase = withDistance && ahead > 200 ? ", in about \(Self.spokenDistance(ahead, units: preferences.units))" : ""

        if trigger.poi.kind == .town {
            return kid ? "We're coming into \(name)!" : "Coming up: \(name)."
        }
        if trigger.poi.kind == .crossing {
            return kid ? "Here comes \(name)!" : "Coming up: \(name)."
        }

        // Never point at something people can't see: hidden places are only "nearby".
        // Kids' hooks vary from place to place (the same place always gets the same one, so its
        // recording matches).
        let pick = Self.hookIndex(for: trigger.poi.id)
        switch rel.side {
        case .left, .right:
            let side = rel.side.rawValue
            if visible {
                return kid ? Self.kidLook(side: side, name: name)[pick]
                           : "Coming up on your \(side)\(distancePhrase): \(name)."
            }
            return kid ? Self.kidNearby(side: side, name: name)[pick]
                       : "Nearby, off to your \(side)\(distancePhrase): \(name)."
        case .ahead:
            if visible {
                return kid ? Self.kidLookAhead(name: name)[pick]
                           : "Straight ahead\(distancePhrase): \(name)."
            }
            return kid ? Self.kidNearbyAhead(name: name)[pick]
                       : "Nearby, up ahead\(distancePhrase): \(name)."
        case .behind:
            return kid ? "We just passed \(name)." : "We've just passed \(name)."
        case .around:
            return kid ? "Right around here is \(name)." : "You're near \(name)."
        }
    }

    /// Which of the three kids' hooks a place gets: fixed per place, the same in
    /// tools/render_audio.py (sum of the id's UTF-8 bytes, mod 3).
    static func hookIndex(for id: String) -> Int {
        let base = id.split(separator: "~").first.map(String.init) ?? id
        return base.utf8.reduce(0) { $0 + Int($1) } % 3
    }

    // No "Guess what?": the phone's voice says "guess woot".
    static func kidLook(side: String, name: String) -> [String] {
        ["Look out the \(side) window! That's \(name).",
         "Quick, look \(side)! That's \(name).",
         "Eyes to the \(side)! There's \(name)."]
    }

    static func kidLookAhead(name: String) -> [String] {
        ["Look straight ahead! We're heading toward \(name).",
         "Look out the front window! That's \(name) ahead.",
         "Eyes straight ahead! There's \(name)."]
    }

    static func kidNearby(side: String, name: String) -> [String] {
        ["Did you know? Nearby, off to the \(side), is \(name).",
         "Here's something cool. Not far off to the \(side) is \(name).",
         "Fun fact time! Close by, off to the \(side), is \(name)."]
    }

    static func kidNearbyAhead(name: String) -> [String] {
        ["Did you know? Somewhere up ahead is \(name).",
         "Here's something cool. Not far ahead is \(name).",
         "Fun fact time! Somewhere up ahead is \(name)."]
    }

    /// "about 300 feet", "half a mile", "1.5 kilometers" — rounded the way people talk.
    public static func spokenDistance(_ meters: Double, units: DistanceUnits) -> String {
        switch units {
        case .imperial:
            let miles = meters / 1609.344
            if miles < 0.1 {
                let feet = max(50, (meters * 3.28084 / 50).rounded() * 50)
                return "\(Int(feet)) feet"
            }
            if miles < 0.375 { return "a quarter mile" }
            if miles < 0.625 { return "half a mile" }
            if miles < 0.875 { return "three quarters of a mile" }
            if miles < 1.25 { return "a mile" }
            return "\(format(miles)) miles"
        case .metric:
            if meters < 1000 {
                let rounded = max(50, (meters / 50).rounded() * 50)
                return "\(Int(rounded)) meters"
            }
            let km = meters / 1000
            return km < 1.25 ? "a kilometer" : "\(format(km)) kilometers"
        }
    }

    private static func format(_ value: Double) -> String {
        let rounded = (value * 2).rounded() / 2   // nearest half
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }
}
