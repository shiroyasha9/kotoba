import Foundation

/// The instrument of the start and stop sound cues (owner, 2026-10-16). The App bundles one pair of sounds per voice,
/// made by `design/sounds`.
public enum CueVoice: String, CaseIterable, Sendable {
    /// A soft nylon string, E3 to B3. The default.
    case nylon
    /// The nylon string a fifth lower, A2 to E3.
    case low
    /// A brighter steel string, E3 to B3.
    case steel

    public enum Cue: String, Sendable {
        /// Two notes up: recording started, speak now.
        case start = "DictationStart"
        /// Two notes down: recording stopped.
        case stop = "DictationStop"
    }

    /// The saved voice. A missing value, or one this build does not have, gives nylon.
    public init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .nylon
    }

    /// The sound's resource name in the App bundle: "nylon-DictationStart".
    public func soundName(_ cue: Cue) -> String {
        "\(rawValue)-\(cue.rawValue)"
    }
}

/// How loud the cues play, in decibels from the sounds as made (owner, 2026-12-02: the cues were loud for everyone).
public struct CueVolume: Equatable, Sendable {
    /// From 30 dB quieter to the sounds as made: the slider moves in decibels, so each part of it changes the cue by
    /// a like amount, and nothing plays louder than the files.
    public static let range: ClosedRange<Double> = -30...0
    /// 8 dB quieter, the level of macOS's own dictation sounds: their start and stop peak at -18 dBFS and about
    /// -33 LUFS, the cues at -10 dBFS and about -25 LUFS.
    public static let standard = Self(decibels: -8)

    public let decibels: Double

    /// A value out of `range` is kept at its nearer end.
    public init(decibels: Double) {
        self.decibels = min(max(decibels, Self.range.lowerBound), Self.range.upperBound)
    }

    /// The linear gain `NSSound.volume` takes: 0 dB is 1, -6 dB about 0.5.
    public var gain: Float {
        Float(pow(10, decibels / 20))
    }
}
