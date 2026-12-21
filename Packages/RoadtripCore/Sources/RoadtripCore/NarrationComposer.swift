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

    public func compose(_ trigger: Trigger, at date: Date = Date()) -> Narration {
        let poi = trigger.poi
        let kid = preferences.ageBand.usesKidText
        let raw = rawBody(for: poi, kid: kid)
        let body = poi.source == .wikipedia ? tidier.tidy(raw) : raw
        let visible = poi.isVisible(on: date)
        let text = "\(introduction(for: trigger, kid: kid, visible: visible)) \(body)"
        var clips: [String]?
        if poi.source == .curated, let variant = Self.clipVariant(for: trigger, visible: visible) {
            let age = kid ? "k" : "a"
            clips = ["\(poi.id).\(age).\(variant)", "\(poi.id).\(age).body"]
        }
        return Narration(poiID: poi.id, title: poi.name, text: text, timestamp: date, sourceURL: poi.url, clips: clips)
    }

    /// The story itself, before state names are tidied.
    func rawBody(for poi: POI, kid: Bool) -> String {
        if let facts = poi.townFacts { return kid ? facts.kid : facts.adult }
        if poi.source == .wikipedia { return kid ? ContentClassifier.firstSentence(of: poi.summary) : poi.summary }
        return kid ? (poi.kidSummary ?? ContentClassifier.firstSentence(of: poi.summary)) : poi.summary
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

    func introduction(for trigger: Trigger, kid: Bool, visible: Bool) -> String {
        let name = trigger.poi.name
        let rel = trigger.relation
        let ahead = rel.alongTrack ?? rel.distance
        let distancePhrase = ahead > 200 ? ", in about \(Self.spokenDistance(ahead, units: preferences.units))" : ""

        if trigger.poi.kind == .town {
            return kid ? "We're coming into \(name)!" : "Coming up: \(name)."
        }
        if trigger.poi.kind == .crossing {
            return kid ? "Here comes \(name)!" : "Coming up: \(name)."
        }

        // Never point at something people can't see: hidden places are only "nearby".
        switch rel.side {
        case .left, .right:
            let side = rel.side.rawValue
            if visible {
                return kid ? "Look out the \(side) window! That's \(name)."
                           : "Coming up on your \(side)\(distancePhrase): \(name)."
            }
            return kid ? "Guess what? Nearby, off to the \(side), is \(name)."
                       : "Nearby, off to your \(side)\(distancePhrase): \(name)."
        case .ahead:
            if visible {
                return kid ? "Look straight ahead! We're heading toward \(name)."
                           : "Straight ahead\(distancePhrase): \(name)."
            }
            return kid ? "Guess what? Somewhere up ahead is \(name)."
                       : "Nearby, up ahead\(distancePhrase): \(name)."
        case .behind:
            return kid ? "We just passed \(name)." : "We've just passed \(name)."
        case .around:
            return kid ? "Right around here is \(name)." : "You're near \(name)."
        }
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
