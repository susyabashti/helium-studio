import Foundation
import HeliumDSP
import HeliumSong

/// Listens to loops while nobody hears it, many times faster than they play, and remembers what they sounded like.
@MainActor
final class Hearing {
    /// Where recorded voices, sound files and the notes that were recorded or made before come from, or nil for one that isn't ready.
    struct Sources {
        var voice: (Recipe) -> Sound?, file: (Cut) -> Sound?, tones: (Track) -> Tones?
    }

    private let rate: Double, sources: Sources
    /// The one that was asked for last is at the end.
    private var heard: [(loop: Loop, task: Task<Impression, Never>)] = []

    /// It sounds different once something that was missing is there.
    private struct Loop: Equatable {
        var arrangement: Arrangement, missing: Set<Lane>
    }

    init(rate: Double, sources: Sources) { (self.rate, self.sources) = (rate, sources) }

    /// What a loop sounds like, without the plug-ins that it goes through, because nobody else can use those while they play. Of a long
    /// one, the bars with most in them have to do.
    func listen(to song: Song) async -> Impression {
        let song = Self.gist(of: song)
        let arrangement = Arrangement(always: song), missing = Set(arrangement.parts.filter { part in
            part.track.instrument.hasTones && part.track.isPlaying && sources.tones(part.track) == nil
                || arrangement.pieces(of: part).contains { $0.recipe.map { sources.voice($0) == nil } ?? $0.cut.map { sources.file($0) == nil } ?? false }
        }.map(\.lane)), loop = Loop(arrangement: arrangement, missing: missing)
        if let index = heard.firstIndex(where: { $0.loop == loop }) {
            heard.append(heard.remove(at: index))
            return await heard.last!.task.value
        }
        let mix = mix(of: song, without: missing), rate = rate
        let task = Task.detached(priority: .utility) {
            let sound = await mix.value
            return Impression(left: sound.left, right: sound.right, rate: rate)
        }
        heard = heard.suffix(63) + [(loop, task)]
        return await task.value
    }

    // MARK: - Playing to itself

    private typealias Mix = (left: [Float], right: [Float])

    /// The last few songs as sound, one for each section that somebody works on.
    private var mixes: [(song: Song, missing: Set<Lane>, sound: Task<Mix, Never>)] = []

    /// Most of a big song stays as it was from one change to the next. So only the tracks that have changed are played, as they were and
    /// as they are, and the difference goes into the sound that is there already.
    private func mix(of song: Song, without missing: Set<Lane>) -> Task<Mix, Never> {
        for index in mixes.indices.reversed() where mixes[index].missing == missing {
            guard let lanes = Self.changes(from: mixes[index].song, to: song), lanes.count * 2 + 1 < song.tracks.count else { continue }
            let old = mixes.remove(at: index), before = play(Self.only(lanes, of: old.song)), after = play(Self.only(lanes, of: song))
            let sound = Task.detached(priority: .utility) {
                var mix = await old.sound.value
                let before = await before.value, after = await after.value
                for i in mix.left.indices { mix.left[i] += after.left[i] - before.left[i] }
                for i in mix.right.indices { mix.right[i] += after.right[i] - before.right[i] }
                return mix
            }
            mixes.append((song, missing, sound))
            return sound
        }
        let sound = play(song)
        if song.tracks.count > 3 { mixes = mixes.suffix(7) + [(song, missing, sound)] }
        return sound
    }

    private func play(_ song: Song) -> Task<Mix, Never> {
        let synth = Synth(sampleRate: rate), tempo = song.tempo, length = song.length
        synth.setBare()
        synth.setArrangement(Arrangement(always: song), sound: sources.voice, file: sources.file, tones: sources.tones)
        return Task.detached(priority: .utility) { SoundFile.render(synth, beats: length, tempo: tempo) }
    }

    /// The tracks that tell one song from another. Nil if they have more to tell them apart, or don't have the same kicks. A kick pushes
    /// all the others aside, so another one changes everything.
    private static func changes(from old: Song, to song: Song) -> Set<Lane>? {
        var same = old
        same.tracks = song.tracks
        guard same == song, kicks(of: old) == kicks(of: song) else { return nil }
        return Set(song.tracks.keys).union(old.tracks.keys).filter { song.tracks[$0] != old.tracks[$0] }
    }

    /// Some tracks of a song, and the kicks that push them aside.
    private static func only(_ lanes: Set<Lane>, of song: Song) -> Song {
        var few = song
        few.tracks = kicks(of: song).merging(song.tracks.filter { lanes.contains($0.key) }) { $1 }
        return few
    }

    private static func kicks(of song: Song) -> [Lane: Track] {
        song.tracks.compactMapValues { track in
            guard track.instrument.isKit, track.isPlaying, !track.mix.isMuted, track.notes.contains(where: { $0.drum == .kick }) else { return nil }
            var kicks = Track(name: "", instrument: track.instrument, notes: track.notes.filter { $0.drum == .kick })
            kicks.sound = track.sound
            return kicks
        }
    }

    // MARK: - Balance

    /// How far a song is turned down as a whole, in decibels, so that it is no louder than others. The limiter at the end would do that
    /// too, but it can only do it by pressing down whatever stands out, and that is the drums. It is the same for all sections, or a quiet
    /// verse would be as loud as the chorus.
    func trim(for form: SongForm) async -> Double {
        var loudest = -Double.infinity
        for loop in Self.candidates(in: form) where !Task.isCancelled { loudest = max(loudest, await listen(to: loop).loudness) }
        return min(max(Self.loudness - loudest, -12), 0)
    }

    /// The sections that could be the loudest one. A verse can't be if the chorus has all that plays in it and more, and in a whole song
    /// that is so for most of them.
    static func candidates(in form: SongForm) -> [Song] {
        let loops = form.sections.map { gist(of: $0.loop) }, playing = loops.map { $0.tracks.filter { $1.isPlaying && !$1.mix.isMuted } }
        func holds(_ index: Int, all other: Int) -> Bool {
            guard loops[index].tempo == loops[other].tempo, loops[index].length == loops[other].length else { return false }
            return playing[other].allSatisfy { lane, less in
                guard let more = playing[index][lane], more.silent == less.silent else { return false }
                return less.vocal == nil && less.clip == nil ? Set(more.notes).isSuperset(of: less.notes) : more == less
            }
        }
        return loops.indices.filter { index in !loops.indices.contains { $0 != index && holds($0, all: index) && ($0 < index || !holds(index, all: $0)) } }.map { loops[$0] }
    }

    private static func gist(of song: Song) -> Song {
        let gist = song.gist()
        return gist.upperBound - gist.lowerBound < song.length ? song.part(from: gist.lowerBound, to: gist.upperBound) : song
    }

    /// What music services turn everything down to, in LUFS. A song that is no louder comes back from them as it was made.
    nonisolated static let loudness = -14.0
}

extension Impression {
    init(left: [Float], right: [Float], rate: Double) {
        let count = min(left.count, right.count), moments = count / Int(rate / Double(HELIUM_MOMENTS)), bands = Int(HELIUM_BANDS)
        var levels = [Float](repeating: 0, count: moments * bands)
        let heard = helium_listen(left, right, Int32(count), rate, &levels)
        self.init(loudness: Double(heard.loudness), brightness: Double(heard.brightness), punch: Double(heard.punch), width: Double(heard.width), bands: bands, levels: levels)
    }
}
