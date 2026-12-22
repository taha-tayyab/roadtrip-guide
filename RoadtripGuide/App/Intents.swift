import AppIntents

/// Hands-free controls: "Hey Siri, replay that in Roadtrip Guide". Each phrase must include the
/// app's name (Apple's rule for App Shortcuts), and each works without opening the app.

struct ReplayStoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Replay the story"
    static let description = IntentDescription("Plays the last story again.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trip = TripModel.shared
        guard trip.current != nil else { return .result(dialog: "There's no story to replay yet.") }
        trip.replay()
        return .result(dialog: "Replaying.")
    }
}

struct SkipStoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Skip the story"
    static let description = IntentDescription("Stops the story that's playing.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        TripModel.shared.skip()
        return .result(dialog: "Skipped.")
    }
}

struct QuietIntent: AppIntent {
    static let title: LocalizedStringResource = "Be quiet for a while"
    static let description = IntentDescription("No stories for 30 minutes, or as long as you say.")

    @Parameter(title: "Minutes", default: 30, inclusiveRange: (5, 240))
    var minutes: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let trip = TripModel.shared
        guard trip.isActive else { return .result(dialog: "No trip is running.") }
        trip.quiet(minutes: minutes)
        return .result(dialog: "Quiet until \(Format.time(trip.quietUntil ?? Date())).")
    }
}

struct WhatsAroundIntent: AppIntent {
    static let title: LocalizedStringResource = "What's around here?"
    static let description = IntentDescription("Tells the best story nearby right now.")

    @MainActor
    func perform() async throws -> some IntentResult {
        TripModel.shared.whatsAround()
        return .result()
    }
}

struct RoadtripShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ReplayStoryIntent(),
                    phrases: ["Replay that in \(.applicationName)",
                              "\(.applicationName) replay",
                              "Say that again in \(.applicationName)"],
                    shortTitle: "Replay", systemImageName: "arrow.counterclockwise")
        AppShortcut(intent: SkipStoryIntent(),
                    phrases: ["Skip this in \(.applicationName)",
                              "\(.applicationName) skip"],
                    shortTitle: "Skip", systemImageName: "forward.fill")
        AppShortcut(intent: QuietIntent(),
                    phrases: ["Quiet \(.applicationName)",
                              "Make \(.applicationName) quiet",
                              "\(.applicationName) be quiet"],
                    shortTitle: "Quiet", systemImageName: "moon.zzz")
        AppShortcut(intent: WhatsAroundIntent(),
                    phrases: ["What's around here in \(.applicationName)",
                              "Ask \(.applicationName) what's around here"],
                    shortTitle: "What's around here?", systemImageName: "binoculars")
    }
}
