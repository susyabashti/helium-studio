import Foundation
import HeliumSong
@testable import HeliumTalk
import Testing

struct SentenceTests {
    @Test func onlyOtherWordsAreWorthTelling() {
        let one = Sentence(" Add a cowbell. ", heard: "add a cowbell"), other = Sentence("Add a cowbell", heard: "At a cow bell.")
        #expect(one.text == "Add a cowbell." && one.heard == nil)
        #expect(other.heard == "At a cow bell.")
    }

    @Test func aRecordingIsASoundFile() {
        let file = Recording(samples: [1, -2, 300], rate: 16_000).file
        func number(at place: Int, _ size: Int) -> Int { file[place..<(place + size)].reversed().reduce(0) { $0 << 8 | Int($1) } }
        #expect(String(decoding: file[0..<4] + file[8..<16] + file[36..<40], as: UTF8.self) == "RIFFWAVEfmt data")
        let format = [number(at: 16, 4), number(at: 20, 2), number(at: 22, 2), number(at: 24, 4), number(at: 28, 4), number(at: 32, 2), number(at: 34, 2)]
        #expect(format == [16, 1, 1, 16_000, 32_000, 2, 16])
        #expect(number(at: 4, 4) == file.count - 8 && number(at: 40, 4) == 6)
        #expect(file.dropFirst(44).elementsEqual([1, 0, 0xfe, 0xff, 0x2c, 1]))
    }

    @Test func aMemoEndsSomewhere() {
        let memo = Memo()
        #expect(memo.recording == nil)
        for _ in 0..<3 { memo.add([Int16](repeating: 5, count: 50_000), rate: 1000) }
        #expect(memo.recording?.samples.count == 120_000 && memo.recording?.rate == 1000)
    }
}

struct DraftTests {
    @Test func theLastPartChangesUntilItIsFinal() {
        var script = Script()
        let texts = [("Turn", false), ("Turn down", false), ("Turn down the base.", true), (" And", false), (" And add cords", false), (" And add cords", true)].map { part, isFinal in
            script.hear(part, isFinal: isFinal) ? script.text : "="
        }
        #expect(texts == ["Turn", "Turn down", "Turn down the base.", "Turn down the base. And", "Turn down the base. And add cords", "="])
    }

    @Test func theEndComesInPieces() {
        var script = Script()
        let texts = [("Take the claps out of the", false), ("Take the", true), (" claps out", true), (" of the intro.", true)].map { part, isFinal in script.hear(part, isFinal: isFinal) ? script.text : "=" }
        #expect(texts == ["Take the claps out of the", "=", "=", "Take the claps out of the intro."])
    }

    /// What there is to see after each step: words that were heard, or a pair of words and what the scribe made of them.
    private func seen(_ steps: [(heard: String, text: String?)]) -> [String] {
        var draft = Draft(Proof(names: ["Organ", "House piano"]))
        return steps.map { heard, text in
            if let text { draft.read(heard, as: text) } else { draft.hear(heard) }
            return draft.text
        }
    }

    @Test func wordsArePutRightWhileSomebodyTalks() {
        let seen = seen([
            ("Um, can you", nil), ("Can you", "Can you?"), ("Um, can you like at some disco", nil), ("Can you like at some disco", "Can you add some disco"), ("Um, can you like at some disco cards.", nil),
            ("Can you like at some disco cards.", "Can you add some disco chords?"), ("Um, can you like at some disco cards, uh, in the chorus?", nil),
        ])
        #expect(seen == [
            "Can you", "Can you?", "Can you like at some disco", "Can you add some disco", "Can you add some disco cards", "Can you add some disco chords?", "Can you add some disco chords in the chorus?",
        ])
    }

    /// The ear changes its mind about the last words.
    @Test func whatStillHoldsIsKept() {
        let seen = seen([("Make the geek", nil), ("Make the geek", "Make the kick."), ("Make the geek louder.", nil), ("Make the geek louder.", "Turn up the kick."), ("Make the geek loud and clear", nil), ("Bake the geek", nil)])
        #expect(seen == ["Make the geek", "Make the kick", "Make the kick louder", "Make the kick louder", "Make the kick loud and clear", "Bake the geek"])
    }

    /// It takes a moment, and more may have been said meanwhile.
    @Test func aLateReadingIsOfTheStart() {
        var draft = Draft(Proof())
        draft.hear("Turn up the springs")
        draft.hear("Turn up the springs a bit")
        draft.read("Turn up the springs", as: "“Turn up the strings.”\n")
        #expect(draft.text == "Turn up the strings a bit" && !draft.isRead)
        draft.read("Turn up the springs a bit", as: "Turn up the strings a bit.")
        #expect(draft.text == "Turn up the strings a bit" && draft.isRead && draft.heard == "Turn up the springs a bit")
    }

    @Test func otherLanguagesStayAsTheyAre() {
        var draft = Draft(Proof(isEnglish: false))
        draft.hear("Mach es um, um zwei Töne höher.")
        #expect(draft.text == "Mach es um, um zwei Töne höher")
    }
}

