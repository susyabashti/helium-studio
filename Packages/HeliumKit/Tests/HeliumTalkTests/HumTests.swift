import Foundation
import HeliumSong
@testable import HeliumTalk
import Testing

struct HumTests {
    private let disco = DiscoSession.session.song

    /// Somebody humming: late on the note, sliding up to it, and never quite steady. As sound, at 16 kHz.
    private func hum(_ melody: [Note], tempo: Double = 122, transposed: Double = 0, start: Double = 0) -> Hum {
        let rate = 16_000.0, seconds = Song.beats * 60 / tempo
        var phase = 0.0, finder = PitchFinder(rate: rate), noise = UInt64(7)
        let sound = (0..<Int(seconds * rate)).map { index -> Float in
            let beat = Double(index) / rate * tempo / 60
            noise = noise &* 6364136223846793005 &+ 1442695040888963407
            let hiss = (Double(noise >> 40) / Double(1 << 24) - 0.5) * 0.004
            guard let at = melody.firstIndex(where: { beat >= $0.beat + 0.04 && beat < $0.beat + $0.length - 0.05 }) else { return Float(hiss) }
            let note = melody[at], since = beat - note.beat
            let from = at > 0 && note.beat - melody[at - 1].beat - melody[at - 1].length < 0.1 ? Double(melody[at - 1].pitch) : Double(note.pitch) - 1.6
            let pitch = Double(note.pitch) + (from - Double(note.pitch)) * exp(-since * 9) + sin(beat * 16.5) * 0.25 * min(1, since * 1.6) + sin(beat * 5.1) * 0.16 + transposed
            phase += 440 * pow(2, (pitch - 69) / 12) / rate
            let edge = min(1, since * 9, (note.beat + note.length - 0.05 - beat) * 9), t = 2 * Double.pi * phase
            return Float((sin(t) + 0.4 * sin(2 * t) + 0.2 * sin(3 * t)) * 0.12 * edge + hiss)
        }
        return Hum(start: start, finder.hear(sound).map { Hum.Reading(beat: $0.seconds * tempo / 60, pitch: $0.pitch, loudness: $0.loudness) })
    }

    private func line(_ notes: [Note]) -> String { notes.map { "\(Pitch.name($0.pitch))@\($0.beat)" }.joined(separator: " ") }

    @Test(arguments: [90.0, 122, 140]) func theDemoMelodyComesBack(tempo: Double) throws {
        let melody = try #require(disco.tracks[.lead]).notes, heard = hum(melody, tempo: tempo).notes(in: disco)
        #expect(line(heard) == line(melody))
    }

    @Test func singingALittleFlatIsForgiven() throws {
        let melody = try #require(disco.tracks[.lead]).notes
        #expect(line(hum(melody, transposed: -0.3).notes(in: disco)) == line(melody))
    }

    @Test func aSongWithoutChordsWorksToo() {
        let melody = [(0.0, 1.0, 60), (1, 0.5, 62), (1.5, 0.5, 64), (2, 2, 67), (4.5, 0.5, 65), (5, 1, 64), (6, 2, 60)].map { Note(beat: $0, length: $1, pitch: $2) }
        #expect(line(hum(melody).notes()) == line(melody))
    }

    @Test func theFeelDecidesHowCloseToTheBeat() {
        // The first note is a little late, and so is the second.
        let melody = [Note(beat: 0.1, length: 0.9, pitch: 62), Note(beat: 2.12, length: 0.9, pitch: 65)], hum = hum(melody)
        #expect(hum.notes(feel: .tight).map(\.beat) == [0, 2])
        let loose = hum.notes(feel: .loose)                                   // 0.08 beats are 40 milliseconds
        #expect(zip(loose, melody).allSatisfy { abs($0.beat - $1.beat) < 0.08 }, "\(loose.map(\.beat))")
        #expect(hum.notes(feel: .natural).map(\.beat).allSatisfy { $0.truncatingRemainder(dividingBy: 0.25) != 0 })
    }

    @Test func aQuietRoomIsNoMelody() {
        #expect(hum([]).notes(in: disco).isEmpty)
    }

    @Test(arguments: [40.0, 47.3, 55, 62.5, 69, 76.8, 83]) func thePitchIsRight(pitch: Double) throws {
        let rate = 16_000.0, tone = (0..<1024).map { Float(sin(2 * .pi * 440 * pow(2, (pitch - 69) / 12) * Double($0) / rate) * 0.1) }
        let found = try #require(tone.withUnsafeBufferPointer { PitchFinder.pitch($0, rate: rate) })
        #expect(abs(found - pitch) < 0.05)
    }
}
