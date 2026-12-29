import Foundation
import HeliumSong
import HeliumStageTypes

/// A melody as one smooth curve: the pitch at each point of the loop, and whether anything is sung there.
struct Melody {
    var pitch: [Float]
    var sung: [Float]

    init(_ notes: [Note], count: Int, length: Double = Song.beats) {
        let notes = notes.sorted { $0.beat < $1.beat }
        var pitch: [Float] = [], sung: [Float] = []
        for index in 0..<count {
            let beat = Double(index) / Double(count) * length
            let note = notes.first { (beat - $0.beat + 0.02).wrapped(to: length) < $0.length + 0.02 }
            // Between two notes, the line moves on half of the way, while it is dark.
            let last = notes.last { $0.beat <= beat } ?? notes.last, next = notes.first { $0.beat > beat } ?? notes.first
            let isPast = last.map { (beat - $0.beat).wrapped(to: length) - $0.length } ?? 0 > next.map { ($0.beat - beat).wrapped(to: length) } ?? 0
            pitch.append(Float((note ?? (isPast ? next : last))?.pitch ?? 70))
            sung.append(note == nil ? 0 : 1)
        }
        self.pitch = Self.smooth(pitch, reach: 7)
        self.sung = Self.smooth(sung, reach: 2)
    }

    /// A voice, just as it was sung. Where it is silent, the line moves from the pitch where it stopped to the one where it goes on.
    init(_ readings: [Hum.Reading], octaves: Int, start: Double, until now: Double, count: Int) {
        let scale = Double(count) / Song.beats, loudest = readings.lazy.filter { $0.pitch != nil }.map(\.loudness).max() ?? 0
        var pitch = [Float](repeating: 0, count: count), sung = [Float](repeating: 0, count: count)

        /// The pitch and the light from one reading to the next. Both are in the order they were sung, from 0 on.
        func fill(from: Double, to: Double, _ a: Double, _ b: Double, on: Double) {
            // A recording begins a moment before the loop does, and ends a moment after it.
            let first = Int((from * scale).rounded(.down)), end = min(Int((to * scale).rounded(.down)), count)
            guard first < end, end > 0 else { return }
            for index in max(first, 0)..<end {
                pitch[index] = Float(a + (b - a) * Double(index - first) / Double(end - first)) + Float(octaves)
                sung[index] = Float(on)
            }
        }
        for (index, reading) in readings.enumerated() {
            guard let here = reading.pitch else { continue }
            let light = min(max(1 + (reading.loudness - loudest) / 30, 0.35), 1)
            if index + 1 < readings.count {
                let next = readings[index + 1]
                fill(from: reading.beat, to: next.beat, here, next.pitch ?? here, on: light)
            } else {
                // The microphone is a moment behind. Until it catches up, the voice goes on as it was.
                fill(from: reading.beat, to: min(now - start, reading.beat + 0.4), here, here, on: light)
            }
        }

        // Where the voice fades, the line keeps to what was sung. It moves on while it is dark, or else every note would end in a spike.
        var light = Self.smooth(sung, reach: 1, isLoop: false)
        let weighted = Self.smooth(zip(pitch, sung).map { $0 * $1 }, reach: 1, isLoop: false)
        let lit = light.indices.filter { light[$0] > 0 }
        for index in lit { pitch[index] = weighted[index] / light[index] }
        // It fades after a note and not before one, which would be at the other end of the loop for one on the first beat.
        for index in lit where sung[index] == 0 && sung[max(index - 3, 0)..<index].allSatisfy({ $0 == 0 }) { light[index] = 0 }
        for (last, next) in zip(lit, lit.dropFirst() + lit.prefix(1).map { $0 + count }) where next > last + 1 {
            for index in last + 1..<next { pitch[index % count] = pitch[index - last <= next - index ? last : next % count] }
        }

        // The end of a recording has nothing to do with its beginning. There, and in a breath, the line moves on unseen. It is drawn
        // from one point to the next, so it takes two dark ones on each side, or a part of the way is seen after all.
        let jumps = pitch.indices.filter { index in
            let next = (index + 1) % count
            return abs(pitch[next] - pitch[index]) > 0.5 && (next == 0 || light[index] == 0 || light[next] == 0)
        }
        for index in jumps { for dark in index - 1...index + 2 { light[(dark + count) % count] = 0 } }

        // From the order it was sung in to its place in the loop.
        let shift = Int((start.wrapped(to: Song.beats) * scale).rounded()) % count
        func turned(_ values: [Float]) -> [Float] { Array(values[(count - shift)...] + values[..<(count - shift)]) }
        self.pitch = turned(pitch)
        self.sung = turned(light)
    }

