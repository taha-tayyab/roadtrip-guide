import Foundation

/// Length and sentence starts of one recorded clip, from docs/audio/timings.json
/// (written by tools/render_audio.py).
public struct ClipTiming: Codable, Equatable, Sendable {
    /// Duration in seconds.
    public var d: Double
    /// Where each sentence starts, in seconds. Used to resume after an interruption.
    public var s: [Double]

    public init(d: Double, s: [Double]) {
        self.d = d
        self.s = s
    }

    /// The start of the sentence playing at `time`.
    public func sentenceStart(before time: Double) -> Double {
        s.last { $0 <= time + 0.05 } ?? 0
    }
}

/// How long a story takes to tell, and so how early it must start.
public enum StoryLength {
    /// Average length of a recorded introduction ("Coming up on your left: the Pentagon.").
    static let recordedIntroSeconds = 2.8

    /// Rough speaking time for text read by the phone's voice at `rate` (AVSpeech: 0.5 is normal).
    public static func spokenSeconds(_ text: String, rate: Float = 0.5) -> Double {
        let words = text.split(whereSeparator: \.isWhitespace).count
        let sentences = text.filter { ".!?".contains($0) }.count
        let wordsPerSecond = 2.7 * Double(max(rate, 0.2) / 0.5)
        return Double(words) / wordsPerSecond + Double(sentences) * 0.35
    }

    /// Character offset where the sentence containing `location` begins, for resuming the
    /// phone's voice after an interruption.
    public static func sentenceStart(in text: String, before location: Int) -> Int {
        let chars = Array(text)
        var i = min(max(location, 0), chars.count - 1)
        while i > 0 {
            if chars[i - 1] == " ", i >= 2, ".!?".contains(chars[i - 2]) { return i }
            i -= 1
        }
        return 0
    }

    /// Start a story 10 seconds plus 60% of its length before passing, up to a minute, so the name
    /// comes first and the place goes by while the story is still playing.
    public static func leadSeconds(storySeconds: Double, timing: StoryTiming = .normal) -> Double {
        max(8, min(60, 10 + 0.6 * storySeconds) + timing.shiftSeconds)
    }
}

extension NarrationComposer {
    /// How long this place's story will take, without changing any trip state.
    /// Uses the recorded clip's real length when there is one.
    public func estimatedSeconds(for poi: POI, timings: [String: ClipTiming] = [:]) -> Double {
        let wording = preferences.effectiveWording
        if poi.source == .curated, let body = timings["\(poi.id).\(Self.bodyClipCode(wording)).body"] {
            return StoryLength.recordedIntroSeconds + body.d
        }
        let intro = "Coming up on your right, in about half a mile: \(poi.name)."
        return StoryLength.spokenSeconds(intro + " " + rawBody(for: poi, wording: wording), rate: preferences.speechRate)
    }
}
