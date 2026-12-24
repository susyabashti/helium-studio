import Foundation
@testable import HeliumSong
import Testing

struct CourseTests {
    private let verse = 1, chorus = 2, bridge = 3

    /// Verse, chorus, verse, bridge, chorus: each has another bass note, and they last for 2, 1, 1, 1 and 2 rounds.
    private var form: SongForm {
        var form = SongForm(tempo: 120)
        form.apply(.renameSection(verse, "Verse"))
        form.apply(.add(.bass, Track(name: "Bass", instrument: .analogBass, notes: [Note(beat: 0, length: 1, pitch: 40 + verse)])))
        for (id, name) in [(chorus, "Chorus"), (bridge, "Bridge")] {
            form.apply(.addSection(id, name: name, like: verse))
            form.apply(.within(id, .write(.bass, [Note(beat: 0, length: 1, pitch: 40 + id)], from: 0, to: 16)))
        }
        form.apply(.order([.init(verse, times: 2), .init(chorus), .init(verse), .init(bridge), .init(chorus, times: 2)]))
        return form
    }

    /// The section that is heard at each of these beats, by its bass.
    private func heard(_ course: Course, _ beats: Double...) -> [Int?] { beats.map { course.arrangement.tracks(at: $0)[.bass]?.notes.first.map { $0.pitch - 40 } } }

    private func begun(at turn: Int = 0, isLooping: Bool) -> Course {
        var course = Course(form)
        course.setLooping(isLooping, at: 0)
        _ = course.go(to: turn, at: 0)
        course.begin()
        return course
    }

    @Test func beforeItBeginsItOnlyStandsThere() {
        var course = Course(form)
        #expect(!course.isUnderWay && course.isLooping && course.section.name == "Verse" && heard(course, -100, 0, 1000) == [1, 1, 1])
        #expect(course.go(to: 1, at: 0) == nil && course.section.name == "Chorus" && heard(course, 5) == [2])
        course.change(to: SongForm(), at: 0)
        #expect(course.turn == 0 && course.arrangement == Arrangement(always: Song()))
    }

    @Test func roundAndRound() {
        var course = begun(at: 1, isLooping: true)
        #expect(heard(course, -1, 0, 15, 16, 1000) == [nil, 2, 2, 2, 2] && !course.isOver(at: 1e6))
        // On the next bar, the ring turns on with another section.
        #expect(course.go(to: 3, at: 20) == nil)
        #expect(course.turn == 3 && heard(course, 19, 20, 31, 32, 500) == [2, 3, 3, 3, 3])
        course.follow(to: 200)
        #expect(course.turn == 3)
    }

    @Test func fromStartToEnd() {
        var course = begun(isLooping: false)
        #expect(heard(course, 0, 31, 32, 48, 64, 80, 111, 112) == [1, 1, 2, 1, 3, 2, 2, nil])
        let turns = [0.0, 31, 32, 50, 64, 80, 111.9].map { beat -> Int in
            course.follow(to: beat)
            return course.turn
        }
        #expect(turns == [0, 0, 1, 2, 3, 4, 4] && !course.isOver(at: 111.9) && course.isOver(at: 112))
        course.stop()
        #expect(course.turn == 0 && !course.isUnderWay && !course.isLooping && heard(course, 200) == [1])
    }

    @Test func aSongCanStartAnywhereAndJump() {
        var course = begun(at: 3, isLooping: false)
        #expect(heard(course, 0, 16, 47, 48) == [3, 2, 2, nil] && course.arrangement.end == 48)
        course.follow(to: 20)
        #expect(course.turn == 4)
        #expect(course.go(to: 2, at: 24) == 0, "The needle is put on beat 0, where the verse begins now")
        #expect(course.turn == 2 && heard(course, 0, 16, 32, 63) == [1, 3, 2, 2] && course.arrangement.end == 64)
    }

    @Test func itGoesOnFromTheRoundThatPlays() {
        // The verse has two rounds. The fourth time round is like the second one, so the chorus is next.
        var course = begun(isLooping: true)
        course.setLooping(false, at: 53)
        #expect(!course.isLooping && heard(course, 53, 63, 64, 80, 96) == [1, 1, 2, 1, 3] && course.arrangement.end == 144)
        // Of the third one, there is one more to go.
        course = begun(isLooping: true)
        course.setLooping(false, at: 33)
        #expect(heard(course, 47, 48, 63, 64) == [1, 1, 1, 2])
        // Before the first beat, everything is still ahead.
        course = begun(isLooping: true)
        course.setLooping(false, at: 0)
        #expect(heard(course, 0, 31, 32) == [1, 1, 2])
    }

    @Test func itStaysWithWhatPlays() {
        var course = begun(isLooping: false)
        course.setLooping(true, at: 50)
        #expect(course.turn == 2 && course.section.name == "Verse" && heard(course, 50, 64, 80, 1000) == [1, 1, 1, 1] && course.arrangement.end == .infinity)
        // And back again: the bridge comes after this verse.
        course.setLooping(false, at: 100)
        #expect(heard(course, 100, 111, 112) == [1, 1, 3])
    }

