import Foundation
import HeliumSong
import HeliumSound
import HeliumTalk
import Observation

/// Somebody hums along for one time round the loop, and what they hum becomes a track.
@MainActor @Observable
final class Humming {
    private let studio: Studio
    private let ear: Ear

    init(in studio: Studio, with ear: Ear) {
        self.studio = studio
        self.ear = ear
    }

    enum Failure: LocalizedError, Equatable {
        case isBusy, notAllowed, noRoom, noPitch(String), noMelody
        /// The person changed their mind.
        case dropped

        var errorDescription: String? {
            switch self {
            case .isBusy: "Helium is listening to a hum already"
            case .notAllowed: "Allow the microphone in System Settings"
            case .noRoom: "All 7 tracks are in use. Say which one to hum for"
            case .noPitch(let name): "\(name) can’t play a melody"
            case .noMelody: "No clear melody came through. Try again, a little louder"
            case .dropped: "The person stopped humming."
            }
        }
    }

    /// What to say meanwhile. Nil when nobody hums.
    private(set) var caption: String?
    var isOn: Bool { caption != nil }
    private var end = Flag()

    /// Takes what there is so far.
    func finish() { end.set() }
    func drop() { end.drop() }

    /// Counts the person in and listens to them. The melody goes to the track they name, or else to the lead. `words` are
    /// what they said to get here.
    func hum(for name: String? = nil, said words: String? = nil) async throws -> Step {
        guard !isOn else { throw Failure.isBusy }
        let part = try part(name)
        guard await ear.askToListen() else { throw Failure.notAllowed }
        guard !isOn else { throw Failure.isBusy }

        let end = Flag(), clock = studio.clock, singer = studio.makeRoom(on: part.lane, near: part.middle), from = singer.from, until = from + Song.beats
        self.end = end
        caption = "Get ready to hum"
        let listening = Task {
            try await ear.hum(from: clock.time(of: from), until: { end.isSet }) { time, pitch, loudness in
                singer.hum.add(Hum.Reading(beat: clock.read(at: time).beat - from, pitch: pitch, loudness: loudness))
            }
        }
        var trouble: (any Error)?
        Task { do { try await listening.value } catch { trouble = error } }
        defer {
            end.set()
            caption = nil
            studio.closeRoom()                                                // unless the hum has become a step
        }

        var isPrepared = false
        while true {
            try? await Task.sleep(for: .milliseconds(15))
            if let trouble { throw trouble }
            let beat = clock.now.beat
            guard !end.isDropped, studio.isPlaying, studio.stage.singer?.hum === singer.hum, !end.isSet || beat > from else { throw Failure.dropped }
            if end.isSet { return try add(singer.hum.hum, said: words, to: part, at: Arrangement.nextBar(after: beat)) }
            // The melody starts on the very beat the humming ends. What is sung after this moment is added a little later.
            if !isPrepared, beat > until - 0.6 {
                isPrepared = true
                if let changes = changes(from: singer.hum.hum, to: part) { studio.prepare(changes, at: until) }
            }
            if beat > until + 0.12 * clock.now.beatsPerSecond { return try add(singer.hum.hum, said: words, to: part, at: until) }
            show(beat - from)
        }
    }

    private func show(_ beat: Double) {
        let text = beat < -4 ? "Get ready to hum" : beat < 0 ? "Hum in \(Int((-beat).rounded(.up)))" : "Humming, bar \(min(Int(beat / Song.beatsPerBar) + 1, 4)) of 4"
        if caption != text { caption = text }
    }

    // MARK: - Where it goes

    private struct Part {
        var lane: Lane
        /// Nil if it is a new track.
        var track: Track?
        var name: String
        /// The pitch it is played around.
        var middle: Double
    }

    private func part(_ name: String?) throws -> Part {
        let song = studio.session.song
        if let track = Phrases.find(name ?? "lead", in: song), let lane = Lane.allCases.first(where: { song.tracks[$0]?.name == track.name }) {
            guard !track.instrument.isKit, !track.instrument.isPercussion else { throw Failure.noPitch(track.name) }
            let pitches = track.notes.map(\.pitch).sorted()
            return Part(lane: lane, track: track, name: track.name, middle: pitches.isEmpty ? 70 : Double(pitches[pitches.count / 2]))
        }
        guard let lane = (Instrument.softLead.lanes + Lane.allCases).first(where: { song.tracks[$0] == nil }) else { throw Failure.noRoom }
        return Part(lane: lane, name: name.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "Lead", middle: 70)
    }

    /// Nil if there was no melody in it.
    private func changes(from hum: Hum, to part: Part) -> [Change]? {
        var song = studio.session.song
        song.tracks[part.lane] = nil                                          // the old melody says nothing about the new one
        let notes = hum.notes(in: song, near: part.middle)
        guard notes.count > 1 else { return nil }
        guard let track = part.track else { return [.add(part.lane, Track(name: part.name, instrument: .softLead, notes: notes))] }
        return [.write(part.lane, notes, from: 0, to: Song.beats)] + (track.mix.isMuted ? [.mute(part.lane, false)] : [])
    }

    private func add(_ hum: Hum, said words: String?, to part: Part, at bar: Double) throws -> Step {
        guard let changes = changes(from: hum, to: part) else { throw Failure.noMelody }
        studio.saying = words
        defer { studio.saying = nil }
        return studio.add(hum, did: "\(part.name) plays what you hummed", changes, at: bar)
    }
}
