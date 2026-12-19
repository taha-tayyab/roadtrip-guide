import Foundation
import Observation
import RoadtripCore

/// Persists `UserPreferences` to UserDefaults.
@MainActor
@Observable
final class PreferencesStore {
    private static let key = "preferences.v1"
    private static let onboardedKey = "hasOnboarded"

    var value: UserPreferences {
        didSet { save() }
    }

    var hasOnboarded: Bool {
        didSet { UserDefaults.standard.set(hasOnboarded, forKey: Self.onboardedKey) }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(UserPreferences.self, from: data) {
            value = saved
        } else {
            value = UserPreferences()
        }
        hasOnboarded = UserDefaults.standard.bool(forKey: Self.onboardedKey)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