    /// A sound file. Nobody knows its pitches, so its line lies in the middle, and it is as thick as the file is loud. It shows the part
    /// that plays in the round that begins with `first`, which can be in the middle of the loop.
    init(_ file: Audio, _ clip: Clip, _ reel: Arrangement.Reel, tempo: Double, from first: Double, middle: Double, count: Int) {
        pitch = [Float](repeating: Float(middle), count: count)
        sung = (0..<count).map { index in
            let beat = first + (Double(index) / Double(count) * Song.beats - first).wrapped(to: Song.beats)
            guard let place = reel.place(at: beat), place >= 0 else { return 0 }
            let second = clip.from + place * 60 / (clip.tempo ?? tempo), loudness = second < clip.to ? file.loudness(at: second) : 0
            // Between how strong a sound is and how strong it seems: loud moments stand out, and quiet ones are still there.
            return Float(pow(10, 1.6 * (loudness - 1)) * HeliumStage.smooth(Audio.silence, Audio.silence + 0.1, loudness))
        }
    }

    /// `way` is 0 for this line, and 1 for the other one.
    mutating func settle(onto other: Melody, by way: Float) {
        for index in pitch.indices {
            pitch[index] += (other.pitch[index] - pitch[index]) * way
            sung[index] += (other.sung[index] - sung[index]) * way
        }
    }

    /// Three running averages, which come close to a bell curve.
    private static func smooth(_ values: [Float], reach: Int, isLoop: Bool = true) -> [Float] {
        let count = values.count
        return (0..<3).reduce(values) { values, _ in
            values.indices.map { index in
                (-reach...reach).reduce(0) { $0 + values[isLoop ? (index + $1 + count) % count : min(max(index + $1, 0), count - 1)] } / Float(2 * reach + 1)
            }
        }
    }
}

// MARK: - Who sings

/// One line of light: a melody, a sound file, or one person in a recording or in what was made of it.
struct VoiceLook {
    var melody: Melody
    var light: Float = 1
    /// How thick it is. A big throat makes a thick line.
    var width: Float = 1
    /// It is a sound file, and swells as much as there is room for.
    var isFile = false

    /// One line becomes many, or many become one. Those without a counterpart come out of the first one, or go into it.
    static func blend(_ from: [VoiceLook], _ to: [VoiceLook], by way: Float) -> [VoiceLook] {
        guard let first = from.first, let goal = to.first, way < 0.999 else { return to }
        return (0..<max(from.count, to.count)).map { index in
            var voice = index < from.count ? from[index] : VoiceLook(melody: first.melody, light: 0, width: first.width)
            let other = index < to.count ? to[index] : VoiceLook(melody: goal.melody, light: 0, width: goal.width)
            voice.melody.settle(onto: other.melody, by: way)
            voice.light += (other.light - voice.light) * way
            voice.width += (other.width - voice.width) * way
            return voice
        }
    }
}

/// The people that a recording is turned into, and how their lane looks with them in it.
struct Score {
    struct Key: Hashable {
        var vocal: Vocal
        var harmony: Harmony
        var lane: Lane

        init(_ vocal: Vocal, in harmony: Harmony, on lane: Lane) {
            (self.vocal, self.lane) = (vocal, lane)
            self.harmony = vocal.voice.followsSong ? harmony : Harmony()
        }
    }

    let key: Key
    private(set) var voices: [VoiceLook] = []
    private(set) var look: LaneLook

    init(_ key: Key, _ hum: Hum, count: Int) {
        (self.key, look) = (key, key.lane.look)
        let octaves = Hum.octaves(hum.readings.compactMap(\.pitch), to: look.middle), lines = key.vocal.lines(from: hum, in: key.harmony)
        // People who sing the same are drawn next to each other, or else they would look like one.
        let sung = lines.map { line in line.pitches.map { $0.map { $0 + line.pan * 1.4 } } }
        let pitches = sung.joined().compactMap(\.self).sorted()
        guard !pitches.isEmpty else {
            look = look.fitting(low: look.middle - 0.6, high: look.middle + 0.6)
            return
        }
        // A single moment that was misheard should not make everything else smaller, and it stays in the glass.
        let low = pitches[pitches.count / 100], high = pitches[pitches.count - 1 - pitches.count / 100]
        voices = lines.enumerated().map { index, line in
            let readings = zip(hum.readings, sung[index]).map { Hum.Reading(beat: $0.beat, pitch: $1.map { min(max($0, low - 0.5), high + 0.5) }, loudness: $0.loudness) }
            return VoiceLook(
                melody: Melody(readings, octaves: octaves, start: hum.start, until: .infinity, count: count),
                light: Float(pow(10, line.level / 30)) * (key.vocal.voice == .whisper ? 0.5 : 1), width: Float(line.size * line.size) * (index == 0 ? 1 : 0.5)
            )
        }
        look = look.fitting(low: low + Double(octaves) - 0.6, high: high + Double(octaves) + 0.6)
    }
}

