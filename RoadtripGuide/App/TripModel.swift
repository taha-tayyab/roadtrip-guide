import Foundation
import Observation
import RoadtripCore
import SwiftUI

/// Which screen the driver sees. Only one at a time; changes fade (or don't, with Reduce Motion).
enum DriveScreen: Equatable {
    /// Who's in the car, Start trip.
    case ready
    /// Calm map, the next place and how far off, speed.
    case between
    /// Side arrow, title, progress, Replay and Skip.
    case story
    /// Photo, the whole story, Read more, Save. Parked, or a passenger asked for one story.
    case detail
    /// "Quiet until 3:40", Resume.
    case quiet
    /// No fix for over 10 seconds while moving. One status line; no left or right.
    case weakSignal
    /// Recap: stories, miles, saved places.
    case ended
}

/// A place someone tapped Save on.
struct SavedPlace: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var coordinate: Coordinate?
    var url: URL?
    var savedAt: Date
}

/// Ties it together: location fix → nearby POIs → trigger engine → spoken narration.
@MainActor
@Observable
final class TripModel {
    /// One model for the app, its Siri phrases and its Live Activity.
    static let shared = TripModel()

    let preferences = PreferencesStore()
    let location = LocationService()
    let narrator = Narrator()
    let repository = POIRepository()
    let voice = VoiceService()
    let pronunciations = PronunciationStore()

    private(set) var isActive = false
    private(set) var current: Narration?
    private(set) var log: [Narration] = []
    /// Stories stay quiet until this time (the Quiet button).
    private(set) var quietUntil: Date?
    /// Name of the recorded drive being replayed, if any.
    private(set) var replayingDrive: String?
    /// Moving, stopped at a light, or parked (stopped a minute or more).
    private(set) var motion: MotionTracker.Motion = .parked
    /// The next place with a story, and when the car gets there.
    private(set) var upcoming: (title: String, at: Date)?
    /// True while a story (not the greeting or a notice) is being read.
    private(set) var isTellingStory = false
    /// Places tapped Save on, newest first. Kept across trips.
    private(set) var saved: [SavedPlace] = []
    /// Set when a trip ends, until the recap is closed.
    private(set) var recap: TripRecap?
    /// A passing message, e.g. "Nothing nearby I know about yet."
    private(set) var notice: (text: String, until: Date)?
    /// Ticks once a second, for weak-signal checks and the clock.
    private(set) var now = Date()

    /// "I'm a passenger: show more" opens the detail for this story only.
    private var passengerStoryID: UUID?
    /// Closed the parked detail for this story; don't reopen it until the next one.
    private var detailClosedFor: UUID?
    /// A story whose audio is being made right now (a second or two, when it wasn't ready ahead).
    @ObservationIgnored private var preparingID: UUID?

    /// Places already told on this trip. They won't come up again, even on the drive home,
    /// until someone starts a new trip.
    var heardCount: Int { engine.announced.count }

    @ObservationIgnored private var engine = TriggerEngine()
    @ObservationIgnored private var motionTracker = MotionTracker()
    /// Remembers which states have been named this trip.
    @ObservationIgnored private let tidier = GeoTidier()
    @ObservationIgnored private let recorder = DriveRecorder()
    @ObservationIgnored private let liveActivity = LiveActivityController()
    /// The real trip's memory, set aside while a recorded drive replays.
    @ObservationIgnored private var savedEngine: TriggerEngine?
    @ObservationIgnored private var savedLog: [Narration] = []
    /// The place being told about now, for rechecking after an interruption.
    @ObservationIgnored private var currentPOI: POI?
    /// Recorded clip lengths and sentence starts, bundled from docs/audio/timings.json.
    @ObservationIgnored private let timings: [String: ClipTiming] = TripModel.loadTimings()
    @ObservationIgnored private var tripStartedAt: Date?
    @ObservationIgnored private var meters: Double = 0
    @ObservationIgnored private var previousState: VehicleState?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    private static let tripKey = "trip.v1"
    private static let savedKey = "saved.v1"
    /// End the trip after the car has been parked this long.
    private static let autoEndAfter: TimeInterval = 2 * 3600
    /// No fix for this long while moving means weak GPS.
    private static let staleAfter: TimeInterval = 10

