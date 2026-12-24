import CoreGraphics
import Foundation
import HeliumSong
@testable import HeliumStage
import HeliumStageTypes
import Testing
import simd

/// A verse and a chorus, while one gives way to the other.
struct SectionTests {
    private static let form: SongForm = {
        let bass = [0.5, 4, 8.5, 12].map { Note(beat: $0, length: 1, pitch: 47) }, line = [Note(beat: 0, length: 3, pitch: 81), Note(beat: 8, length: 3, pitch: 77)]
        var session = DiscoSession.session
        session.add(did: "Added a chorus", [.renameSection(1, "Verse"), .addSection(2, name: "Chorus", like: 1)])
        session.add(did: "It sounds different", [
            .within(2, .write(.bass, bass, from: 0, to: 16)), .within(2, .write(.lead, line, from: 0, to: 16)), .within(2, .rest(.piano, true)), .within(2, .rest(.drums, true)),
        ])
        session.add(did: "Verse, chorus, verse", [.order([.init(1), .init(2), .init(1)])])
        return session.form
    }()

    /// A note in the picture, and the beat of the song that it begins on.
    private struct Seen: Hashable { var color: SIMD3<Float>, row: Float, beat: Double }

    /// How bright each note is that can be seen at all, one lane or all of them.
    private func notes(_ lane: Lane? = nil, in director: StageDirector, at beat: Double) -> [Seen: Float] {
        let middle = beat - Double(director.frame.uniforms.needle) * Song.beats
        return (director.frame.shortNotes + director.frame.longNotes).reduce(into: [:]) { seen, note in
            guard lane == nil || note.color == lane!.look.color else { return }
            let start = middle + Double(note.position - note.halfLength) * Song.beats
            seen[Seen(color: note.color, row: (note.row * 1000).rounded(), beat: (start * 48).rounded() / 48), default: 0] += note.strength
        }
    }

    /// Plays from one beat to another, and hands over every picture. Answers which beat the last one is of.
    @discardableResult
    private func play(_ director: inout StageDirector, _ input: inout StageInput, from: Double, to: Double, each: (Double, StageDirector) -> Void = { _, _ in }) -> Double {
        input.isIdle = false
        var last = from
        for beat in stride(from: from, to: to, by: Song.defaultTempo / 3600) {
            director.update(input, clock: Moment(beat: beat, isPlaying: true), seconds: 1 / 60, size: [1280, 800])
            each(beat, director)
            last = beat
        }
        return last
    }

    /// The largest step in brightness from one picture to the next, at any place of the loop where nothing is struck just then.
    private struct Steps {
        var largest = Float(0)
        private var last: [Seen: Float] = [:]

        mutating func look(at notes: [Seen: Float], _ beat: Double) {
            let now = notes.reduce(into: [Seen: Float]()) { places, note in
                places[Seen(color: note.key.color, row: note.key.row, beat: Double((Int((note.key.beat * 48).rounded()) + 768) % 768) / 48), default: 0] += note.value
            }
            if !last.isEmpty {
                for place in Set(last.keys).union(now.keys) where abs(remainder(place.beat - beat + 0.03, 16)) > 0.05 { largest = max(largest, abs((now[place] ?? 0) - (last[place] ?? 0))) }
            }
            last = now
        }
    }

    @Test func theNextSectionComesTowardTheNeedle() {
        var director = StageDirector(), input = StageInput(), steps = Steps()
        input.arrangement = Arrangement(Self.form)
        play(&director, &input, from: 6, to: 30) { beat, director in
            steps.look(at: notes(in: director, at: beat), beat)
            // Every place shows the section that plays there, and nothing is written by the needle.
            let bass = notes(.bass, in: director, at: beat).filter { $0.value > 0.01 }
            #expect(bass.keys.allSatisfy { ($0.beat >= 16) == [16.5, 20, 24.5, 28, 32.5].contains($0.beat) || $0.beat >= 32 }, "\(beat)")
            #expect(director.frame.shortNotes.allSatisfy { $0.written > 1000 })
        }
        #expect(steps.largest < 0.06)
        var early = StageDirector()
        let beat = play(&early, &input, from: 10.6, to: 11.4)
        #expect(notes(.bass, in: early, at: beat).contains { $0.key.beat == 16.5 && $0.value > 0.5 })
        #expect(early.frame.lines.count == 2)
    }

