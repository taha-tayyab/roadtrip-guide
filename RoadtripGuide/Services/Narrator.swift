import AVFoundation
import Observation
import RoadtripCore

/// Speaks narrations aloud: recorded or generated clips when the app has them, otherwise the
/// phone's voice.
///
/// - Over Bluetooth and CarPlay, plays half a second of silence first, so the car's audio has
///   woken up before the first word (A5).
/// - Lowers music or podcasts while talking, then lets them come back up (A1), and keeps
///   working with the screen locked (UIBackgroundModes: audio).
/// - Gives way to navigation prompts and phone calls (A2). Navigation apps interrupt
///   spoken-audio apps like this one; when the prompt ends, the story resumes from the start of
///   the sentence it was in, unless `shouldResume` says the place has gone by.
@MainActor
@Observable
final class Narrator: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private(set) var isSpeaking = false
    /// A navigation prompt or call has paused the story.
    private(set) var isInterrupted = false
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate

    /// Clip lengths and sentence starts (docs/audio/timings.json).
    @ObservationIgnored var timings: [String: ClipTiming] = [:]
    /// Generated clips (audio made by the voice server, cached on the phone): file and timing.
    @ObservationIgnored var generatedClip: ((String) -> (url: URL, timing: ClipTiming)?)?
    /// Asked when an interruption ends: is the story still worth finishing?
    @ObservationIgnored var shouldResume: (() -> Bool)?
    /// Called once whenever a story stops playing, finished or not.
    @ObservationIgnored var onFinished: (() -> Void)?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var player: AVAudioPlayer?
    /// Clips still to play, including the current one at the front while it plays.
    @ObservationIgnored private var clips: [(name: String, url: URL)] = []
    /// Text being read by the phone's voice, and how far it has got.
    @ObservationIgnored private var speechText: String?
    @ObservationIgnored private var spokenLocation = 0
    /// Every clip of the current story, for the progress bar.
    @ObservationIgnored private var storyClips: [String] = []
    /// Phone-voice text waiting for the lead-in silence to finish.
    @ObservationIgnored private var pendingSpeech: String?
    @ObservationIgnored private let leadIn = Bundle.main.url(forResource: "leadin", withExtension: "mp3")
    private static let leadInName = "leadin"
    /// Bumped on every new narration or stop, so late callbacks from an earlier one are ignored.
    @ObservationIgnored private var generation = 0

    /// Activating or deactivating the audio session can block for a moment, so it never runs on the main thread.
    private nonisolated static let sessionQueue = DispatchQueue(label: "Narrator.audioSession")
    /// Give up on a story if an interruption (a long call) lasts longer than this.
    private static let maxInterruption: Duration = .seconds(90)

    override init() {
        super.init()
        synthesizer.delegate = self
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let began = raw.flatMap(AVAudioSession.InterruptionType.init) == .began
            MainActor.assumeIsolated { self?.interruption(began: began) }
        }
    }

    /// Clips for these names, recorded (in the app) or generated (cached), or nil unless every
    /// one is on the phone.
    func clipURLs(_ names: [String]?) -> [(name: String, url: URL)]? {
        guard let names, !names.isEmpty else { return nil }
        let found = names.compactMap { name in
            (Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "audio")
                ?? generatedClip?(name)?.url).map { (name, $0) }
        }
        return found.count == names.count ? found : nil
    }

    private func timing(_ name: String) -> ClipTiming? {
        timings[name] ?? generatedClip?(name)?.timing
    }

    /// Bluetooth and car audio can take a moment to wake up and would swallow the first word.
    private func needsLeadIn() -> Bool {
        let wireless: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .carAudio, .airPlay]
        return leadIn != nil && AVAudioSession.sharedInstance().currentRoute.outputs.contains { wireless.contains($0.portType) }
    }

    /// Plays the recorded clips if they're all bundled, otherwise reads `text` with the phone's voice.
    func say(_ text: String, clips names: [String]? = nil) {
        stopCurrent()
        generation += 1
        isSpeaking = true
        isInterrupted = false
        let found = clipURLs(names)
        storyClips = found?.map(\.name) ?? []
        activateSession { [weak self] in
            guard let self else { return }
            let lead: [(name: String, url: URL)] = self.needsLeadIn() ? [(Self.leadInName, self.leadIn!)] : []
            if let found {
                self.clips = lead + found
                self.playClip(from: 0)
            } else if !lead.isEmpty {
                self.pendingSpeech = text
                self.clips = lead
                self.playClip(from: 0)
            } else {
                self.speak(text)
            }
        }
    }

    /// How far through the story it is, 0 to 1. Not observed: read it from a TimelineView.
    func progress() -> Double {
        guard isSpeaking else { return 0 }
        if !storyClips.isEmpty {
            let lengths = storyClips.map { timing($0)?.d ?? 0 }
            let total = lengths.reduce(0, +)
            guard total > 0 else { return 0 }
            let left = clips.filter { $0.name != Self.leadInName }
            let done = storyClips.count - left.count
            let playing = clips.first?.name == Self.leadInName ? 0 : (player?.currentTime ?? 0)
            let elapsed = lengths.prefix(max(0, done)).reduce(0, +) + playing
            return min(1, elapsed / total)
        }
        guard let text = speechText, !text.isEmpty else { return 0 }
        return min(1, Double(spokenLocation) / Double((text as NSString).length))
    }

    func stop() {
        generation += 1
        stopCurrent()
        finished()
    }

    // MARK: - Playing

    private func activateSession(then play: @escaping @MainActor () -> Void) {
        let current = generation
        Self.sessionQueue.async {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playback, mode: .spokenAudio,
                                        options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                try session.setActive(true)
            } catch {
                print("Audio session error: \(error.localizedDescription)")
            }
            Task { @MainActor in
                guard current == self.generation else { return }
                play()
            }
        }
    }

    private func stopCurrent() {
        clips.removeAll()
        pendingSpeech = nil
        player?.stop()
        player = nil
        speechText = nil
        currentUtteranceText = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    private func speak(_ text: String) {
        speechText = text
        spokenLocation = 0
        utteranceOffset = 0
        currentUtteranceText = text
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = rate
        utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        utterance.postUtteranceDelay = 0.3
        synthesizer.speak(utterance)
    }

    /// Plays the front clip from `time` seconds, then the rest of the queue.
    private func playClip(from time: TimeInterval) {
        guard let clip = clips.first else {
            if let text = pendingSpeech {
                pendingSpeech = nil
                speak(text)
            } else {
                finished()
            }
            return
        }
        do {
            let next = try AVAudioPlayer(contentsOf: clip.url)
            next.delegate = self
            next.currentTime = time
            player = next
            next.play()
        } catch {
            print("Couldn't play \(clip.url.lastPathComponent): \(error.localizedDescription)")
            clips.removeFirst()
            playClip(from: 0)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard player === self.player, !self.isInterrupted else { return }
            // A short breath between the introduction and the story, like the web version.
            if self.clips.first?.name != Self.leadInName {
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard player === self.player, !self.isInterrupted else { return }
            if !self.clips.isEmpty { self.clips.removeFirst() }
            self.playClip(from: 0)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange,
                                       utterance: AVSpeechUtterance) {
        let text = utterance.speechString
        Task { @MainActor in self.track(characterRange.location, in: text) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let text = utterance.speechString
        Task { @MainActor in
            guard !self.isInterrupted, text == self.currentUtteranceText else { return }
            self.finished()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        // A cancel is a Skip (already handled by stop), an interruption, or a new narration taking over.
    }

    /// The text of the utterance now playing: the whole story, or what's left of it after a resume.
    @ObservationIgnored private var currentUtteranceText: String?
    /// Where that utterance starts within `speechText`.
    @ObservationIgnored private var utteranceOffset = 0

    private func track(_ location: Int, in utteranceText: String) {
        guard utteranceText == currentUtteranceText else { return }
        spokenLocation = utteranceOffset + location
    }

    // MARK: - Interruptions (A2)

    private func interruption(began: Bool) {
        if began {
            guard isSpeaking, !isInterrupted else { return }
            isInterrupted = true
            // Keep our place; the system has already paused or silenced us.
            player?.pause()
            if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
            let current = generation
            Task { [weak self] in
                try? await Task.sleep(for: Self.maxInterruption)
                guard let self, current == self.generation, self.isInterrupted else { return }
                self.stop()   // a long call: the place is long gone
            }
        } else {
            guard isInterrupted else { return }
            guard shouldResume?() ?? true else { stop(); return }
            let current = generation
            // Let the prompt's own audio finish releasing before we come back.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, current == self.generation, self.isInterrupted else { return }
                self.isInterrupted = false
                self.activateSession { [weak self] in self?.resumeFromSentence() }
            }
        }
    }

    /// Starts again from the beginning of the sentence that was cut off.
    private func resumeFromSentence() {
        if let player, let clip = clips.first {
            let position = player.currentTime
            let start = timing(clip.name)?.sentenceStart(before: position) ?? max(0, position - 3)
            playClip(from: start)
        } else if let text = speechText {
            let start = StoryLength.sentenceStart(in: text, before: spokenLocation)
            let rest = String(text[text.index(text.startIndex, offsetBy: start)...])
            utteranceOffset = start
            currentUtteranceText = rest
            let utterance = AVSpeechUtterance(string: rest)
            utterance.rate = rate
            utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
            utterance.postUtteranceDelay = 0.3
            synthesizer.speak(utterance)
        } else {
            finished()
        }
    }

    private func finished() {
        guard isSpeaking else { return }
        isSpeaking = false
        isInterrupted = false
        player = nil
        clips.removeAll()
        speechText = nil
        onFinished?()
        let current = generation
        // Give the music back, unless a new narration has started meanwhile.
        Self.sessionQueue.asyncAfter(deadline: .now() + 0.2) {
            Task { @MainActor in
                guard current == self.generation, !self.isSpeaking else { return }
                Self.sessionQueue.async {
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }
    }
}
