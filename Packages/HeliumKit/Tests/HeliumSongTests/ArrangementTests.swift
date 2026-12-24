import HeliumSong
import Testing

struct ArrangementTests {
    let session = Arrangement(steps: DiscoSession.steps, from: 0, spacing: Song.beats)

    @Test func stepsArriveOneAfterAnother() {
        #expect(session.song(at: -1).isEmpty)
        #expect(Set(session.song(at: 0).keys) == [.drums, .chords])
        #expect(session.song(at: 15.9)[.chords]?.voice == .synth)
        #expect(session.song(at: 16)[.chords]?.voice == .organ)
        #expect(session.song(at: 200) == Song.fold(DiscoSession.steps))
        #expect(session.song(at: 200).count == Lane.allCases.count)
    }

    @Test func tracksThatStayTheSameAreLeftAlone() {
        let drums = session.parts.filter { $0.lane == .drums }
        #expect(drums.count == 1)
        #expect(drums.first?.to == .infinity)
    }

    @Test func aChangeReplacesWhatWasStillToCome() {
        var arrangement = session
        let full = Song.fold(DiscoSession.steps)
        arrangement.change(to: full, at: 20)
        #expect(arrangement.song(at: 19).count == 2)
        #expect(arrangement.song(at: 20) == full)
        #expect(arrangement.parts.allSatisfy { $0.from <= 20 && $0.from < $0.to })
    }

    @Test func aTrackCanBeRemoved() {
        var steps = DiscoSession.steps
        steps.append(Step(id: "quiet", said: "Drop the drums.", did: "Removed the drums", removed: [.drums]))
        #expect(Song.fold(steps)[.drums] == nil)
        #expect(Arrangement(steps: steps, from: 0, spacing: 16).song(at: 16 * 8)[.drums] == nil)
    }

    @Test func changesLandOnTheNextBar() {
        #expect(Arrangement.nextBar(after: 0) == 4)
        #expect(Arrangement.nextBar(after: 3.3) == 4)
        #expect(Arrangement.nextBar(after: 3.5) == 8)
    }

    @Test func everyNoteFitsInTheLoop() {
        for (lane, track) in DiscoSession.steps.flatMap({ $0.tracks }) {
            #expect(!track.notes.isEmpty, "\(lane.name)")
            #expect(track.notes.allSatisfy { $0.beat >= 0 && $0.beat < Song.beats && $0.length > 0 && $0.velocity > 0 && $0.velocity <= 1 }, "\(lane.name)")
        }
    }
}
