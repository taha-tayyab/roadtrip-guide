import Foundation

/// How to say names the voices get wrong ("Schuylkill" → "Skookill"). Applied to everything spoken,
/// recorded or not, never to what's shown on screen. Whole words only, longest names first, so
/// "Havre de Grace" wins over any shorter entry inside it.
public struct Pronunciations: Codable, Equatable, Sendable {
    /// Written name → how to spell it for a voice.
    public var entries: [String: String]

    public init(_ entries: [String: String] = [:]) {
        self.entries = entries
    }

    public init(from decoder: Decoder) throws {
        entries = try decoder.singleValueContainer().decode([String: String].self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(entries)
    }

    /// The bundled list with the user's own changes on top. An empty value removes a bundled entry.
    public func merging(_ overrides: Pronunciations) -> Pronunciations {
        var merged = entries
        for (written, said) in overrides.entries {
            merged[written] = said.isEmpty ? nil : said
        }
        return Pronunciations(merged)
    }

    /// One pass over the text, so a replacement is never changed again by a shorter entry.
    public func apply(to text: String) -> String {
        let names = entries.keys.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        guard !names.isEmpty else { return text }
        let alternatives = names.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        guard let re = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])(?:"# + alternatives + #")(?![\p{L}\p{N}])"#)
        else { return text }
        let source = text as NSString
        var out = ""
        var last = 0
        for match in re.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            out += source.substring(with: NSRange(location: last, length: match.range.location - last))
            let written = source.substring(with: match.range)
            out += entries[written] ?? written
            last = match.range.location + match.range.length
        }
        return out + source.substring(from: last)
    }
}
