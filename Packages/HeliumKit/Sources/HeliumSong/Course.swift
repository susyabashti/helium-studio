/// The way a song is played: round and round with one of its turns, or all of them from start to end.
///
/// The music doesn't stop for a change. What was heard so far stays in the arrangement, because the stage still shows it, and
/// what is new begins on a beat that is yet to come.
public struct Course: Sendable {
    public private(set) var form: SongForm
    /// The place in the order that plays, or that would.
    public private(set) var turn = 0
    /// Stays with that turn, and doesn't go on to the next one. A song that is nothing but a loop always does.
    public private(set) var isLooping: Bool
    /// It only does that because the song is nothing but a loop right now, such as in an earlier version. Before that it went on from section
    /// to section, and it will again.
    private var goesOn = false
    public private(set) var arrangement: Arrangement
    /// It plays, or has been paused on its way. Before that, everything is as if it had always been there.
    public private(set) var isUnderWay = false

    /// The beat the song would have begun on, if it had been played up to here in its order.
    private var start = 0.0
    /// The beat on which another section takes over, unless the song just goes on to it. Whatever else changes before that has to wait.
    private var arrival = -Double.infinity
    /// While the session is told step by step, the beat on which the last step arrives.
    private var ending: Double?

    public init(_ form: SongForm, isLooping: Bool = true) {
        (self.form, self.isLooping) = (form, isLooping || form.isLoop)
        arrangement = Arrangement(always: form.section(in: 0).loop)
    }

    public var section: SongForm.Section { form.section(in: turn) }
    /// The session is being told, and there is more to come.
    public var isTelling: Bool { ending != nil }

    /// The beat the present turn began on.
    private var since: Double { start + form.beats(of: turn).lowerBound }

    /// How many beats the section that plays takes for one round.
    private var length: Double { section.loop.length }

    /// The beat on which a round of the section that plays began. The count-in belongs to the first one.
    private func round(at beat: Double) -> Double { since + max(((beat - since) / length).rounded(.down), beat < 0 ? 0 : -.infinity) * length }

    /// Where a round of another length would have begun, if just as much of it were over.
    private func round(at beat: Double, of other: Double) -> Double { beat - (beat - round(at: beat)).truncatingRemainder(dividingBy: other) }

    /// The place in the order that the song has reached, if it is played to its end.
    private func turn(at beat: Double) -> Int { form.turn(at: max(beat, arrival, 0) - start) }

    /// How many beats of the present turn are over. Round and round, it begins again when they are all over.
    public func passed(at beat: Double) -> Double {
        let turns = form.beats(of: turn), length = turns.upperBound - turns.lowerBound
        return isUnderWay ? max(beat - since, 0).truncatingRemainder(dividingBy: length) : 0
    }

    // MARK: - From the first beat on

    /// The present turn begins on beat 0, or another one. The needle writes its notes, unless they are there already.
    public mutating func begin(at other: Int? = nil, isWritten: Bool = false) {
        if let other { turn = clamped(other) }
        (isUnderWay, ending, start, arrival) = (true, nil, -form.beats(of: turn).lowerBound, -.infinity)
        arrangement = isWritten ? Arrangement(always: section.loop) : Arrangement(tempo: form.tempo)
        layOut(at: 0)
    }

    /// Tells how the song came to be: its steps arrive one after another, once round the loop each. After that, it goes on
    /// with the turn that the last one was about.
    public mutating func tell(_ session: Session) {
        (isUnderWay, isLooping, goesOn, arrival) = (true, true, false, -.infinity)
        arrangement = Arrangement(session, from: 0, spacing: Song.beats)
        ending = Double(max(session.steps.count { $0.isOn } - 1, 0)) * Song.beats
        follow(to: 0)
    }

    /// Back to where nothing plays, and to the first turn.
    public mutating func stop() {
        (isUnderWay, ending, turn) = (false, nil, 0)
        layOut(at: 0)
    }

