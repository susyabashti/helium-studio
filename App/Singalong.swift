import Foundation
import HeliumSong
import HeliumSound
import HeliumStage
import HeliumTalk
import Observation

/// Somebody hums or sings along for one time round the loop. What they hum becomes the notes of a track, and what they
/// sing is recorded on one.
@MainActor @Observable
final class Singalong {
    private let studio: Studio
    private let ear: Ear

    init(in studio: Studio, with ear: Ear) {
        self.studio = studio
        self.ear = ear
    }

    enum Kind: String {
        case hum, sing

        fileprivate var doing: String { self == .hum ? "Humming" : "Singing" }
    }

    enum Failure: LocalizedError, Equatable {
        case isBusy, notAllowed, noRoom(Kind), noPitch(String), noMelody, noVoice, isNoVoice(String)
        /// The person changed their mind.
        case dropped

        var errorDescription: String? {
            switch self {
            case .isBusy: "Helium is listening already"
            case .notAllowed: "Allow the microphone in System Settings"
            case .noRoom(.hum): "All of the tracks are in use. Say which one to hum for"
            case .noRoom(.sing): "All of the tracks are in use. Take one out to sing on it"
            case .noPitch(let name): "\(name) can’t play a melody"
            case .noMelody: "No clear melody came through. Try again, a little louder"
            case .noVoice: "Nobody could be heard. Try again, closer to the microphone"
            case .isNoVoice(let name): "\(name) plays notes. A voice gets a track of its own"
            case .dropped: "The person stopped."
            }
        }
    }

    /// What somebody is doing, and what to say meanwhile. Nil when nobody does anything.
    private(set) var kind: Kind?
    private(set) var caption: String?
    var isOn: Bool { kind != nil }
    private var end = Flag()

    /// Takes what there is so far.
    func finish() { end.set() }
    func drop() { end.drop() }

    /// Where it goes.
    private struct Part {
        var lane: Lane
        /// Nil if it is a new track.
        var track: Track?
        var name: String
        /// The pitch it is played around.
        var middle: Double
    }

    /// Counts the person in and listens to them. `ahead` is how many beats before the end `prepare` gets its turn, and
    /// `after` how many seconds it takes until everything has been heard. `add` gets the bar on which the song goes on with
    /// it, or nil if they stopped early.
    private func listen(
        _ kind: Kind, for part: Part, stepBack: Double, onto tape: Tape? = nil, ahead: Double, after: Double,
        prepare: (StageInput.Singer, _ bar: Double) async -> Void, add: (StageInput.Singer, _ bar: Double?) async throws -> Step
    ) async throws -> Step {
        guard await ear.askToListen() else { throw Failure.notAllowed }
        guard !isOn else { throw Failure.isBusy }

        let end = Flag(), clock = studio.clock, singer = studio.makeRoom(on: part.lane, near: part.middle, stepBack: stepBack), from = singer.from, until = from + round
        (self.end, self.kind, caption) = (end, kind, "Get ready to \(kind)")
        let listening = Task {
            try await ear.follow(from: clock.time(of: from), onto: tape, until: { end.isSet }) { time, pitch, loudness in
                singer.hum.add(Hum.Reading(beat: clock.read(at: time).beat - from, pitch: pitch, loudness: loudness))
            }
        }
        var trouble: (any Error)?
        Task { do { try await listening.value } catch { trouble = error } }
        defer {
            end.set()
            (self.kind, caption) = (nil, nil)
            studio.closeRoom()                                                // unless it has become a step
        }

        var isPrepared = false
        while true {
            try? await Task.sleep(for: .milliseconds(15))
            if let trouble { throw trouble }
            let beat = clock.now.beat
            guard !end.isDropped, studio.isPlaying, studio.stage.singer?.hum === singer.hum, !end.isSet || beat > from else { throw Failure.dropped }
            if end.isSet {
                // Less than a bar of somebody's voice is a change of mind, and should not take the place of a whole take.
                guard kind == .hum || beat - from >= Song.beatsPerBar else { throw Failure.dropped }
                return try await add(singer, nil)
            }
            if !isPrepared, beat > until - ahead {
                isPrepared = true
                await prepare(singer, until)
            }
            if beat > until + after * clock.now.beatsPerSecond {
                studio.stepBack(false)
                return try await add(singer, until)
            }
            show(beat - from, of: kind)
        }
    }

    /// How many beats they get: four bars, or all of a section that is shorter.
    private var round: Double { min(studio.song.length, Song.beats) }

    /// The bars of the section that they sang, up to `bar` or to where the song is now.
    private func sung(by singer: StageInput.Singer, to bar: Double?) -> Range<Double> {
        let bars = ((bar ?? studio.clock.now.beat) - singer.from) / Song.beatsPerBar, start = singer.hum.hum.start
        return start..<start + min(max((bars - 0.01).rounded(.up), 1) * Song.beatsPerBar, round)
    }

