import Foundation
import HeliumSong
import HeliumStageTypes

/// Everything that is played on one track of the sheet, ready for the shaders. It says nothing about where the needle is, or which part
/// of the song is to be seen, so it stays the same until somebody changes the track.
final class LaneScore: Sendable {
    /// In the order in which they begin.
    let notes: [SheetNote]
    /// How much light there is at each place along the lane, for the glass.
    let light: [Float]
    /// How the lane looks with these notes in it.
    let look: LaneLook
    private let longest: Float

    /// What it follows from.
    struct Key: Hashable {
        var lane: Lane
        var blocks: [Block]
        var tempo: Double
        var rows: NoteRows?
        /// What the voices in each block sing along to.
        var harmonies: [Harmony] = []
        /// The recordings and files that have been read by now.
        var known: Set<String> = []
    }

    init(_ key: Key, takes: [Take.ID: Hum], audio: [Audio.ID: Audio], with book: inout ScoreBook) {
        var drawing = Drawing(key)
        for (index, block) in key.blocks.enumerated() {
            if let vocal = block.vocal {
                guard let hum = takes[vocal.take] else { continue }
                let score = book.score(Score.Key(vocal, in: index < key.harmonies.count ? key.harmonies[index] : Harmony(), on: key.lane), hum)
                drawing.sing(score, in: block)
            } else if let clip = block.clip {
                if let file = audio[clip.audio] { drawing.play(file, clip, in: block) }
            } else {
                if key.lane.isLine { drawing.draw(book.melody(of: block), in: block) }
                drawing.play(block, isHidden: key.lane.isLine)
            }
        }
        notes = drawing.notes.sorted { $0.from < $1.from }
        (light, look, longest) = (drawing.light, drawing.look, notes.lazy.map { $0.to - $0.from }.max() ?? 0)
    }

    /// Those that can reach into a window.
    func seen(in window: SongSheet.Window) -> Range<Int> {
        func first(from beat: Double) -> Int {
            var low = 0, high = notes.count
            while low < high {
                let middle = (low + high) / 2
                if Double(notes[middle].from) < beat { low = middle + 1 } else { high = middle }
            }
            return low
        }
        // Even the shortest note is as wide as it is high.
        let margin = window.span / 40
        return first(from: window.start - Double(longest) - margin)..<max(first(from: window.end + margin), first(from: window.start - Double(longest) - margin))
    }

    /// The notes of one lane as they are written down.
    private struct Drawing {
        let key: Key
        var look: LaneLook
        var notes: [SheetNote] = []
        var light: [Float]

        /// How far apart the points of a line are.
        private static let step = 1.0 / 16

        init(_ key: Key) {
            self.key = key
            look = key.lane.look.fitting(key.blocks.flatMap { $0.vocal == nil && $0.clip == nil ? $0.notes : [] })
            light = [Float](repeating: 0, count: Int(((key.blocks.last?.end ?? 0) * Double(SheetLightRate)).rounded(.up)))
        }

        /// How high something is, in lanes above the middle.
        private func height(of pitch: Double) -> Float { look.height(of: pitch) / look.rowHeight * look.flatRow }

        mutating func play(_ block: Block, isHidden: Bool) {
            let played = block.played, gap = Self.gap(in: block.notes)
            let share: Float = isHidden ? 0 : played.contains { $0.drum == nil } && Double(played.count) > 3.5 * block.length ? 0.42 : 0.6
            for note in played {
                let looks = key.lane.noteLook(of: note), velocity = Float(note.velocity), end = min(note.beat + note.length, block.end)
                let height = note.row.map { Float($0) * look.flatRow } ?? height(of: Double(note.pitch)), row = Float(key.rows?.row(of: note) ?? note.pitch)
                notes.append(SheetNote(
                    from: Float(note.beat), to: Float(end), height: height, end: height, row: row, last: row, radius: looks.radius, tail: velocity,
                    cool: looks.cool * (0.5 + 0.5 * velocity), hot: looks.hot * velocity, flash: looks.flash * velocity, light: 1,
                    strike: Float(note.beat), limit: Float(block.end), gap: Float(gap), kind: Int32(isHidden ? SheetNoteHidden : SheetNoteTube)
                ))
                shine(from: note.beat, to: end, by: share)
            }
        }

        /// How soon notes follow each other in a phrase. They are all as thin as it takes to tell most of them apart.
        private static func gap(in notes: [Note]) -> Double {
            let voices = Dictionary(grouping: notes) { $0.drum }.values
            let gaps = voices.flatMap { voice in
                let beats = voice.map(\.beat).sorted()
                return zip(beats, beats.dropFirst()).map { $1 - $0 }.filter { $0 > 1.0 / 32 }
            }.sorted()
            return gaps.isEmpty ? 4 : gaps[gaps.count / 10]
        }