/// Everybody who sings on a track. When somebody turns them into other people, they move there.
struct Choir {
    private var score: Score?
    private var before: [VoiceLook] = []
    /// How far they are on the way there, and what part of the pitches is in the glass.
    private var way = Spring(1), middle = Spring(0), span = Spring(1)
    private(set) var voices: [VoiceLook] = []

    /// How the lane looks with them in it.
    var look: LaneLook? {
        guard var look = score?.look else { return nil }
        (look.middle, look.span) = (middle.value, span.value)
        return look
    }

    /// Without `seconds` they are there at once.
    mutating func sing(_ new: Score, over seconds: Double?) {
        if score?.key != new.key {
            before = voices
            // Another recording is written by the needle, like new notes.
            if seconds != nil, score?.key.vocal.take == new.key.vocal.take { way = Spring(0) } else { (way, middle, span) = (Spring(1), Spring(new.look.middle), Spring(new.look.span)) }
            score = new
        }
        if let seconds {
            way.move(to: 1, speed: 6, over: seconds)
            middle.move(to: new.look.middle, speed: 6, over: seconds)
            span.move(to: new.look.span, speed: 6, over: seconds)
        }
        voices = VoiceLook.blend(before, new.voices, by: Float(way.value))
    }
}

// MARK: - All the lines of a song

/// Works out what is drawn as lines of light. That takes a while, so it is kept for as long as somebody asks for it.
struct Lines {
    private var melodies = Memory<[Note], Melody>(), scores = Memory<Score.Key, Score>()
    private var choirs: [Lane: Choir] = [:]

    /// The same, for another song. Nobody walks over from one to the other.
    var withoutPeople: Lines {
        var lines = self
        lines.choirs = [:]
        return lines
    }

    mutating func melody(of notes: [Note]) -> Melody { melodies.value(for: notes) { Melody(notes, count: Int(StagePathLength)) } }

    /// Finds the lines on every page of a track. Without `seconds`, people who were turned into others are there at once.
    mutating func gather(_ track: inout TrackState, _ input: StageInput, in scenery: Scenery, tempo: Double, over seconds: Double?) {
        let lane = track.lane, song = input.arrangement
        track.page.lines = lines(on: track.page, of: lane, input, in: scenery, tempo: tempo)
        if let score = score(on: track.page, of: lane, input, in: song.harmony(at: scenery.now)) {
            choirs[lane, default: Choir()].sing(score, over: seconds)
            (track.page.lines, track.page.look) = (choirs[lane]!.voices, choirs[lane]!.look!)
        }
        // What was there before keeps the chords it had, and what comes next has its own.
        for (page, beat) in [(\TrackState.before, track.arrival.nextDown), (\.next, track.next?.from ?? 0)] {
            guard var other = track[keyPath: page] else { continue }
            other.lines = lines(on: other, of: lane, input, in: scenery, tempo: tempo)
            if let score = score(on: other, of: lane, input, in: song.harmony(at: beat)) { (other.lines, other.look) = (score.voices, score.look) }
            track[keyPath: page] = other
        }
    }

    private mutating func lines(on page: TrackState.Page, of lane: Lane, _ input: StageInput, in scenery: Scenery, tempo: Double) -> [VoiceLook] {
        if let clip = page.track.clip, let reel = page.reel, let file = input.audio[clip.audio] {
            return [VoiceLook(melody: Melody(file, clip, reel, tempo: tempo, from: scenery.start, middle: page.look.middle, count: Int(StagePathLength)), width: 1.6, isFile: true)]
        }
        return lane.isLine && !page.track.notes.isEmpty ? [VoiceLook(melody: melody(of: page.track.notes))] : []
    }

    private mutating func score(on page: TrackState.Page, of lane: Lane, _ input: StageInput, in harmony: Harmony) -> Score? {
        guard let vocal = page.track.vocal, let hum = input.takes[vocal.take] else { return nil }
        let key = Score.Key(vocal, in: harmony, on: lane)
        return scores.value(for: key) { Score(key, hum, count: Int(StagePathLength)) }
    }
}

/// Remembers what took a while to work out, until nobody has asked for it for a long time.
struct Memory<Key: Hashable, Value> {
    private var new: [Key: Value] = [:], old: [Key: Value] = [:]

    mutating func value(for key: Key, _ make: () -> Value) -> Value {
        if let value = new[key] { return value }
        if new.count >= 128 { (new, old) = ([:], new) }
        let value = old[key] ?? make()
        new[key] = value
        return value
    }
}