    private mutating func layOut(at beat: Double, isEdit: Bool = false) {
        let isEdit = isEdit && beat >= arrival, beat = max(beat, arrival, 0)   // nothing is heard in the count-in
        if !isUnderWay {
            arrangement = Arrangement(always: section.loop)
        } else if isLooping {
            // Nobody can hear or see any more what is over since then, and a long evening should not slow the song down.
            arrangement.forget(before: beat - 2 * Song.beats)
            arrangement.loop(turn, of: form, since: since, at: beat, isEdit: isEdit)
        } else {
            arrangement.play(form, since: start, at: beat, isEdit: isEdit)
        }
    }

    /// Keeps up with the music. Answers whether there is more of it now than there was.
    @discardableResult
    public mutating func follow(to beat: Double) -> Bool {
        guard isUnderWay else { return false }
        if let ending {
            if let stretch = arrangement.stretch(at: beat), let place = form.order.firstIndex(where: { $0.section == stretch.section }) {
                (turn, start) = (place, stretch.from - form.beats(of: place).lowerBound)
            }
            if beat >= ending { self.ending = nil }
        } else if !isLooping {
            turn = turn(at: beat)
        } else if beat > arrangement.horizon - 4 * Song.beats {
            layOut(at: beat)
            return true
        }
        return false
    }

    /// The song has been played to its end.
    public func isOver(at beat: Double) -> Bool { isUnderWay && beat >= arrangement.end }

    // MARK: - Going somewhere else

    private func clamped(_ turn: Int) -> Int { min(max(turn, 0), form.order.count - 1) }

    /// Goes to another turn. Round and round, that happens on `beat`, and the ring turns on. A song that is played in its order
    /// jumps there, and so does one that is paused, for which there is no beat. Then this answers with the beat that the
    /// needle has to be put on. A needle that rests can't write anything, so then the notes are all there.
    public mutating func go(to other: Int, at beat: Double?) -> Double? {
        if isUnderWay, !isLooping || beat == nil {
            begin(at: other, isWritten: beat == nil)
            return 0
        }
        let other = clamped(other), begin = isUnderWay ? round(at: beat ?? 0, of: form.section(in: other).loop.length) : 0
        (turn, ending, arrival) = (other, nil, beat ?? 0)
        start = begin - form.beats(of: turn).lowerBound
        layOut(at: arrival)
        return nil
    }

    /// Moves the needle to a beat of the round that plays, and answers with the beat that it has to be put on. It finds everything as
    /// it is now, as if the round had begun like that. Nobody goes back to hear once more what they have just changed.
    public mutating func jump(to beat: Double, at now: Double) -> Double {
        follow(to: now)
        let round = round(at: now), beats = form.beats(of: turn)
        if isUnderWay, !isTelling {
            // The present turn plays in this round, whether it is still on its way or the song has just come to its end.
            let first = isLooping ? since : max(since, round + length - (beats.upperBound - beats.lowerBound))
            start = min(first, round) - beats.lowerBound
            // In the very first round, the needle would write all of the notes once more.
            if round == 0 { arrangement = Arrangement(always: section.loop) }
            arrival = -.infinity
            layOut(at: round, isEdit: true)
        }
        return round + beat
    }

    /// Moves the needle to a beat of the whole song, and answers with the beat that it has to be put on. Round and round, the turn that is
    /// there goes round from now on.
    public mutating func seek(to beat: Double) -> Double {
        let beat = min(max(beat, 0), form.beats - 0.001)
        turn = form.turn(at: beat)
        (isUnderWay, ending, arrival) = (true, nil, -.infinity)
        start = isLooping ? -form.beats(of: turn).lowerBound : 0
        arrangement = Arrangement(always: section.loop)
        layOut(at: 0)
        return beat + start
    }

    /// Which beat of the whole song is heard.
    public func place(at beat: Double) -> Double {
        guard isUnderWay else { return form.beats(of: turn).lowerBound }
        return isLooping ? form.beats(of: turn).lowerBound + passed(at: beat) : min(max(beat - start, 0), form.beats)
    }