    /// Whatever else happens on the way to a section that somebody chose, it begins on its bar.
    @Test func nothingBringsTheNextSectionForward() {
        var course = begun(isLooping: true)
        _ = course.go(to: 1, at: 20)
        course.change(to: form, at: 17, isEdit: true)
        #expect(course.turn == 1 && heard(course, 17, 19.9, 20, 500) == [1, 1, 2, 2])
        course.setLooping(false, at: 18)
        course.follow(to: 18)
        #expect(course.turn == 1 && heard(course, 18, 19.9, 20, 31, 32, 48, 64) == [1, 1, 2, 2, 1, 3, 2])
        course.follow(to: 33)
        #expect(course.turn == 2)
        // It also has all of its rounds.
        course = begun(isLooping: true)
        _ = course.go(to: 1, at: 16)
        course.setLooping(false, at: 14)
        #expect(heard(course, 14, 15.9, 16, 31, 32) == [1, 1, 2, 2, 1])
        // It may be on its way because something has changed in it.
        course = begun(isLooping: true)
        course.change(to: form, at: 24, goingTo: chorus)
        course.change(to: form, at: 22, isEdit: true)
        #expect(heard(course, 23.9, 24) == [1, 2])
    }

    /// A needle that is moved finds everything as it is now, and not as it was when the round began.
    @Test func nobodyGoesBackToWhatIsOver() {
        // A section that has come in the middle of a round.
        var course = begun(isLooping: true)
        _ = course.go(to: 1, at: 24)
        #expect(course.jump(to: 2, at: 26) == 18 && heard(course, 15, 16, 18, 500) == [1, 2, 2, 2] && course.passed(at: 18) == 2)
        // One that is still on its way is there at once.
        _ = course.go(to: 3, at: 36)
        #expect(course.jump(to: 5, at: 31.5) == 21 && course.turn == 3 && heard(course, 21, 500) == [3, 3] && course.passed(at: 21) == 5)
        // So it is if the song goes on from there.
        course = begun(isLooping: true)
        _ = course.go(to: 1, at: 16)
        course.setLooping(false, at: 14)
        #expect(course.jump(to: 1, at: 14.5) == 1 && heard(course, 1, 15, 16, 32, 48) == [2, 2, 1, 3, 2])
        course.follow(to: 1)
        #expect(course.turn == 1)
        // Something that was changed by hand, in a song that plays on.
        course = begun(isLooping: false)
        var form = form
        form.apply(.within(verse, .write(.bass, [Note(beat: 0, length: 1, pitch: 49)], from: 0, to: 16)))
        course.change(.bass, in: form, at: 26)
        #expect(heard(course, 25, 26, 31, 32, 48) == [1, 9, 9, 2, 9])
        #expect(course.jump(to: 4, at: 27) == 20 && heard(course, 15, 20, 31, 32, 48, 112) == [1, 9, 9, 2, 9, nil])
        #expect(course.arrangement[.bass].last { $0.from <= 20 }?.isEdit == true, "The needle has nothing to write")
        // The needle alone changes nothing.
        let before = course.arrangement
        #expect(course.jump(to: 12, at: 34) == 44 && course.jump(to: 0, at: 44) == 32 && course.arrangement == before)
        // While the session is being told, the next step has to wait for its turn.
        course = Course(DiscoSession.session.form)
        course.tell(DiscoSession.session)
        course.follow(to: 20)
        let story = course.arrangement
        #expect(course.jump(to: 1, at: 20) == 17 && course.arrangement == story && course.isTelling)
        // In the count-in, the first round is as good as there.
        course = begun(isLooping: true)
        #expect(course.jump(to: 3, at: -1.5) == 3)
    }

    @Test func aLoopHasNoEnd() {
        var course = Course(SongForm(tempo: 120), isLooping: false)
        #expect(course.isLooping && course.form.isLoop && !form.isLoop)
        course.begin()
        course.setLooping(false, at: 8)
        #expect(course.isLooping && course.arrangement.end == .infinity)
        // One that lost its sections on the way goes on as a loop, and stays with it when there are more again.
        course = begun(isLooping: false)
        course.change(to: SongForm(tempo: 120), at: 40)
        #expect(course.isLooping && !course.isOver(at: 1e6))
        course.change(to: form, at: 500)
        #expect(course.isLooping && !course.isOver(at: 1e6))
    }

