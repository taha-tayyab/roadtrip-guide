import Foundation
import Observation
import RoadtripCore

/// Ties it together: location fix → nearby POIs → trigger engine → spoken narration.
@MainActor
@Observable
final class TripModel {
    let preferences = PreferencesStore()
    let location = LocationService()
    let narrator = Narrator()
    let repository = POIRepository()

    private(set) var isActive = false
    private(set) var current: Narration?
    private(set) var log: [Narration] = []
    /// Stories stay quiet until this time (the Quiet button).
    private(set) var quietUntil: Date?
    /// Name of the recorded drive being replayed, if any.
    private(set) var replayingDrive: String?

    /// Places already told on this trip. They won't come up again, even on the drive home,
    /// until someone starts a new trip.
    var heardCount: Int { engine.announced.count }

    @ObservationIgnored private var engine = TriggerEngine()
    /// Remembers which states have been named this trip.
    @ObservationIgnored private let tidier = GeoTidier()
    @ObservationIgnored private let recorder = DriveRecorder()
    /// The real trip's memory, set aside while a recorded drive replays.
    @ObservationIgnored private var savedEngine: TriggerEngine?
    @ObservationIgnored private var savedLog: [Narration] = []
    /// The place being told about now, for rechecking after an interruption.
    @ObservationIgnored private var currentPOI: POI?
    /// Recorded clip lengths and sentence starts, bundled from docs/audio/timings.json.
    @ObservationIgnored private let timings: [String: ClipTiming] = TripModel.loadTimings()

    private static let tripKey = "trip.v1"

    private struct SavedTrip: Codable {
        var announced: [String: Date]
        var log: [Narration]
    }

    init() {
        location.onUpdate = { [weak self] state in self?.handle(state) }
        narrator.timings = timings
        // The gap before the next story starts when this one ends (E6).
        narrator.onFinished = { [weak self] in
            guard let self, self.currentPOI != nil else { return }   // not for the greeting or a replay
            self.engine.finished(at: self.location.lastState?.timestamp ?? Date())
            self.currentPOI = nil
        }
        // After a navigation prompt or call: finish the story only if the place is still ahead (E5).
        narrator.shouldResume = { [weak self] in
            guard let self, let poi = self.currentPOI, let state = self.location.lastState else { return true }
            return self.engine.recheck(poi, state: state) != nil
        }
        if let data = UserDefaults.standard.data(forKey: Self.tripKey),
           let saved = try? JSONDecoder().decode(SavedTrip.self, from: data) {
            engine.restore(announced: saved.announced)
            log = saved.log
        }
    }

    /// Starts listening. `newTrip` forgets which places were already told.
    func start(newTrip: Bool = false) {
        if newTrip { forgetTrip() }
        beginTrip()
        recorder.begin()
        location.start()
    }

    func stop() {
        isActive = false
        quietUntil = nil
        narrator.stop()
        location.stop()
        recorder.finish()
        if replayingDrive != nil {
            replayingDrive = nil
            if let savedEngine { engine = savedEngine }
            savedEngine = nil
            log = savedLog
            current = log.first
        }
        save()
    }

    /// Clears the list of places already told, and the trip log.
    func forgetTrip() {
        let config = engine.config
        engine = TriggerEngine(config: config)
        log = []
        current = nil
        save()
    }

    /// Plays a recorded drive through the guide, `speedFactor` times faster. Uses a fresh memory,
    /// so a replay neither repeats nor uses up the real trip's stories.
    func replayDrive(_ url: URL, speedFactor: Double) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let states = GPX.states(from: GPX.densify(GPX.parse(text)))
        guard !states.isEmpty else { return }
        if isActive { stop() }
        savedEngine = engine
        savedLog = log
        engine = TriggerEngine(config: engine.config)
        log = []
        current = nil
        replayingDrive = url.deletingPathExtension().lastPathComponent
        beginTrip()
        location.replay(states, speedFactor: speedFactor,
                        pauseWhile: { [weak self] in self?.narrator.isSpeaking ?? false },
                        onFinish: { [weak self] in self?.stop() })
    }

    func replay() {
        guard let current else { return }
        narrator.say(current.text, clips: current.clips)
    }

    func skip() {
        narrator.stop()
    }

    func quiet(minutes: Int) {
        quietUntil = Date().addingTimeInterval(Double(minutes) * 60)
        narrator.stop()
    }

    func resume() {
        quietUntil = nil
    }

    func previewVoice() {
        narrator.rate = preferences.value.speechRate
        narrator.say("Coming up on your right, in about half a mile: something worth seeing.")
    }

    private func beginTrip() {
        isActive = true
        quietUntil = nil
        tidier.reset()
        narrator.rate = preferences.value.speechRate
        let kid = preferences.value.ageBand.usesKidText
        narrator.say(kid ? "Road trip guide is ready! Keep your eyes peeled."
                         : "Roadtrip Guide is on. I'll point things out as we go.",
                     clips: [kid ? "greet.k" : "greet.a"])
    }

    private func handle(_ state: VehicleState) {
        let prefs = preferences.value
        Task { await repository.refreshIfNeeded(state: state, preferences: prefs) }

        guard isActive else { return }
        if replayingDrive == nil { recorder.add(state) }
        engine.observe(state)
        if let quietUntil {
            guard Date() >= quietUntil else { return }
            self.quietUntil = nil
        }
        guard !narrator.isSpeaking else { return }

        engine.config.minGapSeconds = prefs.frequency.minGapSeconds
        let composer = NarrationComposer(preferences: prefs, tidier: tidier)
        let timings = self.timings
        // Each story starts early enough for its own length (E1).
        guard let trigger = engine.next(state: state, pois: repository.pois, preferences: prefs,
                                        storySeconds: { composer.estimatedSeconds(for: $0, timings: timings) })
        else { return }

        let narration = composer.compose(trigger, at: state.timestamp)
        current = narration
        currentPOI = trigger.poi
        log.insert(narration, at: 0)
        narrator.rate = prefs.speechRate
        narrator.say(narration.text, clips: narration.clips)
        if replayingDrive == nil { save() }
    }

    private static func loadTimings() -> [String: ClipTiming] {
        guard let url = Bundle.main.url(forResource: "timings", withExtension: "json", subdirectory: "audio"),
              let data = try? Data(contentsOf: url),
              let timings = try? JSONDecoder().decode([String: ClipTiming].self, from: data) else { return [:] }
        return timings
    }

    private func save() {
        guard replayingDrive == nil else { return }
        let trip = SavedTrip(announced: engine.announced, log: Array(log.prefix(300)))
        if let data = try? JSONEncoder().encode(trip) {
            UserDefaults.standard.set(data, forKey: Self.tripKey)
        }
    }
}
