import Foundation
import HeliumSong
@testable import HeliumSound
import Testing

/// Agents can't hear what they do, so the texts of `track_update`, `effect_set` and `mix_set` tell them what can be heard. If one of
/// these fails because the sound was changed, change the text too.
struct HeardTests {
    /// The smallest change in brightness, in decibels, that counts as heard here.
    private static let heard = 1.7

    /// The same pitches at each of the beats.
    private static func notes(_ pitches: [Int], at beats: [Double], length: Double = 0.9) -> [Note] {
        beats.flatMap { beat in pitches.map { Note(beat: beat, length: length, pitch: $0) } }
    }

    private static func hits(_ drum: Drum, at beats: [Double]) -> [Note] { beats.map { Note(drum, beat: $0, length: 0.25) } }

    private static let chords = notes([50, 57, 60, 65], at: [0], length: 3) + notes([48, 55, 59, 64], at: [4], length: 3)
    private static let melody = notes([69], at: [0, 5]) + notes([72], at: [1, 4]) + notes([74], at: [2])
    private static let bassLine = notes([38], at: [0, 1, 4, 5]) + notes([41], at: [2, 6]) + notes([45], at: [3, 7])
    private static let beat = hits(.kick, at: [0, 1, 2, 3, 4, 5, 6, 7]) + hits(.hat, at: [0.5, 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5]) + hits(.clap, at: [1, 3, 5, 7])

    private static func notes(for instrument: Instrument) -> [Note] {
        switch instrument.lanes[0] {
        case .drums: beat
        case .bass: bassLine
        case .arpeggiator, .lead: melody
        default: chords
        }
    }

    private func sound(_ instrument: Instrument, _ effects: [Effect: Double] = [:], brightness: Double = 0) -> [Double] {
        var only = Song(), track = Track(name: "Test", instrument: instrument, notes: Self.notes(for: instrument))
        track.effects = effects.merging([.pump: 0]) { given, _ in given }
        track.timbre.brightness = brightness
        only.tracks[instrument.lanes[0]] = track
        return SoundFile.render(Arrangement(always: only), beats: 8).left.map(Double.init)
    }

    /// How bright it is, in decibels: how much changes from one sample to the next, against how much there is.
    private func brightness(_ sound: [Double]) -> Double {
        10 * log10(zip(sound, sound.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0) * ($1.1 - $1.0) } / sound.reduce(0) { $0 + $1 * $1 })
    }

    /// How far the hits stand out of the rest, in decibels.
    private func punch(_ sound: [Double]) -> Double {
        let levels = stride(from: 0, to: sound.count - 480, by: 480).map { at in 10 * log10(sound[at..<(at + 480)].reduce(0) { $0 + $1 * $1 } / 480 + 1e-12) }.sorted()
        return levels[levels.count * 97 / 100] - levels[levels.count / 2]
    }

    @Test(arguments: [
        (Instrument.discoKit, 0.3), (.eightOhEightKit, 0.3), (.superSaw, 0.4), (.brightLead, 0.4), (.brass, 0.6), (.polySynth, 0.6), (.strings, 0.6), (.acidBass, 0.6),
        (.organ, 0.7), (.housePiano, 0.7), (.glassPluck, 0.7), (.softLead, 0.7), (.warmPad, 0.8), (.analogBass, 0.8),
        (.acousticKit, 0.3), (.acousticGuitar, 0.4), (.electricGuitar, 0.6), (.rockGuitar, 0.6), (.piano, 0.6), (.stringOrchestra, 0.6), (.choir, 0.6), (.violin, 0.6),
        (.trumpet, 0.6), (.saxophone, 0.6), (.flute, 0.6),
    ]) func aLowpassIsHeardFrom(instrument: Instrument, amount: Double) {
        let untouched = brightness(sound(instrument)), change = brightness(sound(instrument, [.lowpass: amount])) - untouched
        #expect(change < -Self.heard)
        let less = brightness(sound(instrument, [.lowpass: amount - 0.2])) - untouched
        #expect(less > change / 2)
    }

    @Test(arguments: [Instrument.electricPiano, .marimba, .bell, .subBass, .bassGuitar]) func someAreDarkAlready(instrument: Instrument) {
        #expect(abs(brightness(sound(instrument, [.lowpass: 0.6])) - brightness(sound(instrument))) < Self.heard)
        #expect(abs(brightness(sound(instrument, brightness: 0.3)) - brightness(sound(instrument))) < Self.heard)
    }

    @Test func driveTakesThePunchOutOfDrums() {
        #expect(punch(sound(.discoKit, [.drive: 0.3])) < punch(sound(.discoKit)) - 6)
    }

    /// Whichever way it is done, because the song as a whole is turned down as far as it needs.
    @MainActor
    @Test func drumsHitHarderWhenTheyAreLouderThanTheOthers() async {
        let hearing = Hearing(rate: 48_000, sources: .init { _ in nil } file: { _ in nil } tones: { _ in nil })
        func punch(_ change: (Lane) -> Double) async -> Double {
            var form = DiscoSession.session.form
            for lane in form.sections[0].loop.tracks.keys { form.apply(.level(lane, form.sections[0].loop.tracks[lane]!.mix.level + change(lane))) }
            return self.punch(SoundFile.render(Arrangement(form), beats: 16, trim: await hearing.trim(for: form)).left.map(Double.init))
        }
        let asIs = await punch { _ in 0 }
        #expect(await punch { $0 == .drums ? 6 : 0 } > asIs + 3)
        #expect(await punch { $0 == .drums ? 0 : -6 } > asIs + 3)
    }
}