    @Test func itKnowsHowFarItIs() {
        var course = Course(form)
        #expect(course.passed(at: 100) == 0)
        course.begin()
        #expect([-2.0, 0, 5, 20, 31, 32, 50].map(course.passed(at:)) == [0, 0, 5, 20, 31, 0, 18], "The verse has two rounds")
        course.setLooping(false, at: 0)
        course.follow(to: 34)
        #expect(course.turn == 1 && course.passed(at: 34) == 2)
        // One that is paused doesn't wait for the next bar to be somewhere else.
        course = Course(form)
        course.begin()
        #expect(course.arrangement.parts.allSatisfy { $0.from == 0 }, "The needle writes its notes")
        #expect(course.go(to: 3, at: nil) == 0 && course.turn == 3 && heard(course, 0, 100) == [3, 3])
        #expect(course.arrangement.parts.allSatisfy { $0.from == -.infinity }, "Without any music, it can't write them, so they are all there")
    }

    /// Whatever happens to the order, the music goes on with what is playing.
    @Test func theOrderCanChangeOnTheWay() {
        var course = begun(isLooping: false), new = form
        course.follow(to: 50)
        new.apply(.order([.init(bridge), .init(verse), .init(chorus), .init(verse), .init(chorus), .init(chorus)]))
        course.change(to: new, at: 52)
        #expect(course.turn == 3 && heard(course, 52, 63, 64, 80, 96) == [1, 1, 2, 2, nil], "The second verse is the second verse")
        new.apply(.removeSection(verse))
        course.change(to: new, at: 56)
        #expect(course.turn == 2 && course.section.name == "Chorus" && heard(course, 55, 56, 63) == [1, 2, 2], "What took its place")
    }

    @Test func aLoopGoesWhereSomethingChanges() {
        var course = begun(isLooping: true), new = form
        new.apply(.within(chorus, .write(.bass, [Note(beat: 0, length: 1, pitch: 70)], from: 0, to: 16)))
        course.change(to: new, at: 24, goingTo: chorus)
        #expect(course.turn == 1 && heard(course, 23, 24, 100) == [1, 30, 30])
        // It is there already, and stays with the turn it has.
        _ = course.go(to: 4, at: 40)
        course.change(to: new, at: 44, goingTo: chorus)
        #expect(course.turn == 4)
        course.change(to: new, at: 48)
        #expect(course.turn == 4)
        // A song that is played from start to end isn't disturbed.
        var song = begun(isLooping: false)
        song.change(to: new, at: 4, goingTo: chorus)
        #expect(song.turn == 0 && heard(song, 4, 32) == [1, 30])
    }

    @Test func theSessionTellsItself() {
        var session = Session(title: "Test", tempo: 120)
        let bass = { (pitch: Int) in Track(name: "Bass", instrument: .analogBass, notes: [Note(beat: 0, length: 1, pitch: pitch)]) }
        session.add(did: "Added a bass", [.add(.bass, bass(41))])
        session.add(did: "Added a chorus", [.addSection(chorus, name: "Chorus", like: verse), .within(chorus, .write(.bass, bass(42).notes, from: 0, to: 16))])
        session.add(did: "Chorus first", [.order([.init(chorus), .init(verse)])])
        session.add(did: "Drums", [.add(.drums, bass(36))])
        var course = Course(session.form)
        course.tell(session)
        #expect(course.isTelling && course.section.name == "Loop" && course.turn == 1 && heard(course, 0, 16, 32, 48) == [1, 2, 2, 1])
        course.follow(to: 20)
        #expect(course.turn == 0 && course.isTelling)
        // Somebody turns the bass down while there is more to come. The drums still wait for their turn.
        session.add(did: "Quieter", [.level(.bass, -6)])
        course.change(.bass, in: session.form, at: 21)
        #expect(course.isTelling && course.arrangement.tracks(at: 30)[.bass]?.mix.level == -6 && course.arrangement.tracks(at: 47)[.drums] == nil && course.arrangement.tracks(at: 48)[.drums] != nil)
        course.follow(to: 49)
        #expect(!course.isTelling && course.isLooping && course.section.name == "Loop")
        course.setLooping(false, at: 60)
        #expect(course.arrangement.end == 64, "The verse is the end of this song")
    }

    /// Whether it goes round or on, a file that plays isn't touched.
    @Test func aFileKeepsItsPlace() {
        var form = form
        let clip = Clip(audio: "a", to: 60, beat: 2, tempo: 120, runsOn: true)
        form.apply(.add(.vocals, Track(name: "Voice", clip)))
        var course = Course(form)
        course.setLooping(false, at: 0)
        course.begin()
        func place(_ beat: Double) -> Double? { course.arrangement[.vocals].last { $0.from <= beat && beat < $0.to && $0.track.clip != nil }?.reel?.place(at: beat) }
        #expect(place(1) == nil && place(2) == 0 && place(40) == 38 && place(100) == 98 && course.arrangement[.vocals].count { $0.track.clip != nil } == 1)
        course.setLooping(true, at: 40)
        #expect(place(40) == 38 && place(47.5) == 45.5 && place(48) == 30, "Round and round with the chorus, there is only what belongs to it")
        course.setLooping(false, at: 70)
        #expect(place(70) == 36 && place(80) == 46, "And on into the verse")
    }
}