    @Test func aPageTurnsInTheTimeline() {
        var director = StageDirector(), input = StageInput(), steps = Steps()
        input.arrangement = Arrangement(Self.form)
        input.view = .timeline
        let end = play(&director, &input, from: 4, to: 17.5) { beat, director in
            guard beat > 14 else { return }
            #expect(director.frame.uniforms.unroll > 0.999)
            steps.look(at: notes(in: director, at: beat), beat)
        }
        #expect(steps.largest < 0.2)
        #expect(Set(notes(.bass, in: director, at: end).filter { $0.value > 0.01 }.keys.map(\.beat)) == [16.5, 20, 24.5, 28])
    }

    @Test func somebodyWhoGoesToAnotherSectionSeesItAtOnce() {
        for view in [StageInput.View.ring, .timeline] {
            var director = StageDirector(), input = StageInput(), steps = Steps(), song = Arrangement(tempo: Self.form.tempo)
            song.loop(0, of: Self.form, at: 0)
            input.arrangement = song
            input.view = view
            play(&director, &input, from: 20, to: 35.9)
            song.loop(1, of: Self.form, at: 36)
            input.arrangement = song
            let end = play(&director, &input, from: 35.9, to: 37.5) { beat, director in steps.look(at: notes(in: director, at: beat), beat) }
            #expect(steps.largest < 0.2)
            let bass = notes(.bass, in: director, at: end).filter { $0.value > 0.05 }.keys.map(\.beat)
            // On the ring, what was played before stays as it was. In the timeline, this is the page to work on.
            if view == .ring { #expect(bass.contains { $0 < 36 } && bass.filter { $0 >= 36 }.sorted() == [36, 40.5, 44]) } else { #expect(bass.sorted() == [32.5, 36, 40.5, 44]) }
        }
    }

    @Test func theNeedleGoesBackToTheStart() {
        for view in [StageInput.View.ring, .timeline] {
            var director = StageDirector(), input = StageInput(), course = Course(Self.form)
            course.begin()
            (input.arrangement, input.view) = (course.arrangement, view)
            play(&director, &input, from: 0, to: 8)
            // Even in the first round, it doesn't have to write everything once more.
            let start = course.jump(to: 0, at: 8)
            input.arrangement = course.arrangement
            play(&director, &input, from: start, to: start + 0.1)
            #expect(director.frame.glass.count == 7 && director.frame.glass.allSatisfy { $0.alpha > 0.99 })
            #expect((director.frame.shortNotes + director.frame.longNotes).allSatisfy { $0.written > 60 })
            // When another song takes the place of this one, its notes still shine as they did, under a needle of their own.
            play(&director, &input, from: start + 0.1, to: 7.9)
            input.take += 1
            play(&director, &input, from: 0, to: 0.2)
            let notes = director.frame.shortNotes + director.frame.longNotes
            #expect(Set(notes.map { ($0.late * 16).rounded() }) == (view == .ring ? [0] : [0, 8]))
            // Nobody hears those on beat 8 any more.
            let next = notes.filter { $0.late != 0 && abs(($0.position - $0.halfLength + 0.5) * 16 - 8) < 0.01 }
            #expect(next.isEmpty == (view == .ring) && next.allSatisfy { $0.flash == 0 })
        }
    }

    @Test func aSongWaitsAtItsStart() {
        for view in [StageInput.View.ring, .timeline] {
            var director = StageDirector(), input = StageInput()
            input.arrangement = Arrangement(Self.form)
            (input.view, input.isCalm) = (view, true)
            let beat = play(&director, &input, from: -2, to: -1)
            #expect(director.frame.glass.count == 7 && director.frame.glass.allSatisfy { $0.alpha == 1 })
            let seen = notes(in: director, at: view == .ring ? beat : 0).filter { $0.value > 0.01 }.keys
            #expect(seen.count > 40 && seen.allSatisfy { $0.beat >= 0 })
            if view == .timeline { #expect(abs(Double(director.frame.needle.x) - TimelineLayout(in: CGSize(width: 1280, height: 800), shares: TimelineLayout.shares()).frame.minX) < 1) }
        }
    }

    @Test func whenASongIsOverItsRingsRest() {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(Self.form)
        let end = play(&director, &input, from: 44, to: 58) { beat, director in
            if beat > 48.1 { #expect((director.frame.shortNotes + director.frame.longNotes).allSatisfy { $0.strength < 0.01 || beat + Double($0.position - $0.halfLength) * 16 < 48.01 }) }
            if beat > 50 { #expect(director.frame.shortNotes.allSatisfy { $0.flash < 0.01 }) }
        }
        #expect(director.frame.glass.count == 7 && director.frame.glass.allSatisfy { abs($0.alpha - 0.38) < 0.01 })
        #expect(director.frame.lines.isEmpty && notes(in: director, at: end).values.allSatisfy { $0 < 0.01 })
    }

    @Test func aTrackThatRestsIsDim() throws {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(Self.form)
        play(&director, &input, from: 14, to: 22)
        let alpha = { (lane: Lane) in try #require(director.frame.glass.first { Int($0.lane) == Lane.families.firstIndex(of: lane)! }).alpha }
        #expect(try alpha(.piano) < 0.4 && alpha(.drums) < 0.4 && alpha(.bass) == 1)
    }

    /// The chorus has no drums, but the last kicks before it still cross the water.
    @Test func ripplesOutliveTheirSection() {
        var director = StageDirector(), input = StageInput(), last: [Float] = []
        input.arrangement = Arrangement(Self.form)
        play(&director, &input, from: 14, to: 17) { _, director in
            let ripples = withUnsafeBytes(of: director.frame.uniforms.ripples) { Array($0.bindMemory(to: SIMD4<Float>.self)) }.map(\.y)
            #expect(ripples.contains { $0 > 0.02 })
            last = ripples
        }
        #expect(last.count { $0 > 0.01 } >= 2)
    }

    /// Whoever presses the button for one section only just before the next one sees that one go, and not a hole where it was.
    @Test func aPlanCanChange() {
        var director = StageDirector(), input = StageInput(), steps = Steps(), song = Arrangement(Self.form)
        input.arrangement = song
        let start = play(&director, &input, from: 6, to: 11), note = notes(.bass, in: director, at: start).keys.first { $0.beat == 16.5 }?.row ?? 0
        song.loop(0, of: Self.form, at: 12)
        for (from, to) in [(11.0, 13.0), (13, 14)] {
            input.arrangement = song
            let end = play(&director, &input, from: from, to: to) { beat, director in steps.look(at: notes(in: director, at: beat), beat) }
            let chorus = notes(.bass, in: director, at: end)[Seen(color: Lane.bass.look.color, row: note, beat: 16.5)] ?? 0
            #expect(from == 11 ? chorus < 0.01 : chorus > 0.9)
            song.play(Self.form, since: 0, at: 13)
        }
        #expect(steps.largest < 0.25)
    }
}

/// Songs with more tracks than families.
struct NestTests {
    private func play(_ director: inout StageDirector, _ input: inout StageInput, from: Double, to: Double, each: (StageDirector) -> Void = { _ in }) {
        input.isIdle = false
        for beat in stride(from: from, to: to, by: Song.defaultTempo / 3600) {
            director.update(input, clock: Moment(beat: beat, isPlaying: true), seconds: 1 / 60, size: [1280, 800])
            each(director)
        }
    }

    /// Every ring there is, each with what its family plays in the demo.
    private var full: Song {
        var song = DiscoSession.session.song
        song.tracks[.vocals] = Track(name: "Strings", instrument: .strings, notes: song.tracks[.chords]!.notes)
        for lane in Lane.allCases { song.tracks[lane] = song.tracks[lane.family] }
        return song
    }

    @Test func thereIsRoomForAllOfThem() {
        var director = StageDirector(), input = StageInput()
        input.arrangement = Arrangement(always: full)
        play(&director, &input, from: 16, to: 17)
        let offsets = director.frame.glass.map(\.offset), notes = full.tracks.values.reduce(0) { $0 + $1.notes.count }, melodies = Lane.lead.relatives.reduce(0) { $0 + full.tracks[$1]!.notes.count }
        #expect(director.frame.glass.map(\.lane) == (0..<24).map(Float.init))
        #expect(zip(offsets, offsets.dropFirst()).allSatisfy { $0 - $1 > 0.02 } && abs(offsets[0] - (Lane.drums.look.radius - STAGE_RADIUS)) < 1e-5 && abs(offsets[23] - (Lane.vocals.look.radius - STAGE_RADIUS)) < 1e-5)
        #expect(director.frame.shortNotes.count + director.frame.longNotes.count == notes - melodies && notes < StageFrame.maximumNotes)
        #expect(director.frame.light.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        #expect((0..<24).allSatisfy { row in director.frame.light[(row * Int(StageLightWidth))..<((row + 1) * Int(StageLightWidth))].contains { $0.max() > 0.05 } })
        #expect(Set(Lane.allCases.map(\.look.color)).count == 24)
    }

    @Test func eightRingsAreWhereTheyAlwaysWere() {
        var nest = Nest()
        nest.hold(Set(Lane.families.dropFirst(2)), over: nil)
        for lane in Lane.families {
            let look = nest.look(lane.look, on: lane)
            #expect(look.radius == lane.look.radius && look.halfHeight == lane.look.halfHeight && look.rowHeight == lane.look.rowHeight)
        }
        #expect(nest.thickness == 1)
    }

    /// A new ring grows out of the middle, and the others only make room for it.
    @Test func ringsMakeRoomWithoutAJump() {
        var director = StageDirector(), input = StageInput(), song = DiscoSession.session.song, fastest = Float(0), beat = 0.0
        input.arrangement = Arrangement(always: song)
        for new in [nil, Lane.drums.relatives[1], Lane.bass.relatives[1], Lane.lead.relatives[1], Lane.vocals, Lane.vocals.relatives[1]] {
            if let new { song.tracks[new] = song.tracks[.chords] }
            input.arrangement.change(to: song, at: beat)
            let lanes = Lane.allCases.filter { song.tracks[$0] != nil }
            var last: [Lane: Float] = [:]
            play(&director, &input, from: beat, to: beat + 4) { director in
                guard director.frame.glass.count == lanes.count else { return }
                let rings = Dictionary(uniqueKeysWithValues: zip(lanes, director.frame.glass.map(\.offset)))
                for (lane, offset) in rings where lane != new { fastest = max(fastest, abs(offset - (last[lane] ?? offset))) }
                last = rings
            }
            beat += 4
        }
        let offsets = director.frame.glass.map(\.offset)
        #expect(fastest > 0.0005 && fastest < 0.006)
        #expect(offsets.count == 12 && zip(offsets, offsets.dropFirst()).allSatisfy { $0 - $1 > 0.03 })
    }

    @Test func theInnermostEmptyRingsMakeWayFirst() {
        let few = Lane.needed(for: [.drums, .bass, .drums.relatives[1]], usual: Lane.families)
        #expect(few == [.drums, .drums.relatives[1], .bass, .chords, .piano, .tambourine, .arpeggiator, .lead])
        #expect(Lane.needed(for: Lane.allCases, usual: Lane.families) == Lane.allCases && Lane.needed(for: [], usual: Lane.band) == Array(Lane.band))
        #expect(TimelineLayout.lanes(for: [.vocals]) == [.drums, .bass, .chords, .piano, .tambourine, .arpeggiator, .vocals])
    }
}

/// A sound file has no notes. What there is to see is how loud it is.
struct SoundFileTests {
    /// Half a second of sound, then half a second of nothing, for 12 seconds, and in the end one that is quieter.
    private static let file = Audio(id: "pulse", name: "Pulse", kind: "wav", seconds: 12, loudness: Data((0..<480).map { $0 >= 400 ? 128 : $0 % 40 < 20 ? 255 : 0 }))

    private func draw(_ clip: Clip, at beat: Double, _ change: (inout StageInput) -> Void = { _ in }) throws -> (line: StageLine, path: [StagePathPoint], glass: StageGlass) {
        var director = StageDirector(), input = StageInput(), song = Song()
        song.tempo = 120
        song.tracks[.vocals] = Track(name: "Pulse", clip)
        input.arrangement = Arrangement(always: song)
        (input.audio, input.isIdle, input.isCalm) = ([Self.file.id: Self.file], false, true)
        change(&input)
        for step in 0..<3 { director.update(input, clock: Moment(beat: beat + Double(step) / 30, beatsPerSecond: 2, isPlaying: true), seconds: 1 / 60, size: [1280, 800]) }
        #expect(director.frame.lines.count == 1 && director.frame.shortNotes.isEmpty)
        return (try #require(director.frame.lines.first), Array(director.frame.path.prefix(Int(StagePathLength))), try #require(director.frame.glass.first))
    }

    @Test func itsLineIsAsThickAsItIsLoud() throws {
        // At 120 beats per minute, each beat has half a second: one with sound, and one without.
        let clip = Clip(audio: "pulse", to: 8), (_, path, _) = try draw(clip, at: 18), at = { (beat: Double) in path[Int(beat * 64)].width }
        for beat in 0..<16 { #expect(beat % 2 == 0 ? at(Double(beat) + 0.5) > 0.99 : at(Double(beat) + 0.5) == 0) }
        #expect(path.allSatisfy { $0.height == 0 })
        // Played twice as fast, the pulses are half as long, and there is nothing after 8 beats of it.
        let fast = try draw(Clip(audio: "pulse", to: 8, tempo: 60), at: 18).path
        #expect(fast[16].width > 0.99 && fast[48].width == 0 && fast[80].width > 0.99 && fast[8 * 64 + 16].width == 0)
    }

    @Test func aFileThatIsLongerThanTheLoopRunsOn() throws {
        // It takes two rounds, and is quieter from second 10, which is beat 4 of the second one.
        let clip = Clip(audio: "pulse", to: 12), first = try draw(clip, at: 8).path, second = try draw(clip, at: 16 + 9).path
        #expect(first[4 * 64 + 32].width > 0.99 && second[4 * 64 + 32].width > 0.1 && second[4 * 64 + 32].width < 0.6)
        #expect(second[8 * 64 + 32].width == 0)
        // On the ring, the far side already shows what is about to come: at beat 12, that is the second round up to beat 4.
        let ring = try draw(clip, at: 12).path
        #expect(ring[3 * 64 + 32].width == 0 && ring[2 * 64 + 32].width > 0.99 && ring[4 * 64 + 32].width > 0.99)
    }

    @Test func theTimelineHasRoomToShowIt() throws {
        let clip = Clip(audio: "pulse", to: 8), ring = try draw(clip, at: 18), straight = try draw(clip, at: 18) { ($0.view, $0.lanes) = (.timeline, TimelineLayout.lanes(for: [.vocals])) }
        #expect(ring.line.radius < ring.glass.halfHeight * 0.3)
        #expect(straight.line.radius > straight.glass.halfHeight * 0.7 && straight.line.radius < straight.glass.halfHeight)
    }

    @Test func aFileThatIsMissingIsNotDrawn() {
        var director = StageDirector(), input = StageInput(), song = Song()
        song.tracks[.vocals] = Track(name: "Gone", Clip(audio: "gone", to: 8))
        input.arrangement = Arrangement(always: song)
        director.update(input, clock: Moment(beat: 1, isPlaying: true), seconds: 1 / 60, size: [1280, 800])
        #expect(director.frame.lines.isEmpty && director.frame.glass.count == 1)
    }
}
