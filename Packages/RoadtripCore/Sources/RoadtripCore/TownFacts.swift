import Foundation

/// What to say about a town instead of Wikipedia's census boilerplate:
/// when it was founded, who it's named after, roughly how many people live
/// there, and one notable fact. Same rules as the web app.
public struct TownFacts: Codable, Hashable, Sendable {
    public var adult: String
    public var kid: String

    public init(adult: String, kid: String) {
        self.adult = adult
        self.kid = kid
    }

    static let boilerplate = #"census[- ]designated|\bCDP\b|unincorporated community|population (was|of)|as of the (\d{4} )?census|census of \d{4}|is located (in|at|on|along)|metropolitan|micropolitan|census bureau|total area|square (miles|kilomet)|\bkm2\b|zip code|time zone|area code|according to the|household|median income|racial makeup|per capita|is a (town|city|village|borough|township|hamlet|community) (in|located)|county seat of"#
    static let interesting = #"\b1[5-9]\d\d\b|named (after|for)|founded|settled|established|incorporated|chartered|famous|known (for|as)|\bfirst\b|oldest|largest|home (of|to)|birthplace|battle|railroad|railway|\bmill\b|plantation|canal|tavern|historic|ferry|gold|coal|iron|tobacco|president|civil war|revolution|movie|film|capital|burn|fire|flood|invent|world"#
    static let strong = #"famous|known (for|as)|\bfirst\b|oldest|largest|home (of|to)|birthplace|battle|war\b|president|movie|film|capital|burn|fire|flood|invent|world|gold|canal|ferry"#

