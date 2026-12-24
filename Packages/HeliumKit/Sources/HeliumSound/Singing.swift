import Foundation
import HeliumDSP
import HeliumSong

/// A recording that is ready to play. A voice lasts exactly one time round the loop.
final class Sound: @unchecked Sendable {
    let pointer: OpaquePointer

    init(_ pointer: OpaquePointer) { self.pointer = pointer }
    deinit { helium_sound_destroy(pointer) }

    /// How many samples it has on each side.
    var length: Int { Int(helium_sound_length(pointer)) }

    var samples: (left: [Float], right: [Float]) {
        let count = length
        var left = [Float](repeating: 0, count: count), right = left
        helium_sound_read(pointer, &left, &right)
        return (left, right)
    }
}

/// Everything that decides how a recorded voice sounds.
struct Recipe: Hashable, Sendable {
    var vocal: Vocal
    var tempo: Double
    var harmony: Harmony

    init(_ vocal: Vocal, tempo: Double, harmony: Harmony) {
        self.vocal = vocal
        self.tempo = tempo
        self.harmony = vocal.voice.followsSong ? harmony : Harmony()          // or a new chord would make it again for nothing
    }

    /// It would do until this one is ready. The words are the same, and they come at the same time.
    func isCloseTo(_ other: Recipe) -> Bool { vocal.take == other.vocal.take && tempo == other.tempo }
}

extension Take {
    /// Turns the samples of the recording into the sound of a voice. This takes a moment.
    func sing(_ recipe: Recipe, samples: [Float], rate: Double) -> Sound {
        let line = line, vocal = recipe.vocal, lines = vocal.lines(from: line, in: recipe.harmony)
        let second = tempo / 60, count = Int(Double(samples.count) / rate * 100) + 1

        /// The readings, but one for each hundredth of a second of the recording.
        var nearest = [Int?](repeating: nil, count: count)
        for (index, reading) in line.readings.enumerated() {
            let place = Int(((reading.beat / second + lead) * 100).rounded())
            if nearest.indices.contains(place) { nearest[place] = index }
        }
        for place in nearest.indices.dropFirst().dropLast() where nearest[place] == nil { nearest[place] = nearest[place - 1] }
        func grid(_ pitches: [Double?]) -> [Float] { nearest.map { $0.flatMap { pitches[$0] }.map(Float.init) ?? 0 } }

        let sung = grid(line.readings.map(\.pitch)), wanted = lines.map { grid($0.pitches) }.flatMap(\.self)
        let chords = vocal.voice == .robot ? chords(recipe) : vocal.voice == .whisper ? [HeliumChord()] : []
        return samples.withUnsafeBufferPointer { samples in
            sung.withUnsafeBufferPointer { sung in
                wanted.withUnsafeBufferPointer { wanted in
                    chords.withUnsafeBufferPointer { chords in
                        let singers = lines.enumerated().map { index, line in
                            HeliumSinger(
                                pitches: line.isUntouched ? nil : wanted.baseAddress! + index * count, size: Float(line.size),
                                gain: Float(pow(10, line.level / 20)), pan: Float(line.pan), delay: Float(line.delay + vocal.delay / 1000)
                            )
                        }
                        var take = HeliumTake(
                            samples: samples.baseAddress, count: Int32(samples.count), rate: rate, lead: lead, seconds: Song.beats / second,
                            pitches: sung.baseAddress, pitchCount: Int32(count)
                        )
                        var arrangement = HeliumArrangement(
                            start: line.start / Song.beats, seconds: Song.beats * 60 / recipe.tempo, singers: nil, singerCount: Int32(singers.count),
                            chords: chords.isEmpty ? nil : chords.baseAddress, chordCount: Int32(chords.count)
                        )
                        return singers.withUnsafeBufferPointer { singers in
                            arrangement.singers = singers.baseAddress
                            return Sound(helium_sing(&take, &arrangement))
                        }
                    }
                }
            }
        }
    }

    /// What the vocoder plays: the chords of the song, or else what was sung, with its fifth and its octave.
    private func chords(_ recipe: Recipe) -> [HeliumChord] {
        let beat = 60 / recipe.tempo
        func chord(_ pitches: [Int], from: Double, to: Double) -> HeliumChord {
            var chord = HeliumChord()
            (chord.from, chord.to) = (from * beat, to * beat)
            withUnsafeMutableBytes(of: &chord.pitches) { bytes in
                for (slot, pitch) in zip(bytes.bindMemory(to: Float.self).indices, pitches) {
                    bytes.bindMemory(to: Float.self)[slot] = Float(Double(pitch) + recipe.vocal.shift)
                    chord.count += 1
                }
            }
            return chord
        }
        var end = 0.0, chords: [HeliumChord] = []
        while !recipe.harmony.chords.isEmpty, end < Song.beats {
            for next in recipe.harmony.chords where next.beats > 0 && end < Song.beats {
                if let pitches = next.pitches, let root = pitches.first { chords.append(chord(pitches + [root + 12], from: end, to: min(end + next.beats, Song.beats))) }
                end += next.beats
            }
            if chords.isEmpty { break }
        }
        guard chords.isEmpty else { return chords }
        return line.tones(in: recipe.harmony).flatMap { tone in
            let pitches = [tone.pitch - 12, tone.pitch, tone.pitch + 7], start = (tone.beats.lowerBound + line.start).truncatingRemainder(dividingBy: Song.beats), end = start + tone.beats.upperBound - tone.beats.lowerBound
            return [chord(pitches, from: max(start, 0), to: min(end, Song.beats))] + (end > Song.beats ? [chord(pitches, from: 0, to: end - Song.beats)] : [])
        }
    }
}
