import ActivityKit
import Foundation

/// Keeps one Live Activity up to date while a trip runs: the lock screen, the Dynamic Island,
/// and (iOS 26+) the CarPlay dashboard, through the widget's small family.
@MainActor
final class LiveActivityController {
    private var activity: Activity<TripActivityAttributes>?
    private var lastState: TripActivityAttributes.ContentState?

    func start(_ state: TripActivityAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end()
        do {
            activity = try Activity.request(attributes: TripActivityAttributes(startedAt: Date()),
                                            content: .init(state: state, staleDate: nil))
            lastState = state
        } catch {
            print("Live Activity not started: \(error.localizedDescription)")
        }
    }

    /// Sends only real changes, so the system's update budget isn't wasted.
    func update(_ state: TripActivityAttributes.ContentState) {
        guard let activity, state != lastState else { return }
        lastState = state
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    func end() {
        guard let activity else { return }
        self.activity = nil
        lastState = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
