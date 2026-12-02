import Testing

@testable import KotobaCore

struct CueVoiceTests {
    @Test func aNewInstallPlaysNylon() {
        #expect(CueVoice(storedValue: nil) == .nylon)
    }

    @Test(arguments: ["", "bell", "Nylon"])
    func aVoiceThisBuildDoesNotHaveFallsBackToNylon(_ stored: String) {
        #expect(CueVoice(storedValue: stored) == .nylon)
    }

    @Test(arguments: CueVoice.allCases)
    func aSavedVoiceReadsBack(_ voice: CueVoice) {
        #expect(CueVoice(storedValue: voice.rawValue) == voice)
    }

    /// The names `design/sounds/generator/cues.ts` writes into App/Sounds.
    @Test func eachVoiceNamesItsOwnPairOfSounds() {
        let names = CueVoice.allCases.flatMap { [$0.soundName(.start), $0.soundName(.stop)] }
        #expect(
            names == [
                "nylon-DictationStart", "nylon-DictationStop", "low-DictationStart", "low-DictationStop",
                "steel-DictationStart", "steel-DictationStop",
            ])
    }
}

struct CueVolumeTests {
    @Test func theStandardVolumeIsEightDecibelsBelowTheSounds() {
        #expect(CueVolume.standard.decibels == -8)
    }

    @Test(arguments: [(-60.0, -30.0), (6, 0), (-12, -12)])
    func aVolumeStaysInItsRange(_ asked: Double, _ kept: Double) {
        #expect(CueVolume(decibels: asked).decibels == kept)
    }

    @Test(arguments: [(0.0, 1.0), (-6.0206, 0.5), (-20, 0.1)])
    func theGainFollowsTheDecibels(_ decibels: Double, _ gain: Float) {
        #expect(abs(CueVolume(decibels: decibels).gain - gain) < 0.0001)
    }
}
