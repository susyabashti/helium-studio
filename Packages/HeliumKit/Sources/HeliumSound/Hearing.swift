import Foundation
import HeliumDSP
import HeliumSong

/// Listens to loops while nobody hears it, many times faster than they play, and remembers what they sounded like.
@MainActor
final class Hearing {
    /// Where recorded voices, sound files and recorded instruments come from, or nil for one that isn't ready.
    struct Sources {
        var voice: (Recipe) -> Sound?, file: (Cut) -> Sound?, tones: (Instrument) -> Tones?
    }

    private let rate: Double, sources: Sources
    /// The one that was asked for last is at the end.
    private var heard: [(loop: Loop, task: Task<Impression, Never>)] = []

    /// It sounds different once something that was missing is there.
    private struct Loop: Equatable {
        var arrangement: Arrangement, missing: Int
    }

    init(rate: Double, sources: Sources) { (self.rate, self.sources) = (rate, sources) }

    /// So quiet that the limiter has nothing to do. Its work would hide how loud the song is.
    private nonisolated static let trim = -24.0

    /// What a loop sounds like, without the plug-ins that it goes through, because nobody else can use those while they play.
    func listen(to song: Song) async -> Impression {
        let arrangement = Arrangement(always: song), pieces = arrangement.parts.flatMap(arrangement.pieces(of:))
        let missing = pieces.count { $0.recipe.map { sources.voice($0) == nil } ?? $0.cut.map { sources.file($0) == nil } ?? false }
            + arrangement.parts.count { $0.track.instrument.isRecorded && sources.tones($0.track.instrument) == nil }
        let loop = Loop(arrangement: arrangement, missing: missing)
        if let index = heard.firstIndex(where: { $0.loop == loop }) {
            heard.append(heard.remove(at: index))
            return await heard.last!.task.value
        }
        let synth = Synth(sampleRate: rate), tempo = song.tempo, rate = rate
        synth.setArrangement(arrangement, sound: sources.voice, file: sources.file, tones: sources.tones)
        let task = Task.detached(priority: .utility) {
            let sound = SoundFile.render(synth, beats: Song.beats, tempo: tempo, trim: Self.trim)
            var impression = Impression(left: sound.left, right: sound.right, rate: rate)
            impression.loudness -= Self.trim
            return impression
        }
        heard = heard.suffix(63) + [(loop, task)]
        return await task.value
    }

    /// How far a song is turned down as a whole, in decibels, so that it is no louder than others. The limiter at the end would do that
    /// too, but it can only do it by pressing down whatever stands out, and that is the drums. It is the same for all sections, or a quiet
    /// verse would be as loud as the chorus.
    func trim(for form: SongForm) async -> Double {
        var loudest = -Double.infinity
        for section in form.sections where !Task.isCancelled { loudest = max(loudest, await listen(to: section.loop).loudness) }
        return min(max(Self.loudness - loudest, -12), 0)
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