    /// Facts from the article's intro (`summary`) and, ideally, its full text.
    /// Returns nil when there's nothing beyond boilerplate: such a town isn't worth interrupting the drive for.
    public static func extract(summary: String, fullText: String?, now: Date = Date()) -> TownFacts? {
        let full = fullText ?? ""
        let text = summary + " " + full

        let population = text.captures(#"population (?:was|of)\s+(?:about\s+)?([\d,]{2,})"#, caseInsensitive: true)?[1]
            .flatMap { Int($0.replacingOccurrences(of: ",", with: "")) }
        let yearMatch = text.captures(#"\b(founded|settled|established|incorporated|chartered|laid out|platted)\b[^.]{0,50}?\b(1[5-9]\d\d)\b"#,
                                      caseInsensitive: true)
        let verb = yearMatch?[1]?.lowercased()
        let year = yearMatch?[2].flatMap { Int($0) }

        var namedAfter = text.captures(#"\bnamed (?:after|for|in honor of) ([^.;(]+)"#, caseInsensitive: true)?[1]
        if let n = namedAfter {
            namedAfter = n.prefix(beforeFirst: #",? (?:who|which|and|because|a |the first)\b"#).trimmingCharacters(in: .whitespaces)
            if let n2 = namedAfter, n2.count > 70 || n2.split(separator: " ").count > 10 || n2.isEmpty { namedAfter = nil }
        }

        let pool = sentences(in: full.isEmpty ? summary : full).filter { s in
            s.count < 240
                && !s.regexMatches(boilerplate, caseInsensitive: true)
                && s.regexMatches(interesting, caseInsensitive: true)
                && !(year.map { s.contains(String($0)) } ?? false)
                && !(namedAfter != nil && s.regexMatches(#"named (after|for|in honor)"#, caseInsensitive: true))
        }
        let notable = pool.first { $0.regexMatches(strong, caseInsensitive: true) } ?? (year == nil ? pool.first : nil)

        guard year != nil || namedAfter != nil || notable != nil else { return nil }

        var adult: [String] = [], kid: [String] = []
        if let year, let verb {
            adult.append("It was \(verb == "platted" ? "laid out" : verb) in \(year).")
            let currentYear = Calendar(identifier: .gregorian).component(.year, from: now)
            let ago = Int((Double(currentYear - year) / 10).rounded()) * 10
            kid.append("It started in \(year), about \(ago) years ago!")
        }
        if let namedAfter {
            adult.append("It's named after \(namedAfter).")
            kid.append("It's named after \(namedAfter).")
        }
        if let population {
            let rounded = grouped(roundedPopulation(population))
            adult.append("About \(rounded) people live here.")
            if kid.count < 2 {
                kid.append(population < 2000 ? "Only about \(rounded) people live here. That's a small town!"
                                             : "About \(rounded) people live here.")
            }
        }
        if let notable {
            // Grown-ups only: a "notable" sentence can be about anything, and kids' wording must be safe.
            adult.append(notable)
        }
        return TownFacts(adult: adult.joined(separator: " "), kid: kid.joined(separator: " "))
    }

    static func roundedPopulation(_ n: Int) -> Int {
        let step = n < 1000 ? 50 : n < 10_000 ? 100 : n < 100_000 ? 1000 : 10_000
        return Int((Double(n) / Double(step)).rounded()) * step
    }

    static func grouped(_ n: Int) -> String {
        let digits = String(n)
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return out
    }

    /// Sentences, without splitting on "St." or "Mt.".
    static func sentences(in text: String) -> [String] {
        let collapsed = text.regexReplacing(#"\s+"#, with: " ")
        return collapsed.allMatches(#"[^.!?]+(?:\b(?:St|Mt|Ft|Dr|Jr|Sr|Co|U\.S)\.[^.!?]+)*[.!?]+"#)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

/// Keeps place names from repeating: drops "(CDP)" and ", United States",
/// and says each state only the first time it comes up on a trip.
/// One per trip; used only from the main actor.
public final class GeoTidier: @unchecked Sendable {
    public private(set) var spokenStates: Set<String> = []

    public init() {}

    public func reset() { spokenStates = [] }

    /// `rememberStates: false` tidies without changing what's been said aloud (to prepare audio
    /// ahead of time). `dropSpoken: false` keeps every state in, for text on screen.
    public func tidy(_ text: String, rememberStates: Bool = true, dropSpoken: Bool = true) -> String {
        var t = text.regexReplacing(#"\s*\((CDP|census-designated place)\)"#, with: "", caseInsensitive: true)
            .regexReplacing(#",? United States(?=[ .,]|$)"#, with: "")
        for state in Self.states {
            let pattern = #",\s*"# + NSRegularExpression.escapedPattern(for: state) + #"(?=[\s.,;)]|$)"#
            guard t.regexMatches(pattern) else { continue }
            if spokenStates.contains(state) {
                if dropSpoken { t = t.regexReplacing(pattern, with: "") }
            } else if rememberStates {
                spokenStates.insert(state)
            }
        }
        return t.regexReplacing(#"\s+([.,])"#, with: "$1")
            .regexReplacing(#"\s{2,}"#, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    static let states = ["Alabama", "Alaska", "Arizona", "Arkansas", "California", "Colorado", "Connecticut", "Delaware",
                         "Florida", "Georgia", "Hawaii", "Idaho", "Illinois", "Indiana", "Iowa", "Kansas", "Kentucky",
                         "Louisiana", "Maine", "Maryland", "Massachusetts", "Michigan", "Minnesota", "Mississippi",
                         "Missouri", "Montana", "Nebraska", "Nevada", "New Hampshire", "New Jersey", "New Mexico",
                         "New York", "North Carolina", "North Dakota", "Ohio", "Oklahoma", "Oregon", "Pennsylvania",
                         "Rhode Island", "South Carolina", "South Dakota", "Tennessee", "Texas", "Utah", "Vermont",
                         "Virginia", "Washington", "West Virginia", "Wisconsin", "Wyoming", "District of Columbia"]
}

// MARK: - Small regex helpers (NSRegularExpression, so they also run on Linux)

extension String {
    private func regex(_ pattern: String, _ caseInsensitive: Bool) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private var fullRange: NSRange { NSRange(startIndex..., in: self) }

    func regexMatches(_ pattern: String, caseInsensitive: Bool = false) -> Bool {
        regex(pattern, caseInsensitive)?.firstMatch(in: self, range: fullRange) != nil
    }

    func regexReplacing(_ pattern: String, with template: String, caseInsensitive: Bool = false) -> String {
        guard let re = regex(pattern, caseInsensitive) else { return self }
        return re.stringByReplacingMatches(in: self, range: fullRange, withTemplate: template)
    }

    /// The whole match and each capture group of the first match, or nil.
    func captures(_ pattern: String, caseInsensitive: Bool = false) -> [String?]? {
        guard let m = regex(pattern, caseInsensitive)?.firstMatch(in: self, range: fullRange) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: self).map { String(self[$0]) } }
    }

    func allMatches(_ pattern: String) -> [String] {
        (regex(pattern, false)?.matches(in: self, range: fullRange) ?? []).compactMap {
            Range($0.range, in: self).map { String(self[$0]) }
        }
    }

    /// Everything before the first match of `pattern`, or the whole string.
    func prefix(beforeFirst pattern: String) -> String {
        guard let m = regex(pattern, false)?.firstMatch(in: self, range: fullRange),
              let r = Range(m.range, in: self) else { return self }
        return String(self[..<r.lowerBound])
    }
}