    private func show(_ beat: Double, of kind: Kind) {
        let bars = Int(round / Song.beatsPerBar), bar = min(Int(beat / Song.beatsPerBar) + 1, bars)
        let text = beat < -4 ? "Get ready to \(kind)" : beat < 0 ? "\(kind.rawValue.capitalized) in \(Int((-beat).rounded(.up)))" : "\(kind.doing), bar \(bar) of \(bars)"
        if caption != text { caption = text }
    }

    // MARK: - Humming

    /// The melody goes to the track they name, or else to the lead.
    func hum(for name: String? = nil) async throws -> Step {
        guard !isOn else { throw Failure.isBusy }
        let part = try melodyPart(name)
        // The melody starts on the very beat the humming ends. What is sung after it was prepared is added a little later.
        return try await listen(.hum, for: part, stepBack: 1, ahead: 0.6, after: 0.12) { singer, bar in
            if let changes = changes(from: singer.hum.hum, in: sung(by: singer, to: bar), to: part) { await studio.prepare(changes, at: bar) }
        } add: { singer, bar in
            let hum = singer.hum.hum
            guard let changes = changes(from: hum, in: sung(by: singer, to: bar), to: part) else { throw Failure.noMelody }
            return studio.add(did: "\(part.name) plays what you hummed", changes, at: bar ?? nextBar) { $0.hum = hum }
        }
    }

    private var nextBar: Double { Arrangement.nextBar(after: studio.clock.now.beat) }

