import ActivityKit
import Foundation

/// What the lock screen, Dynamic Island and CarPlay dashboard show during a trip.
/// Compiled into both the app and the widget extension.
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// The story playing, or the next place coming up.
        var title: String
        /// "On your left", "Coming up", "Next, in about 6 min", "Quiet until 3:40"…
        var line: String
        /// left, right or ahead while a story plays; nil otherwise (or with weak GPS).
        var arrow: Arrow?
        var isPlaying: Bool

        enum Arrow: String, Codable, Hashable {
            case left, right, ahead

            var symbol: String {
                switch self {
                case .left: "arrow.left"
                case .right: "arrow.right"
                case .ahead: "arrow.up"
                }
            }
        }
    }

    var startedAt: Date
}
