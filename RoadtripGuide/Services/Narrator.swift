import AVFoundation
import Observation

/// Speaks narrations aloud: recorded clips when the app has them, otherwise the phone's voice.
/// Lowers music or podcasts while talking, then lets them come back up, and keeps working
/// with the screen locked (UIBackgroundModes: audio).
@MainActor
@Observable
final class Narrator: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private(set) var isSpeaking = false
    var rate: Float = AVSpeechUtteranceDefaultSpeechRate

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var queue: [URL] = []
    /// Bumped on every new narration or stop, so late callbacks from an earlier one are ignored.
    @ObservationIgnored private var generation = 0

    /// Activating or deactivating the audio session can block for a moment, so it never runs on the main thread.
    private nonisolated static let sessionQueue = DispatchQueue(label: "Narrator.audioSession")

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Recorded clips for these names, or nil unless every one is in the app bundle.
    static func clipURLs(_ names: [String]?) -> [URL]? {
        guard let names, !names.isEmpty else { return nil }
        let urls = names.compactMap { Bundle.main.url(forResource: $0, withExtension: "mp3", subdirectory: "audio") }
        return urls.count == names.count ? urls : nil
    }

    /// Plays the recorded clips if they're all bundled, otherwise reads `text` with the phone's voice.
    func say(_ text: String, clips: [String]? = nil) {
        stopCurrent()
        generation += 1
        let current = generation
        isSpeaking = true
        let urls = Self.clipURLs(clips)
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
                if let urls {
                    self.queue = urls
                    self.playNext()
                } else {
                    self.speakWithVoice(text)
                }
            }
        }
    }

    func stop() {
        generation += 1
        stopCurrent()
        finished()
    }

    private func stopCurrent() {
        queue.removeAll()
        player?.stop()
        player = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    private func speakWithVoice(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = rate
        utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        utterance.postUtteranceDelay = 0.3
        synthesizer.speak(utterance)
    }

    private func playNext() {
        guard !queue.isEmpty else { finished(); return }
        let url = queue.removeFirst()
        do {
            let next = try AVAudioPlayer(contentsOf: url)
            next.delegate = self
            player = next
            next.play()
        } catch {
            print("Couldn't play \(url.lastPathComponent): \(error.localizedDescription)")
            playNext()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard player === self.player else { return }
            // A short breath between the introduction and the story, like the web version.
            try? await Task.sleep(for: .milliseconds(250))
            guard player === self.player else { return }
            self.playNext()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        // A cancel is either a Skip (already handled by stop) or a new narration taking over.
    }

    private func finished() {
        guard isSpeaking else { return }
        isSpeaking = false
        player = nil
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
