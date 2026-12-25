import Foundation

/// Which build this is: the commit and when it was built, stamped into Info.plist by the
/// "Stamp build" script in project.yml. Shown at the bottom of Preferences.
enum BuildInfo {
    static var commit: String { value("RoadtripCommit") ?? "unknown" }
    static var builtAt: Date? {
        value("RoadtripBuildDate").flatMap { try? Date($0, strategy: .iso8601) }
    }

    /// "f5a0cc9 · Dec 25, 2026 at 10:42 AM"; a "+" after the commit means it had uncommitted changes.
    static var line: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let date = builtAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "date unknown"
        return [version.map { "v\($0)" }, commit, date].compactMap { $0 }.joined(separator: " · ")
    }

    private static func value(_ key: String) -> String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: key) as? String, !s.isEmpty else { return nil }
        return s
    }
}
