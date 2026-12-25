@testable import HeliumAgent
import HeliumSong
@testable import HeliumSound
import Testing

/// What Helium tells an agent about the sound of its changes, with the real instruments. The changes that miss here are those that
/// agents have made in trials.
@MainActor
struct AnswerTests {
    private let desk = TestDesk(), hearing = Hearing(rate: 48_000, sources: .init { _ in nil } file: { _ in nil } tones: { _ in nil })

    init() {
        desk.session = DiscoSession.session
        desk.ear = { [hearing] in await hearing.listen(to: $0) }
    }

    /// What it heard, or nil if it had nothing to say.
    private func heard(_ tool: String, _ arguments: String, _ location: SourceLocation = #_sourceLocation) async -> String? {
        let answer = await Tools.answer(ToolCall(tool: tool, arguments: arguments), on: desk, nextSentence: { _ in nil }, hum: { _ in throw CancellationError() }, sing: { _ in throw CancellationError() })
        #expect(!answer.isError, "\(answer.text)", sourceLocation: location)
        return answer.text.firstRange(of: "Helium listened: ").map { String(answer.text[$0.upperBound...]) }
    }

    private static let pad = #"{"name":"Pad","instrument":"warm pad","level":-3,"notes":[{"pitches":["D4","F4","A4"],"beats":[0],"length":8,"repeat_every":8}]}"#

    @Test func aSmallStepIsCalledOne() async {
        #expect(await heard("track_add", Self.pad) == nil)
        #expect(await heard("effect_set", #"{"track":"pad","effect":"lowpass","amount":0.4}"#) == "Nobody will notice this change to Pad. Take a bigger step, or try something else.")
        #expect(await heard("mix_set", #"{"track":"pad","level":-4}"#) == "Most people won't notice this change to Pad. Take a bigger step.")
        #expect(await heard("effect_set", #"{"track":"pad","effect":"lowpass","amount":0.9}"#) == "Pad alone: a bit darker and clearly quieter than before.")
        #expect(await heard("track_update", #"{"track":"lead","instrument":"super saw"}"#)?.hasPrefix("Lead alone: much brighter") == true)
    }

    /// Each step is small, but the person only hears the last one.
    @Test func itIsComparedWithWhatPlays() async {
        desk.stillHeard = desk.form
        #expect(await heard("mix_set", #"{"track":"piano","level":-1}"#)?.contains("notice") == true)
        #expect(await heard("mix_set", #"{"track":"piano","level":-2}"#) == nil)
        #expect(await heard("mix_set", #"{"track":"piano","level":0}"#)?.contains("Nobody will notice") == true)
    }

    @Test func itKnowsWhatHappensToTheDrums() async {
        #expect(await heard("effect_set", #"{"track":"drums","effect":"drive","amount":0.4}"#)?.hasSuffix("In the whole song, the drums stand out clearly less than before.") == true)
        desk.session = DiscoSession.session
        desk.stillHeard = desk.form
        var told: [String] = []
        for lane in Lane.allCases where lane != .drums {
            guard let track = desk.session.song.tracks[lane] else { continue }
            if let more = await heard("mix_set", #"{"track":"\#(track.name)","level":-6}"#) { told.append(more) }
        }
        // It says so when there is something new to say, and not again after every other change.
        #expect(told == ["In the whole song, the drums stand out a bit more than before.", "In the whole song, the drums stand out clearly more than before."])
    }

    @Test func aTrackThatNobodyHearsIsNoticed() async {
        #expect(await heard("track_add", #"{"name":"Strings","instrument":"strings","level":-20,"notes":[{"pitches":["D4","A4"],"beats":[0],"length":16}]}"#)
            == "Strings can hardly be heard behind the other tracks. Turn it up, or give it a place of its own, higher or lower.")
        #expect(await heard("mix_set", #"{"track":"strings","level":0}"#) == nil)
    }

    @Test func itIsSilentWhereThereIsNothingToSay() async {
        #expect(await heard("tempo_set", #"{"bpm":90}"#) == nil)
        #expect(await heard("mix_set", #"{"track":"lead","mute":true}"#) == nil)
        #expect(await heard("mix_set", #"{"track":"bass","pan":0.2}"#) == nil)
        #expect(await heard("notes_write", #"{"track":"bass","notes":[{"pitches":["D2"],"beats":[0,2],"repeat_every":4}]}"#) == nil)
        desk.silenced = [.piano]
        #expect(await heard("mix_set", #"{"track":"piano","level":-1}"#) == nil)
        (desk.silenced, desk.ear) = ([], nil)
        #expect(await heard("mix_set", #"{"track":"piano","level":-1}"#) == nil)
    }
}