    private func melodyPart(_ name: String?) throws -> Part {
        let song = studio.song
        if let (lane, track) = find(name ?? "lead", in: song) {
            guard track.instrument.hasPitch else { throw Failure.noPitch(track.name) }
            let pitches = track.notes.map(\.pitch).sorted()
            return Part(lane: lane, track: track, name: track.name, middle: pitches.isEmpty ? Lane.lead.middle : Double(pitches[pitches.count / 2]))
        }
        guard let lane = song.freeLane(for: .softLead) else { throw Failure.noRoom(.hum) }
        return Part(lane: lane, name: name.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Lead", middle: Lane.lead.middle)
    }

    private func find(_ name: String, in song: Song) -> (Lane, Track)? {
        guard let track = Phrases.find(name, in: song, lastVoice: studio.lastVoice) else { return nil }
        return Lane.allCases.first { song.tracks[$0]?.name == track.name }.map { ($0, track) }
    }

    /// Nil if there was no melody in it.
    private func changes(from hum: Hum, in beats: Range<Double>, to part: Part) -> [Change]? {
        var song = studio.song
        song.tracks[part.lane] = nil                                          // the old melody says nothing about the new one
        let notes = hum.notes(in: song, near: part.middle)
        guard notes.count > 1 else { return nil }
        if song.length != Song.beats {
            // Only four bars of it are new, and they become a block of their own.
            let own = notes.map { note in
                var note = note
                note.beat -= note.beat < beats.lowerBound ? beats.lowerBound - song.length : beats.lowerBound
                return note
            }
            return changes(to: part, with: Block(start: beats.lowerBound, length: beats.upperBound - beats.lowerBound, notes: own, period: beats.upperBound - beats.lowerBound)) { Track(name: part.name, instrument: .softLead, notes: []) }
        }
        guard let track = part.track else { return [.add(part.lane, Track(name: part.name, instrument: .softLead, notes: notes))] }
        return [.write(part.lane, notes, from: 0, to: Song.beats)] + (track.mix.isMuted ? [.mute(part.lane, false)] : [])
    }

    /// Puts a block on a track, or on a new one.
    private func changes(to part: Part, with block: Block, new: () -> Track) -> [Change] {
        let blocks = studio.song.blocks(on: part.lane, with: block)
        return (part.track == nil ? [.add(part.lane, new())] : []) + [.lay(part.lane, blocks)] + (part.track?.mix.isMuted == true ? [.mute(part.lane, false)] : [])
    }

    // MARK: - Singing

    /// How much is recorded before the first beat and after the last one, in seconds. Words don't begin and end on the beat.
    private static let around = 0.25

    /// The recording goes to the track they name. Otherwise it takes the place of the last one, or gets a track of its own if
    /// there is none, or if it is `another`.
    func sing(on name: String? = nil, isAnother: Bool = false) async throws -> Step {
        guard !isOn else { throw Failure.isBusy }
        let part = try voicePart(name, isAnother: isAnother), tape = Tape(), latest = Self.around + 0.12
        // With headphones on, the microphone hears nothing but the voice, and somebody who sings wants to hear the music.
        return try await listen(.sing, for: part, stepBack: studio.isPrivate ? 0 : 0.5, onto: tape, ahead: 1.6, after: latest) { singer, bar in
            // The voice is heard again on the very beat they stop. The last words are still missing in this one.
            if let take = await take(from: tape, of: singer, isDraft: true) { await studio.prepare(changes(with: take, in: sung(by: singer, to: bar), to: part), at: bar) }
        } add: { singer, bar in
            guard let take = await take(from: tape, of: singer, isDraft: false) else { throw Failure.noVoice }
            let changes = changes(with: take, in: sung(by: singer, to: bar), to: part)
            await studio.prepare(changes, at: bar ?? nextBar)
            guard !end.isDropped, studio.stage.singer?.hum === singer.hum else { throw Failure.dropped }
            return studio.add(did: part.track?.vocal == nil ? "Added your voice" : "\(part.name), sung again", changes, at: bar ?? nextBar) { $0.keep(take) }
        }
    }

    private func voicePart(_ name: String?, isAnother: Bool) throws -> Part {
        let song = studio.song
        if !isAnother, let name, let (lane, track) = find(name, in: song) {
            guard track.instrument == .vocals else { throw Failure.isNoVoice(track.name) }
            return Part(lane: lane, track: track, name: track.name, middle: lane.middle)
        }
        if !isAnother, name == nil, let last = studio.lastVoice, let track = song.tracks[last] { return Part(lane: last, track: track, name: track.name, middle: last.middle) }
        guard let lane = song.freeLane(for: .vocals) else { throw Failure.noRoom(.sing) }
        let names = Set(song.tracks.values.map(\.name)), usual = ["Vocals", "Backing vocals"] + (2...8).map { "Backing vocals \($0)" }
        return Part(lane: lane, name: name.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? usual.first { !names.contains($0) } ?? "Voice", middle: lane.middle)
    }

    /// Another recording keeps the voice that was chosen for the one before, even if that is in another section.
    private func changes(with take: Take, in beats: Range<Double>, to part: Part) -> [Change] {
        let new = Track(name: part.name, Vocal(take: take.id, isClean: take.isNoisy)), isWhole = studio.song.length == Song.beats
        guard let track = part.track else { return isWhole ? [.add(part.lane, new)] : changes(to: part, with: block(of: new.vocal!, take, in: beats)) { new } }
        var vocal = track.vocal ?? studio.form.sections.lazy.compactMap { $0.loop.tracks[part.lane]?.vocal }.first ?? Vocal(take: take.id)
        (vocal.take, vocal.isClean) = (take.id, take.isNoisy)
        guard isWhole else { return changes(to: part, with: block(of: vocal, take, in: beats)) { new } }
        return [.vocal(part.lane, vocal)] + (track.mix.isMuted ? [.mute(part.lane, false)] : [])
    }

    /// A recording goes round every sixteen beats. In a longer section it plays where it was sung, and the rest of the track stays.
    private func block(of vocal: Vocal, _ take: Take, in beats: Range<Double>) -> Block {
        Block(start: beats.lowerBound, length: beats.upperBound - beats.lowerBound, vocal, offset: take.line.start)
    }

    /// What was sung in the loop that began when they came in. Nil if there was nobody to be heard.
    private func take(from tape: Tape, of singer: StageInput.Singer, isDraft: Bool) async -> Take? {
        let clock = studio.clock, moment = clock.now, second = moment.beatsPerSecond, lead = Self.around, start = clock.time(of: singer.from)
        let samples = tape.samples(from: start - lead, to: start + Song.beats / second + lead), hum = singer.hum.hum
        // Without headphones, the microphone hears the music as well. Before they came in, it heard nothing else, unless they
        // sang along already. Taking out music that is hardly there would only harm the voice.
        let voice = hum.readings.filter { (0..<Song.beats).contains($0.beat) }.map(\.loudness).sorted(), before = hum.readings.filter { $0.beat < -0.5 }.map(\.loudness).sorted()
        guard let loud = voice.dropLast(voice.count / 10).last else { return nil }
        let room = before.count > 50 ? before[before.count / 2] : -100, isNoisy = loud - room < 22, during = -lead * second..<Song.beats + lead * second
        guard loud > -60 else { return nil }

        let made = await Task.detached(priority: .userInitiated) { () -> (take: Take, clean: [Float]?)? in
            let clean = isNoisy ? try? TakeFile.withoutMusic(samples, rate: TakeFile.rate) : nil, heard = clean.map { Tape.readings(of: $0, from: during.lowerBound, tempo: second * 60) }
            if let left = heard?.map(\.loudness).sorted() {
                // What is left without the music is the voice. Music alone leaves 15 dB less, and a voice half as loud as the music 9.
                guard let voice = left.dropLast(left.count / 10).last, voice > loud - 12 else { return nil }
            } else if loud < room + 5 { return nil }
            let line = Hum(start: hum.start.truncatingRemainder(dividingBy: Song.beats), heard.map { Hum(start: 0, $0).sung(during: during) } ?? hum.sung(during: during))
            // A draft is never written to a file, so it doesn't have to be packed.
            let sound = isDraft ? Data() : (try? TakeFile.pack(samples)) ?? Data()
            return (Take(tempo: second * 60, lead: lead, line: line, isNoisy: clean != nil, sound: sound), clean)
        }.value
        guard let made, isDraft || !made.take.sound.isEmpty else { return nil }
        studio.bring(made.take, samples: samples, clean: made.clean)
        return made.take
    }
}