struct ProofTests {
    private let proof = Proof(names: Phrases.studio + ["House piano", "Bass line", "Lead"])

    @Test(arguments: [
        [" kick jump and", " kick drum and", " kid drum and"], [" The orbit", " The organ"], [" more like the streams", " more like the strings"],
    ]) func theStudioTipsTheScales(guesses: [String]) { #expect(proof.best(of: guesses) == guesses[1]) }

    @Test(arguments: [
        [" a bit louder", " a beat louder"], [" keep the claps", " kick the claps"], [" and the piano", " add the piano"], [" in the first part", " in the verse part"], [" some summer rain", " some are rain"],
        [" The organ", " The orbit"], [" It’s quiet", " It’s quiet in the choir and strings"], [" "], [""],
    ]) func otherwiseItIsTheFirstGuess(guesses: [String]) { #expect(proof.best(of: guesses) == guesses[0]) }

    @Test func itHasToKnowTheLanguage() {
        #expect(Proof(names: ["Organ"], isEnglish: false).best(of: ["orbit", "organ"]) == "orbit")
        #expect(proof.best(of: []) == "")
    }

    @Test(arguments: [
        ("Um, can you, like, add some, uh, some disco drums?", "Can you add some disco drums?"),
        ("So I want, I want the bass to be, you know, a bit warmer.", "I want the bass to be a bit warmer."),
        ("Okay so basically, I'd like something, something darker.", "I'd like something darker."),
        ("Uh, at a, a tambourine on the, on the off-beats.", "Add a tambourine on the off-beats."),
        ("I’d like something. Um, something darker", "I’d like something darker"),
        ("That’s nice. Now, um, make it. Make it build up", "That’s nice. Now make it build up"),
        ("The kick, the kick is boring", "The kick is boring"),
        ("They sound, they sound boring", "They sound boring"),
        ("Give me a, an organ", "Give me an organ"),
        ("Bring in. Uh, a choir", "Bring in a choir"),
        ("Make the drums louder and the. Bass a bit softer", "Make the drums louder and the bass a bit softer"),
        ("Louder drums and. I’d like a choir", "Louder drums and I’d like a choir"),
        ("Um.", ""),
    ]) func thinkingAloudIsNoise(heard: String, text: String) { #expect(proof.tidied(heard) == text) }

    @Test(arguments: [
        "Bring the strings in, in the chorus.", "So far it's too quiet.", "Right channel only", "Okay", "I like it, it sounds good.", "Give me a four four beat.", "Something like a choir singing ah in the verse", "Make it sound like rain.", "Make it louder and louder", "Play it in A. More piano", "Turn it off. Bring the bass in.",
    ]) func whatMeansSomethingStays(heard: String) { #expect(proof.tidied(heard) == heard) }

    @Test(arguments: [
        ("The bass is too loud and the cake should hit harder", "The bass is too loud, and the kick should hit harder."),
        ("Can you ad a cow bell that follows the cards", "Can you add a cowbell that follows the chords?"),
        ("I'd like something darker in decorous", "I'd like something darker in the chorus"),
        ("Some disco codes in the minor and then the base", "Some disco chords in D minor and then the bass"),
        ("Can we have an intro for the drums come in", "Can we have an intro before the drums come in"),
        ("Okay, so basically I'd like, you know what, a lead", "I'd like a lead"),
        ("I mean the lead is like way too loud", "The lead is way too loud"),
        ("Can you make, can you add some drums", "Can you add some drums"),
        ("Give me a, what's it called, a cowbell", "Give me a cowbell"),
        ("Make the house piano louder, no wait, the organ", "Make the organ louder"),
        ("Take the strings out, actually no, keep the strings but make them softer", "Keep the strings but make them softer"),
        ("Put a filter on the, no, on everything but the drums", "Put a filter on everything but the drums"),
        ("Add 4 bars", "Add 4 bars"),
    ]) func aGoodReasonIsEnough(heard: String, answer: String) { #expect(proof.approves(answer, for: heard)) }

    @Test(arguments: [
        ("Bring back the organ but keep it quiet", "Mute the organ"),
        ("Make the drums a little louder", "Make the drums louder"),
        ("Take out the piano in the second verse", "Take out the house piano in the second verse"),
        ("Let's start with some disco chords", "Disco chords"),
        ("Make the piano louder", "Make the organ louder"),
        ("Make it louder", "Make it lower"),
        ("Don't touch the drums", "Touch the drums"),
        ("Add a synth that sounds like rain", "Add a synth that sounds rain"),
        ("Mute the drums, mute the bass", "Mute the bass"),
        ("Add a cowbell and a shaker and some claps, no wait, two claps", "Add two claps"),
        ("Make the piano louder, no wait, the", "Make the piano louder"),
        ("Can we have maybe eight bars", "Can we have eight bars"),
        ("What key is this in", "This song is in D minor"),
        ("Turn up the", "Turn up the volume"),
        ("Give me something slower", "I am a foundation model developed by Apple. Give me something slower"),
        ("Make it warmer", ""),
    ]) func gettingCarriedAwayIsNot(heard: String, answer: String) { #expect(!proof.approves(answer, for: heard)) }
}
