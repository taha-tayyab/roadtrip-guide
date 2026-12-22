import Foundation
import Observation
import RoadtripCore

/// How to say names (A4): the list bundled with the app (Resources/pronunciations.json, also used
/// for the recorded clips) plus the user's own additions and changes, editable in Preferences.
@MainActor
@Observable
final class PronunciationStore {
    let bundled: Pronunciations
    /// The user's entries. An empty value hides a bundled entry.
    private(set) var mine: Pronunciations {
        didSet { save() }
    }

    private static let key = "pronunciations.v1"

    init() {
        if let url = Bundle.main.url(forResource: "pronunciations", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode(Pronunciations.self, from: data) {
            bundled = list
        } else {
            bundled = Pronunciations()
        }
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let list = try? JSONDecoder().decode(Pronunciations.self, from: data) {
            mine = list
        } else {
            mine = Pronunciations()
        }
    }

    var effective: Pronunciations { bundled.merging(mine) }

    /// Every entry in use, sorted by name.
    var entries: [(written: String, said: String)] {
        effective.entries.map { ($0.key, $0.value) }.sorted { $0.written.localizedCaseInsensitiveCompare($1.written) == .orderedAscending }
    }

    func apply(to text: String) -> String { effective.apply(to: text) }

    func set(_ written: String, said: String) {
        let w = written.trimmingCharacters(in: .whitespaces)
        let s = said.trimmingCharacters(in: .whitespaces)
        guard !w.isEmpty, !s.isEmpty else { return }
        mine.entries[w] = s
    }

    func remove(_ written: String) {
        // Hide a bundled entry; drop one of the user's own.
        if bundled.entries[written] != nil { mine.entries[written] = "" } else { mine.entries[written] = nil }
    }

    func resetToBundled() {
        mine = Pronunciations()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(mine) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
