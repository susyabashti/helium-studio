import Foundation
import HeliumDSP
import HeliumSong
@testable import HeliumSound
import Testing

/// The instruments that people recorded.
struct RecordedTests {
    private static let recorded = Instrument.played.filter(\.isRecorded)

    private func play(_ instrument: Instrument, _ notes: [Note], beats: Double = 8) -> [Float] {
        var song = Song(), track = Track(name: "Test", instrument: instrument, notes: notes)
        track.effects = [:]
        song.tracks[instrument.lanes[0]] = track
        return SoundFile.render(Arrangement(always: song), beats: beats).left
    }

    private func loudness(_ sound: some Collection<Float>) -> Double { 10 * log10(sound.reduce(0) { $0 + Double($1 * $1) } / Double(sound.count) + 1e-12) }

    /// How much of the sound is at this pitch and at its first overtones.
    private func strength(_ sound: ArraySlice<Float>, at pitch: Double) -> Double {
        (1...5).reduce(0) { sum, overtone in
            let step = 2 * .pi * 440 * pow(2, (pitch - 69) / 12) * Double(overtone) / 48_000
            var (re, im) = (0.0, 0.0)
            for (index, sample) in sound.enumerated() {
                let window = 0.5 - 0.5 * cos(2 * .pi * Double(index) / Double(sound.count))
                re += Double(sample) * window * cos(step * Double(index))
                im += Double(sample) * window * sin(step * Double(index))
            }
            return sum + (re * re + im * im).squareRoot() / Double(overtone).squareRoot()
        }
    }

    @Test(arguments: recorded) func everyToneIsInTheFile(instrument: Instrument) throws {
        let tones = try #require(Tones.read(instrument)), sides = try Tones.unpack(instrument.name)
        #expect(Tones.read(instrument) === tones && Tones.ready(instrument) === tones)
        var end = 0
        for tone in tones.list {
            #expect(tone.frames > 4800 && tone.loopStart >= 0 && tone.loopStart <= tone.loopEnd && tone.loopEnd <= tone.frames)
            end += Int(tone.frames)
        }
        // The file is a little longer, because it is packed in blocks. If it starts later, every note does.
        #expect(sides.allSatisfy { (end...(end + 2048)).contains($0.count) })
        for tone in tones.list { #expect((0..<960).contains { abs(tone.left[$0]) > 0.0005 || abs(tone.right[$0]) > 0.0005 }) }
        if instrument.isKit {
            #expect(Set(tones.list.map { Int($0.top) }) == Set(Drum.allCases.map(\.rawValue)))
        } else {
            #expect(zip(tones.list, tones.list.dropFirst()).allSatisfy { $0.top < $1.top } && tones.list.last?.top == 127)
        }
    }

    @Test(arguments: recorded.filter { !$0.isKit }) func everyOneIsInTune(instrument: Instrument) throws {
        let tones = try #require(Tones.read(instrument)), lowest = Int(tones.list.first!.pitch.rounded()), highest = Int(tones.list.last!.pitch.rounded())
        for pitch in stride(from: max(lowest, 40), through: min(highest, 88), by: 5) {
            let sound = play(instrument, [Note(beat: 0, length: 1.5, pitch: pitch)], beats: 2)[7200..<31_200]
            let strengths = stride(from: -0.6, through: 0.6, by: 0.05).map { ($0, strength(sound, at: Double(pitch) + $0)) }
            #expect(abs(strengths.max { $0.1 < $1.1 }!.0) < 0.21, "\(pitch)")
        }
    }

    @Test(arguments: recorded.filter { !$0.isKit }) func aHeldNoteLastsIfThePlayerCanHoldIt(instrument: Instrument) {
        let sound = play(instrument, [Note(beat: 0, length: 15, pitch: instrument == .bassGuitar ? 40 : 64)], beats: 15), second = 48_000
        let fades = loudness(sound[(second / 4)..<(second / 2)]) - loudness(sound[(6 * second)..<(6 * second + second / 2)])
        switch instrument {
        case .bassGuitar, .piano, .acousticGuitar, .electricGuitar: #expect(fades > 12)
        case .rockGuitar: #expect(fades > 3 && fades < 18)                 // it sings for a while before it fades
        default: #expect(abs(fades) < 6)
        }
    }

    @Test func aSoftNoteIsSofterAndDarker() {
        func brightness(_ sound: [Float]) -> Double { loudness(zip(sound, sound.dropFirst()).map { $1 - $0 }) - loudness(sound) }
        let loud = play(.acousticGuitar, [Note(beat: 0, length: 4, pitch: 60, velocity: 1)]), soft = play(.acousticGuitar, [Note(beat: 0, length: 4, pitch: 60, velocity: 0.3)])
        #expect(loudness(soft) < loudness(loud) - 6)
        #expect(brightness(soft) < brightness(loud) - 1)
    }

    @Test func theRecordedKickPushesTheOthersAside() {
        func pad(under kit: Instrument, _ drum: Drum) -> [Float] {
            var song = Song(), pad = Track(name: "Pad", instrument: .warmPad, notes: [Note(beat: 0, length: 16, pitch: 60)]), drums = Track(name: "Drums", instrument: kit, notes: [Note(drum, beat: 4, length: 0.25)])
            pad.effects = [.pump: 1]
            drums.effects = [:]
            (song.tracks[.chords], song.tracks[.drums]) = (pad, nil)
            let without = SoundFile.render(Arrangement(always: song), beats: 6).left
            song.tracks[.drums] = drums
            let with = SoundFile.render(Arrangement(always: song), beats: 6).left
            song.tracks[.chords] = nil
            let alone = SoundFile.render(Arrangement(always: song), beats: 6).left
            return zip(zip(with, alone), without).map { $0.0 - $0.1 - $1 }
        }
        #expect(loudness(pad(under: .acousticKit, .kick)) > loudness(pad(under: .acousticKit, .cowbell)) + 12)
    }
}