    private struct SavedTrip: Codable {
        var announced: [String: Date]
        var log: [Narration]
        var startedAt: Date?
        var meters: Double?
    }

    private init() {
        location.onUpdate = { [weak self] state in self?.handle(state) }
        narrator.timings = timings
        narrator.generatedClip = { [weak self] name in self?.voice.clip(name) }
        // The gap before the next story starts when this one ends (E6).
        narrator.onFinished = { [weak self] in
            guard let self else { return }
            self.isTellingStory = false
            self.passengerStoryID = nil
            self.updateLiveActivity()
            guard self.currentPOI != nil else { return }   // not for the greeting or a replay
            self.engine.finished(at: self.location.lastState?.timestamp ?? Date())
            self.currentPOI = nil
        }
        // After a navigation prompt or call: finish the story only if the place is still ahead (E5).
        narrator.shouldResume = { [weak self] in
            guard let self, let poi = self.currentPOI, let state = self.location.lastState else { return true }
            return self.engine.recheck(poi, state: state) != nil
        }
        if let data = UserDefaults.standard.data(forKey: Self.tripKey),
           let trip = try? JSONDecoder().decode(SavedTrip.self, from: data) {
            engine.restore(announced: trip.announced)
            log = trip.log
            tripStartedAt = trip.startedAt
            meters = trip.meters ?? 0
        }
        if let data = UserDefaults.standard.data(forKey: Self.savedKey),
           let places = try? JSONDecoder().decode([SavedPlace].self, from: data) {
            saved = places
        }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
    }

    // MARK: - What to show

    var screen: DriveScreen {
        if recap != nil { return .ended }
        guard isActive else { return .ready }
        if let current {
            if passengerStoryID == current.id && isTellingStory { return .detail }
            if motion == .parked && detailClosedFor != current.id { return .detail }
        }
        if isTellingStory { return .story }
        if quietUntil != nil { return .quiet }
        if isSignalWeak { return .weakSignal }
        return .between
    }

    /// No usable fix for over 10 seconds while the car was moving (a parked phone gets few fixes,
    /// which is fine), or none at all since the trip started.
    var isSignalWeak: Bool {
        guard isActive else { return false }
        guard let fixAt = location.lastFixAt else {
            return now.timeIntervalSince(tripStartedAt ?? now) > Self.staleAfter
        }
        return now.timeIntervalSince(fixAt) > Self.staleAfter && motion == .moving
    }

    /// Where a place is right now, in degrees from straight ahead (positive = to the right), for
    /// the arrow on the story card. Nil when the direction of travel isn't known.
    func liveBearing(to place: Coordinate) -> Double? {
        guard !isSignalWeak, let state = location.lastState, let direction = engine.direction(for: state)
        else { return nil }
        return Geo.normalize180(Geo.bearing(from: state.coordinate, to: place) - direction)
    }

    /// "Next: Fort McHenry, in about 6 min", or nil.
    var upcomingText: String? {
        guard let upcoming else { return nil }
        let seconds = upcoming.at.timeIntervalSince(now)
        guard seconds > -30 else { return nil }
        return "Next: \(upcoming.title), \(TriggerEngine.upcomingPhrase(seconds: max(0, seconds)))"
    }

    var noticeText: String? {
        guard let notice, notice.until > now else { return nil }
        return notice.text
    }

    func isSaved(_ poiID: String) -> Bool { saved.contains { $0.id == poiID } }

    // MARK: - Trip

    /// Starts listening. `newTrip` forgets which places were already told.
    func start(newTrip: Bool = false) {
        if newTrip { forgetTrip() }
        if tripStartedAt == nil {
            tripStartedAt = Date()
            meters = 0
        }
        recap = nil
        beginTrip()
        recorder.begin()
        location.start()
        liveActivity.start(activityState())
    }

    /// End trip: stop, and show the recap.
    func endTrip() {
        let isReplay = replayingDrive != nil
        let started = tripStartedAt ?? .distantPast
        stop()
        guard !isReplay else { return }
        let stories = log.filter { $0.timestamp >= started }.reversed().map { $0.displayTitle ?? $0.title }
        recap = TripRecap(stories: Array(stories), meters: meters,
                          saved: saved.filter { $0.savedAt >= started }.reversed().map(\.title))
    }

