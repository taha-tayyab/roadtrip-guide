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

    @ObservationIgnored private var engine = TriggerEngine()
    /// Remembers which states have been named this trip.
    @ObservationIgnored private let tidier = GeoTidier()

    init() {
        location.onUpdate = { [weak self] state in self?.handle(state) }
    }

    func start() {
        isActive = true
        engine.reset()
        tidier.reset()
        narrator.rate = preferences.value.speechRate
        location.start()
        narrator.speak(preferences.value.ageBand.usesKidText
                       ? "Road trip guide is ready! Keep your eyes peeled."
                       : "Roadtrip Guide is on. I'll point things out as we go.")
    }

    func stop() {
        isActive = false
        narrator.stop()
        location.stop()
    }

    func replay() {
        guard let current else { return }
        narrator.speak(current.text)
    }

    func skip() {
        narrator.stop()
    }

    func previewVoice() {
        narrator.rate = preferences.value.speechRate
        narrator.speak("Coming up on your right, in about half a mile: something worth seeing.")
    }

    private func handle(_ state: VehicleState) {
        let prefs = preferences.value
        Task { await repository.refreshIfNeeded(state: state, preferences: prefs) }

        guard isActive, !narrator.isSpeaking else { return }

        engine.config.minGapSeconds = prefs.frequency.minGapSeconds
        engine.config.leadTimeSeconds = prefs.leadTimeSeconds
        guard let trigger = engine.next(state: state, pois: repository.pois, preferences: prefs) else { return }

        let narration = NarrationComposer(preferences: prefs, tidier: tidier).compose(trigger, at: state.timestamp)
        current = narration
        log.insert(narration, at: 0)
        narrator.rate = prefs.speechRate
        narrator.speak(narration.text)
    }
}
