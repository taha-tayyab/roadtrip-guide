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

    // MARK: - When a development install stops opening

    /// When this install's signing profile runs out: 7 days after installing with a free Apple
    /// account, a year with a paid one. Nil in the simulator and in App Store builds, which
    /// carry no profile.
    static let expiresAt: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expiration(inProfile: data)
    }()

    /// The profile is a signed envelope around a plain XML plist: read the plist out of it.
    static func expiration(inProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }

    /// Whole days left, rounded down; nil when there's no profile.
    static func daysLeft(now: Date = .now) -> Int? {
        expiresAt.map { Int(floor($0.timeIntervalSince(now) / 86_400)) }
    }

    /// "Expires in 5 days, on Tue, Jan 5 at 9:12 AM", or nil when there's no profile.
    static func expiryText(now: Date = .now) -> String? {
        guard let expiresAt, let days = daysLeft(now: now) else { return nil }
        let when = expiresAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
        switch days {
        case ..<0: return "Expired \(when)"
        case 0: return "Expires today, \(when)"
        case 1: return "Expires tomorrow, \(when)"
        default: return "Expires in \(days) days, on \(when)"
        }
    }

    private static func value(_ key: String) -> String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: key) as? String, !s.isEmpty else { return nil }
        return s
    }
}