    func stop() {
        cancelPreparing()
        isActive = false
        isTellingStory = false
        quietUntil = nil
        upcoming = nil
        passengerStoryID = nil
        narrator.stop()
        location.stop()
        recorder.finish()
        liveActivity.end()
        if replayingDrive != nil {
            replayingDrive = nil
            if let savedEngine { engine = savedEngine }
            savedEngine = nil
            log = savedLog
            current = log.first
        }
        save()
    }

    func closeRecap() {
        recap = nil
    }

    /// Clears the list of places already told, and the trip log.
    func forgetTrip() {
        let config = engine.config
        engine = TriggerEngine(config: config)
        repository.forgetTripPlaces()
        log = []
        current = nil
        tripStartedAt = nil
        meters = 0
        save()
    }

    /// Plays a recorded drive through the guide, `speedFactor` times faster. Uses a fresh memory,
    /// so a replay neither repeats nor uses up the real trip's stories.
    func replayDrive(_ url: URL, speedFactor: Double) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let states = GPX.states(from: GPX.densify(GPX.parse(text)))
        guard !states.isEmpty else { return }
        if isActive { stop() }
        recap = nil
        savedEngine = engine
        savedLog = log
        engine = TriggerEngine(config: engine.config)
        log = []
        current = nil
        replayingDrive = url.deletingPathExtension().lastPathComponent
        beginTrip()
        liveActivity.start(activityState())
        location.replay(states, speedFactor: speedFactor,
                        pauseWhile: { [weak self] in self?.narrator.isSpeaking ?? false },
                        onFinish: { [weak self] in self?.stop() })
    }

    // MARK: - The four driving controls

    func replay() {
        guard let current else { return }
        tell(current, poi: nil)
    }

    /// Replays any story from the trip log.
    func replay(_ narration: Narration) {
        current = narration
        tell(narration, poi: nil)
    }

    func skip() {
        cancelPreparing()
        narrator.stop()
    }

    func quiet(minutes: Int) {
        quietUntil = Date().addingTimeInterval(Double(minutes) * 60)
        cancelPreparing()
        narrator.stop()
        updateLiveActivity()
    }

    func resume() {
        quietUntil = nil
        updateLiveActivity()
    }

    /// "What's around here?": the best story nearby right now, without waiting for the usual gap.
    func whatsAround() {
        guard isActive, let state = location.lastState else {
            say(notice: "I don't know where we are yet.")
            return
        }
        quietUntil = nil
        let prefs = preferences.value
        guard let trigger = engine.onDemand(state: state, pois: repository.pois, preferences: prefs) else {
            say(notice: "Nothing nearby I know about yet.")
            return
        }
        let composer = NarrationComposer(preferences: prefs, tidier: tidier)
        let narration = composer.compose(trigger, at: state.timestamp)
        log.insert(narration, at: 0)
        current = narration
        tell(narration, poi: trigger.poi)
        save()
    }

    // MARK: - Detail, saving

    /// "I'm a passenger: show more": the full detail for this story, closing when it ends.
    func showMore() {
        passengerStoryID = current?.id
    }

    func closeDetail() {
        passengerStoryID = nil
        detailClosedFor = current?.id
    }

    func toggleSaved(_ n: Narration) {
        if let i = saved.firstIndex(where: { $0.id == n.poiID }) {
            saved.remove(at: i)
        } else {
            saved.insert(SavedPlace(id: n.poiID, title: n.displayTitle ?? n.title, coordinate: n.coordinate,
                                    url: n.sourceURL, savedAt: Date()), at: 0)
        }
        storeSaved()
    }

    func unsave(at offsets: IndexSet) {
        saved.remove(atOffsets: offsets)
        storeSaved()
    }

    private func storeSaved() {
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: Self.savedKey)
        }
    }

    func previewVoice() {
        narrator.rate = preferences.value.speechRate
        narrator.say("Coming up on your right, in about half a mile: something worth seeing.")
    }

    /// Asks the voice server for a sample and plays it. Returns false if the server can't be reached.
    func testVoiceServer() async -> Bool {
        let text = "This is the Roadtrip Guide voice. Stories from Wikipedia will sound just like this."
        guard let name = await voice.prepare(text: text, speed: 1.0) else { return false }
        narrator.say(text, clips: [name])
        return true
    }

    // MARK: - Internals

    private func beginTrip() {
        isActive = true
        isTellingStory = false
        quietUntil = nil
        upcoming = nil
        motionTracker = MotionTracker()
        motion = .parked
        previousState = nil
        detailClosedFor = current?.id
        tidier.reset()
        narrator.rate = preferences.value.speechRate
        let kid = preferences.value.effectiveWording != .grownUps
        narrator.say(kid ? "Road trip guide is ready! Keep your eyes peeled."
                         : "Roadtrip Guide is on. I'll point things out as we go.",
                     clips: [kid ? "greet.k" : "greet.a"])
    }

    /// Plays a story in one voice (A3): its recording, or its generated audio. Audio prepared ahead
    /// plays at once; otherwise it's made now, waiting up to 5 seconds. Offline, or with no voice
    /// server, the phone's voice reads it. Names go through the pronunciation list (A4).
    private func tell(_ narration: Narration, poi: POI?) {
        cancelPreparing()
        currentPOI = poi
        isTellingStory = true
        var n = narration
        guard n.clips == nil, let texts = segmentTexts(n) else { play(n); return }
        let speed = Self.voiceSpeed(n)
        let cached = texts.compactMap { voice.cached(text: $0, speed: speed) }
        if cached.count == texts.count {
            n.clips = cached
            play(n)
            return
        }
        guard voice.isConfigured else { play(n); return }
        let story = n
        preparingID = story.id
        updateLiveActivity()
        Task { [weak self] in
            guard let self else { return }
            let names = await self.voice.prepareAll(texts, speed: speed, timeout: 5)
            guard self.preparingID == story.id else { return }   // skipped, quieted or replaced meanwhile
            self.preparingID = nil
            var ready = story
            ready.clips = names
            self.play(ready)
        }
    }

    private func play(_ n: Narration) {
        if let i = log.firstIndex(where: { $0.id == n.id }) { log[i] = n }
        if current?.id == n.id { current = n }
        narrator.rate = preferences.value.speechRate
        narrator.say(pronunciations.apply(to: n.text), clips: n.clips)
        isTellingStory = true
        updateLiveActivity()
        if replayingDrive == nil { save() }
    }

    private func cancelPreparing() {
        guard preparingID != nil else { return }
        preparingID = nil
        isTellingStory = false
    }

    /// The pieces of a story without a recording, as the voice should say them.
    private func segmentTexts(_ n: Narration) -> [String]? {
        n.segments.map { $0.map { pronunciations.apply(to: $0) } }
    }

    /// Kids' wording is read a little slower, as in the recordings.
    private static func voiceSpeed(_ n: Narration) -> Double { n.kidVoice == true ? 0.95 : 1.0 }

    /// Makes the audio for the next few places about 6 minutes before they come up, so each story
    /// starts on time in the same voice as the recordings.
    private func prepareAhead(_ state: VehicleState, _ prefs: UserPreferences) {
        guard voice.isConfigured else { return }
        let composer = NarrationComposer(preferences: prefs, tidier: tidier)
        for next in engine.upcomingList(state: state, pois: repository.pois, preferences: prefs, limit: 3)
        where next.poi.source != .curated {
            let n = composer.compose(engine.previewTrigger(for: next.poi, state: state), at: state.timestamp, preview: true)
            guard let texts = segmentTexts(n) else { continue }
            let speed = Self.voiceSpeed(n)
            for text in texts where voice.cached(text: text, speed: speed) == nil {
                Task { await voice.prepare(text: text, speed: speed) }
            }
        }
    }

    private func say(notice text: String) {
        notice = (text, Date().addingTimeInterval(6))
        guard !isTellingStory else { return }
        narrator.rate = preferences.value.speechRate
        narrator.say(text)
    }

    private func tick() {
        now = Date()
        guard isActive else { return }
        // The phone gets few fixes while parked: stopped with no new fix still counts toward parked.
        if let last = location.lastState, let fixAt = location.lastFixAt,
           now.timeIntervalSince(fixAt) > 3, last.speed < motionTracker.movingSpeed {
            var still = last
            still.speed = 0
            still.timestamp = now
            motion = motionTracker.update(still)
        }
        if let quietUntil, now >= quietUntil {
            self.quietUntil = nil
            updateLiveActivity()
        }
        if replayingDrive == nil, motion == .parked, motionTracker.stoppedFor(at: now) >= Self.autoEndAfter {
            endTrip()
        }
    }

    private func handle(_ state: VehicleState) {
        let prefs = preferences.value
        Task { await repository.refreshIfNeeded(state: state, preferences: prefs) }

        guard isActive else { return }
        if replayingDrive == nil { recorder.add(state) }
        var wallClock = state
        wallClock.timestamp = Date()
        motion = motionTracker.update(wallClock)
        if let previousState {
            let step = Geo.distance(previousState.coordinate, state.coordinate)
            if step < 2000 { meters += step }   // ignore jumps (a replay starting, a bad fix)
        }
        previousState = state
        engine.config.wikipediaReachCap = repository.isDense ? 300 : nil
        engine.observe(state)
        updateUpcoming(state, prefs)
        prepareAhead(state, prefs)

        if let quietUntil {
            guard Date() >= quietUntil else { return }
            self.quietUntil = nil
        }
        guard !narrator.isSpeaking, preparingID == nil else { return }

        engine.config.minGapSeconds = prefs.frequency.minGapSeconds
        let composer = NarrationComposer(preferences: prefs, tidier: tidier)
        let timings = self.timings
        // Each story starts early enough for its own length (E1).
        guard let trigger = engine.next(state: state, pois: repository.pois, preferences: prefs,
                                        storySeconds: { composer.estimatedSeconds(for: $0, timings: timings) })
        else { return }

        let narration = composer.compose(trigger, at: state.timestamp)
        current = narration
        log.insert(narration, at: 0)
        tell(narration, poi: trigger.poi)
        if replayingDrive == nil { save() }
    }

    private func updateUpcoming(_ state: VehicleState, _ prefs: UserPreferences) {
        if let next = engine.upcoming(state: state, pois: repository.pois, preferences: prefs) {
            upcoming = (next.poi.displayTitle, Date().addingTimeInterval(next.seconds))
        } else if motion == .moving {
            upcoming = nil
        }
        updateLiveActivity()
    }

    private func activityState() -> TripActivityAttributes.ContentState {
        if let current, isTellingStory {
            let crossing = current.isCrossing == true
            let side = isSignalWeak ? nil : current.side
            return .init(title: current.displayTitle ?? current.title,
                         line: SideArrow.words(side: side, isCrossing: crossing),
                         arrow: crossing ? nil : Self.arrow(for: side), isPlaying: true)
        }
        if let quietUntil {
            return .init(title: "Quiet", line: "Until \(Format.time(quietUntil))", arrow: nil, isPlaying: false)
        }
        if let upcoming {
            let minutes = Int((upcoming.at.timeIntervalSince(Date()) / 60).rounded())
            return .init(title: upcoming.title, line: minutes <= 1 ? "Next, coming up" : "Next, in about \(minutes) min",
                         arrow: nil, isPlaying: false)
        }
        return .init(title: "Roadtrip Guide", line: "Listening for places", arrow: nil, isPlaying: false)
    }

    private static func arrow(for side: Side?) -> TripActivityAttributes.ContentState.Arrow? {
        switch side {
        case .left: .left
        case .right: .right
        case .ahead: .ahead
        default: nil
        }
    }

    private func updateLiveActivity() {
        guard isActive else { return }
        liveActivity.update(activityState())
    }

    private static func loadTimings() -> [String: ClipTiming] {
        guard let url = Bundle.main.url(forResource: "timings", withExtension: "json", subdirectory: "audio"),
              let data = try? Data(contentsOf: url),
              let timings = try? JSONDecoder().decode([String: ClipTiming].self, from: data) else { return [:] }
        return timings
    }

    private func save() {
        guard replayingDrive == nil else { return }
        let trip = SavedTrip(announced: engine.announced, log: Array(log.prefix(300)),
                             startedAt: tripStartedAt, meters: meters)
        if let data = try? JSONEncoder().encode(trip) {
            UserDefaults.standard.set(data, forKey: Self.tripKey)
        }
    }
}