    /// Stays with the turn that plays from now on, or goes on from here to the end of the song.
    public mutating func setLooping(_ isLooping: Bool, at beat: Double) {
        goesOn = false
        guard isLooping != self.isLooping, isLooping || !form.isLoop else { return }
        follow(to: beat)
        if !isLooping {
            // The round that plays now is one of those that the turn has in the song.
            let turns = form.beats(of: turn), round = round(at: max(beat, arrival)), passed = (round - since).truncatingRemainder(dividingBy: turns.upperBound - turns.lowerBound)
            start = round - max(passed, 0) - turns.lowerBound
        }
        (self.isLooping, ending) = (isLooping, nil)
        layOut(at: beat, isEdit: true)
    }

    // MARK: - Changes

    /// From `beat` on, the song is another one. What plays is still the same turn, wherever it is in the order by now. Round
    /// and round, it goes to `section` if there is one to go to.
    public mutating func change(to new: SongForm, at beat: Double, goingTo section: SongForm.Section.ID? = nil, isEdit: Bool = false) {
        // What plays right before that. By then, the song may have gone on to it.
        let last = min(isEdit ? beat : beat - 0.001, arrangement.end - 0.001)
        if isUnderWay, !isLooping { turn = turn(at: last) }
        let before = form, began = since, old = self.section.id, heard = arrangement.stretch(at: last)?.section
        let round = isLooping || last >= start + form.beats ? began : round(at: last), passed = beat - self.round(at: beat)
        form = new
        if new.isLoop { (goesOn, isLooping) = (goesOn || !isLooping, true) }
        let place = new.turn(like: turn, of: before, isLooping: isLooping)
        turn = clamped(place)
        // One that was taken out before it came leaves the loop where it is.
        if isLooping, let section = section ?? (new[old] == nil ? heard : nil), self.section.id != section, let other = new.order.firstIndex(where: { $0.section == section }) { turn = other }
        let beats = new.beats(of: turn)
        if !isLooping, place == new.order.count {
            (start, arrival) = (began - new.beats, beat)                      // nothing comes after what was taken out
        } else if self.section.id != old {
            // Just as much of it is over as was of the one before.
            (start, arrival) = (beat - passed.truncatingRemainder(dividingBy: length) - beats.lowerBound, beat)
        } else {
            // The round that plays is one of those that the turn has in the song.
            let begin = max(began, round + length - (beats.upperBound - beats.lowerBound))
            if begin > began { arrival = max(arrival, begin) }
            start = begin - beats.lowerBound
        }
        // If the song was over, whatever comes after its end now begins there.
        if beat >= arrangement.end { arrival = max(arrival, beat) }
        ending = nil
        layOut(at: beat, isEdit: isEdit)
        if goesOn, !new.isLoop { setLooping(false, at: beat) }
    }

    /// The same for a change to a single track that is heard at once. If the session is still being told, that goes on.
    public mutating func change(_ lane: Lane, in new: SongForm, at beat: Double) {
        guard isTelling else { return change(to: new, at: beat, isEdit: true) }
        form = new
        arrangement.change(lane, to: section.loop.tracks[lane], in: section.loop, at: beat, isEdit: true, since: since)
    }
}

extension SongForm {
    /// Where a turn of another song is in this one: the same section, the same time it comes. If it was taken out, that is what
    /// took its place, or the end. Whoever stays with a section doesn't mind which of its turns it is, as long as there is one.
    func turn(like turn: Int, of other: SongForm, isLooping: Bool) -> Int {
        guard other.order.indices.contains(turn) else { return 0 }
        // Every place has become a section of its own, and is where it was.
        if isUnrolled, !other.isUnrolled, order.count == other.order.count { return turn }
        var rest = other.order
        let section = rest.remove(at: turn).section, times = other.order.prefix(turn).count { $0.section == section }
        let places = !isLooping && order == rest ? [] : order.indices.filter { order[$0].section == section }
        return places.isEmpty ? other.order.prefix(turn).count { self[$0.section] != nil } : places[min(times, places.count - 1)]
    }
}