        /// A line through the pitches of a phrase. It is as long as the phrase, and starts with it.
        mutating func draw(_ line: VoiceLook, in block: Block) {
            let melody = line.melody, looks = Lane.lead.noteLook, count = melody.pitch.count, length = block.period > 0 ? block.period : block.length
            guard count > 0, length > 0 else { return }
            func at(_ beat: Double) -> (height: Float, row: Float, light: Float) {
                let place = Int((block.wrapped(block.offset + beat - block.start) / length * Double(count)).rounded(.down))
                let index = min(max(place, 0), count - 1), pitch = Double(melody.pitch[index])
                return (height(of: pitch), Float(pitch), melody.sung[index])
            }
            var beat = block.start, here = at(beat)
            while beat < block.end - 1e-6 {
                let to = min(((beat / Self.step + 1e-6).rounded(.down) + 1) * Self.step, block.end), there = at(to >= block.end - 1e-6 ? to - 0.01 : to)
                if here.light > 0.02 || there.light > 0.02 {
                    let light = (here.light + there.light) / 2
                    notes.append(SheetNote(
                        from: Float(beat), to: Float(to), height: here.height, end: there.height, row: here.row, last: there.row,
                        radius: looks.radius * line.width * here.light, tail: looks.radius * line.width * there.light,
                        cool: 3.2, hot: 2.6, flash: 0, light: line.light, strike: Float(beat), limit: Float(block.end), gap: 16, kind: Int32(SheetNoteLine)
                    ))
                    shine(from: beat, to: to, by: 0.8 * light * line.light)
                }
                (beat, here) = (to, there)
            }
        }

        mutating func sing(_ score: Score, in block: Block) {
            look = score.look
            let share = 1 / max(score.voices.reduce(0) { $0 + $1.light }, 1).squareRoot()
            for var voice in score.voices {
                voice.light *= share
                draw(voice, in: block)
            }
        }

        /// A sound file is as thick as it is loud.
        mutating func play(_ file: Audio, _ clip: Clip, in block: Block) {
            let looks = Lane.lead.noteLook, seconds = 60 / (clip.tempo ?? key.tempo)
            func at(_ beat: Double) -> Float {
                let place = block.wrapped(block.offset + beat - block.start), second = clip.from + place * seconds
                guard second >= 0, second < clip.to else { return 0 }
                let loudness = max(file.loudness(at: second), file.loudness(at: second + Self.step / 2 * seconds))
                // Between how strong a sound is and how strong it seems: loud moments stand out, and quiet ones are still there.
                return Float(pow(10, 1.6 * (loudness - 1)) * smooth(Audio.silence, Audio.silence + 0.1, loudness))
            }
            var beat = block.start, here = at(beat)
            while beat < block.end - 1e-6 {
                let to = min(((beat / Self.step + 1e-6).rounded(.down) + 1) * Self.step, block.end), there = at(to)
                if here > 0.004 || there > 0.004 {
                    notes.append(SheetNote(
                        from: Float(beat), to: Float(to), height: 0, end: 0, row: 0, last: 0, radius: here, tail: there, cool: looks.cool, hot: looks.hot, flash: 0,
                        light: 1, strike: Float(beat), limit: Float(block.end), gap: 16, kind: Int32(SheetNoteBand)
                    ))
                    shine(from: beat, to: to, by: 0.6 * min((here + there) * 1.5, 1))
                }
                (beat, here) = (to, there)
            }
        }

        /// What something gives to the glass around it.
        private mutating func shine(from: Double, to: Double, by strength: Float) {
            guard strength > 0 else { return }
            let rate = Double(SheetLightRate), first = from * rate, last = max(to * rate, first + 0.5)
            for index in max(Int(first.rounded(.down)), 0)..<min(Int(last.rounded(.up)), light.count) where index >= 0 {
                light[index] += strength * Float(min(last, Double(index + 1)) - max(first, Double(index)))
            }
        }
    }
}

/// What takes a while to work out and is needed again: the curve of each melody, and what the people in a recording sing.
struct ScoreBook {
    private struct Phrase: Hashable {
        var notes: [Note]
        var length: Double
    }
    private var melodies = Memory<Phrase, Melody>(), scores = Memory<Score.Key, Score>()

    mutating func melody(of block: Block) -> VoiceLook {
        let length = block.period > 0 ? block.period : block.length, phrase = Phrase(notes: block.notes, length: length)
        let count = max(Int((length / Song.beats * Double(StagePathLength)).rounded()), 1)
        return VoiceLook(melody: melodies.value(for: phrase) { Melody(phrase.notes, count: count, length: length) })
    }

    mutating func score(_ key: Score.Key, _ hum: Hum) -> Score { scores.value(for: key) { Score(key, hum, count: Int(StagePathLength)) } }
}
