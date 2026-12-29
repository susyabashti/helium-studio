import Foundation
@testable import HeliumAgent
import HeliumSong
import HeliumSound
import Testing

@MainActor
struct MakingSoundsTests {
    let desk = TestDesk()

    @discardableResult
    private func answer(_ tool: String, _ arguments: String = "{}") async -> ToolAnswer {
        let answer = await Tools.answer(ToolCall(tool: tool, arguments: arguments), on: desk) { _ in nil } hum: { _ in throw Refusal("") } sing: { _ in throw Refusal("") }
        if let place = answer.sound { try? FileManager.default.removeItem(at: place) }
        return answer
    }

    @discardableResult
    private func succeed(_ tool: String, _ arguments: String = "{}", _ location: SourceLocation = #_sourceLocation) async -> String {
        let answer = await answer(tool, arguments)
        #expect(!answer.isError, "\(answer.text)", sourceLocation: location)
        return answer.text
    }

    private func refuse(_ tool: String, _ arguments: String, _ words: String, _ location: SourceLocation = #_sourceLocation) async {
        let (steps, sounds) = (desk.session.steps, desk.sounds), answer = await answer(tool, arguments)
        #expect(answer.isError && answer.text.contains(words), "\(answer.text)", sourceLocation: location)
        #expect(desk.session.steps == steps && desk.sounds == sounds, "A refused call changes nothing", sourceLocation: location)
    }

    private static let horn = #"{"name":"Desert horn","about":"Many horns in a wide valley","note":"C3","recipe":{"layers":[{"source":"saw","players":7,"cutoff":[[0,300],[0.1,1500]],"drive":0.2}],"finish":{"space":0.4}}}"#

    @Test func undoTakesBackWhatHappenedToASound() async {
        _ = desk.add(did: "A whole song from the loop", [.tempo(100)])
        await succeed("sound_make", #"{"sounds":[\#(Self.horn)]}"#)
        let made = desk.sounds
        #expect(await succeed("sound_set", #"{"sound":"Desert horn","dials":{"size":0.5},"keep":true}"#).contains("is bigger now"))
        #expect(desk.sounds.kept.first?.dials == [.size: 0.5])

        // The last thing first, and the song stays as it is.
        let answer = await succeed("undo")
        #expect(answer.hasPrefix("Took it back: “Desert horn” is bigger now and is in the pack “My sounds”.") && answer.contains("nothing in the song has changed"), "\(answer)")
        #expect(desk.sounds.isLike(made) && desk.session.steps.allSatisfy(\.isOn))
        #expect(await succeed("undo", #"{"on":true}"#).hasPrefix("Did it again: ") && desk.sounds.kept.first?.dials == [.size: 0.5])
        await succeed("undo")

        // Where a track plays the sound, both go back together.
        await succeed("track_add", #"{"name":"Horns","instrument":"Desert horn","notes":[{"beats":[0],"pitches":["D3"]}]}"#)
        #expect(await succeed("sound_set", #"{"sound":"Desert horn","dials":{"size":0.5}}"#).hasPrefix("Step 3:"))
        #expect(await succeed("undo").contains("Step 3, “Desert horn is bigger now”, is off. The sound itself is as it was, too."))
        #expect(desk.sounds.isLike(made) && desk.session.song.tracks.values.first { $0.name == "Horns" }?.sound?.dials == [:])
        #expect(await succeed("undo", #"{"on":true}"#).contains("is back. The sound itself is changed again, too.") && desk.sounds.ideas[0].dials == [.size: 0.5])
    }

    @Test func undoGoesBackThroughAllThatHappened() async {
        let dials = { [desk] in desk.sounds.ideas.first { $0.name == "Desert horn" }?.dials }
        _ = desk.add(did: "A whole song from the loop", [.tempo(100)])
        await succeed("sound_make", #"{"sounds":[\#(Self.horn)]}"#)
        await succeed("sound_set", #"{"sound":"Desert horn","dials":{"size":0.5}}"#)
        await succeed("sound_set", #"{"sound":"Desert horn","dials":{"brightness":0.3}}"#)
        _ = desk.add(did: "Louder", [.tempo(110)])
        await succeed("sound_set", #"{"sound":"Desert horn","dials":{"distance":0.2}}"#)
        #expect(await succeed("undo").contains("farther away") && dials() == [.size: 0.5, .brightness: 0.3])
        #expect(await succeed("undo").contains("“Louder”, is off"))
        #expect(await succeed("undo").contains("brighter") && dials() == [.size: 0.5])
        #expect(await succeed("undo").contains("bigger") && dials() == [:])
        #expect(await succeed("undo").contains("Made “Desert horn”") && desk.sounds.all.isEmpty)
        #expect(await succeed("undo").contains("“A whole song from the loop”, is off"))

        // And all the way forward again.
        await succeed("undo", #"{"step":1,"on":true}"#)
        for expected in [[:], [.size: 0.5], [.size: 0.5, .brightness: 0.3]] as [[Dial: Double]] {
            await succeed("undo", #"{"on":true}"#)
            #expect(dials() == expected)
        }
        #expect(await succeed("undo", #"{"on":true}"#).contains("“Louder”, is back"))
        await succeed("undo", #"{"on":true}"#)
        #expect(dials() == [.size: 0.5, .brightness: 0.3, .distance: 0.2])

        // A step that is taken out by its number doesn't stand in the way of what came after it.
        await succeed("undo", #"{"step":1}"#)
        #expect(await succeed("undo").contains("farther away") && desk.session.steps[1].isOn)
        // After something new, nobody can go forward to what was undone.
        await succeed("sound_set", #"{"sound":"Desert horn","dials":{"length":0.4}}"#)
        #expect(desk.soundChanges.allSatisfy(\.isOn) && desk.soundChanges.count == 4)
    }

    @Test func whatIsDoneForOneRequestIsUndoneAtOnce() async {
        desk.request = UUID()
        await succeed("sound_make", #"{"sounds":[\#(Self.horn)]}"#)
        desk.request = UUID()
        await succeed("sound_set", #"{"sound":"Desert horn","dials":{"size":0.5}}"#)
        await succeed("sound_set", #"{"sound":"Desert horn","dials":{"brightness":0.3}}"#)
        #expect(await succeed("undo").hasPrefix("Took it back: “Desert horn” is bigger now, and “Desert horn” is brighter now."))
        #expect(desk.sounds.ideas.first?.dials == [:])

        #expect(await succeed("sound_set", #"{"sound":"Desert horn","dials":{"start":0.5}}"#).contains("“Desert horn” starts harder now."))
        #expect(await succeed("sound_set", #"{"sound":"Desert horn","dials":{"start":0,"length":0.4}}"#).contains("“Desert horn” is longer and starts softer now."))
        #expect(await succeed("sound_set", #"{"sound":"Desert horn","dials":{"start":0.2,"length":0,"size":0.3}}"#).contains("“Desert horn” is shorter and bigger, and starts harder now."))

        // Two sounds that tracks play, for one request.
        await succeed("sound_make", #"{"sounds":[\#(Self.horn),\#(Self.horn.replacing("Desert", with: "Forest"))]}"#)
        for name in ["Desert", "Forest"] { await succeed("track_add", #"{"name":"\#(name)","instrument":"\#(name) horn","notes":[{"beats":[0],"pitches":["D3"]}]}"#) }
        let before = desk.sounds
        for name in ["Desert", "Forest"] { await succeed("sound_set", #"{"sound":"\#(name) horn","dials":{"size":0.5}}"#) }
        let after = desk.sounds, steps = desk.session.steps.suffix(2).map(\.id)
        desk.setSteps(steps, isOn: false)
        #expect(desk.setSoundChanges(for: steps, isOn: false) && desk.sounds.isLike(before))
        desk.setSteps(steps, isOn: true)
        #expect(desk.setSoundChanges(for: steps, isOn: true) && desk.sounds.isLike(after))
    }

    @Test func ideasThatNobodyKeptAreStillThere() async {
        await succeed("sound_make", #"{"sounds":[\#(Self.horn)]}"#)
        await succeed("sound_set", #"{"sound":"Desert horn","dials":{"size":0.5}}"#)
        await succeed("sound_make", #"{"sounds":[\#(Self.horn.replacing("Desert", with: "Forest"))]}"#)
        let list = await succeed("sounds_get")
        #expect(list.contains("- “Forest horn”") && list.contains("Made before and not kept, but still there under their names: “Desert horn”."), "\(list)")
        await succeed("sound_set", #"{"sound":"desert horn","keep":true}"#)
        #expect(desk.sounds.kept.map(\.name) == ["Desert horn"] && desk.sounds.kept[0].dials == [.size: 0.5] && desk.sounds.passed.isEmpty)
        #expect(desk.sounds.ideas.map(\.name) == ["Forest horn"])
    }

    @Test func aSoundFromNothingIsHeardAndThenPlayed() async throws {
        let made = await answer("sound_make", #"{"sounds":[\#(Self.horn),{"name":"Low thunder","kind":"hit","note":"E1","recipe":{"layers":[{"source":"noise","shape":[[0,1],[2,0]]}]}}]}"#)
        #expect(!made.isError && made.sound != nil, "\(made.text)")
        #expect(made.text.contains("Made “Desert horn” and “Low thunder”. They hear them now, one after the other"))
        #expect(made.text.contains("“Low thunder” (from second 1)"), "\(made.text)")
        #expect(desk.auditions == [["Desert horn", "Low thunder"]] && desk.session.steps.isEmpty)
        #expect(desk.sounds.ideas.map(\.home) == [48, 28] && desk.sounds.ideas.map(\.kind) == [.notes, .hit])

        let added = await succeed("track_add", #"{"name":"Horns","instrument":"desert horn","notes":[{"pitches":["E2","B2"],"beats":[0,8],"length":6}]}"#)
        #expect(added.contains("added Horns, Desert horn, 4 notes"), "\(added)")
        let lane = try #require(desk.session.song.tracks.first { $0.value.name == "Horns" }?.key)
        #expect(desk.session.song.tracks[lane]?.sound?.id == desk.sounds.ideas[0].id)
        #expect(await succeed("session_get").contains("“Desert horn”, which was made here"))
        #expect(await succeed("notes_write", #"{"track":"desert horn","notes":[{"pitches":["E2"],"beats":[4]}]}"#).contains("Horns"))
        _ = await succeed("track_update", #"{"track":"Horns","instrument":"Trumpet"}"#)
        #expect(desk.session.song.tracks[lane]?.sound == nil && desk.session.song.tracks[lane]?.instrument == .trumpet)
        _ = await succeed("track_update", #"{"track":"Horns","instrument":"Desert horn"}"#)
        #expect(desk.session.song.tracks[lane]?.sound?.name == "Desert horn")
    }

    @Test func aTrackTakesItRightAway() async throws {
        _ = await succeed("track_add", #"{"name":"Lead","instrument":"trumpet","notes":[{"pitches":["E4"],"beats":[0]}]}"#)
        let made = await succeed("sound_make", #"{"track":"Lead","sounds":[\#(Self.horn)]}"#)
        #expect(made.contains("Step 2: Lead plays “Desert horn” now.") && desk.auditions.isEmpty)
        #expect(desk.session.song.tracks.values.first?.sound?.name == "Desert horn" && desk.session.steps.last?.did == "Lead plays Desert horn")
        await refuse("sound_make", #"{"track":"Lead","sounds":[{"name":"Tins","hits":[{"drum":"kick","recipe":{"layers":[{"source":"sine"}]}}]}]}"#, "mean nothing to Tins")
        await refuse("sound_make", #"{"track":"Bass","sounds":[\#(Self.horn)]}"#, "Bass")
    }

    @Test func theDialsMakeAnotherVersionAndTheSongFollows() async throws {
        _ = await succeed("sound_make", #"{"sounds":[\#(Self.horn)],"play":false}"#)
        #expect(desk.auditions.isEmpty)
        let first = desk.sounds.ideas[0]
        #expect(await succeed("sound_set", #"{"sound":"Desert horn","dials":{"brightness":-0.4,"distance":0.5}}"#).contains("“Desert horn” is darker and farther away now. They hear it now."))
        let second = desk.sounds.ideas[0]
        #expect(second.dials == [.brightness: -0.4, .distance: 0.5] && second.parent == first.id && desk.auditions == [["Desert horn"]])

        _ = await succeed("track_add", #"{"name":"Horns","instrument":"Desert horn","notes":[{"pitches":["E2"],"beats":[0]}]}"#)
        let turned = await succeed("sound_set", #"{"sound":"Horns","dials":{"brightness":0.2},"keep":"Desert pack","name":"Sun horn"}"#)
        #expect(turned.contains("Step 2: “Sun horn” is brighter now, is called “Sun horn” now and is in the pack “Desert pack”."), "\(turned)")
        #expect(desk.auditions.count == 1, "The song plays it")
        let track = try #require(desk.session.song.tracks.values.first)
        #expect(track.sound?.dials == [.brightness: 0.2, .distance: 0.5] && track.sound?.name == "Sun horn" && track.sound == desk.sounds.kept.first)
        #expect(desk.sounds.packs.map(\.name) == ["Desert pack"] && desk.sounds.ideas.isEmpty)

        let list = await succeed("sounds_get")
        #expect(list.contains("Pack “Desert pack”:\n- “Sun horn”: Many horns in a wide valley; plays notes, best around C3; played by Horns"), "\(list)")
        let one = await answer("sounds_get", #"{"sound":"sun horn"}"#)
        #expect(one.sound != nil && one.text.contains("brightness 0.2 (darker to brighter)") && one.text.contains(#""source":"saw""#) && desk.auditions.count == 1)
        #expect(await succeed("sound_set", #"{"sound":"Sun horn","remove":true}"#).contains("the song keeps its copy"))
        #expect(desk.sounds.all.isEmpty && desk.session.song.tracks.values.first?.sound?.name == "Sun horn")
        #expect(await succeed("sounds_get").contains("Only in this song:"))
        await refuse("sound_set", #"{"sound":"Sun horn"}"#, "Say what to change")
        await refuse("sound_set", #"{"sound":"Sun horn","dials":{"warmth":1}}"#, "brightness, size, start, roughness, length and distance")
        await refuse("sound_set", #"{"sound":"Sun horn","dials":{"size":4}}"#, "from -1, smaller, to 1, bigger")
        await refuse("sound_set", #"{"sound":"Moon","play":true}"#, "no sound called Moon")
    }

    @Test func aKitHasTheDrumsThatItWasGiven() async {
        let kit = #"{"name":"Desert drums","hits":[{"drum":"kick","name":"War drum","recipe":{"layers":[{"source":"sine","hertz":41,"shape":[[0,1],[1,0]]}]}},{"drum":"clap","recipe":{"layers":[{"source":"noise","shape":[[0,1],[0.2,0]]}]}}]}"#
        let made = await succeed("sound_make", #"{"sounds":[\#(kit)]}"#)
        #expect(made.contains("- kick, “War drum”: "), "\(made)")
        _ = await succeed("track_add", #"{"name":"Drums","instrument":"Desert drums","notes":[{"pitches":["kick"],"beats":[0,4]}]}"#)
        #expect(desk.session.song.tracks.values.first?.instrument == .ownKit)
        await refuse("track_add", #"{"name":"More","instrument":"Desert drums","notes":[{"pitches":["cowbell"],"beats":[0]}]}"#, "has no cowbell. It has kick and clap.")
    }

    @Test func whatIsWrongIsSaidInAWayThatHelps() async {
        await refuse("sound_make", "{}", "sounds is missing")
        await refuse("sound_make", #"{"sounds":[{"recipe":{"layers":[{"source":"saw"}]}}]}"#, "needs a name")
        await refuse("sound_make", #"{"sounds":[{"name":"A"}]}"#, "“A” has no recipe")
        await refuse("sound_make", #"{"sounds":[{"name":"A","recipe":{"layers":[{"source":"kazoo"}]}}]}"#, "kazoo")
        await refuse("sound_make", #"{"sounds":[{"name":"A","recipe":{"layers":[{"source":"saw","cutof":3}]}}]}"#, "cutof")
        await refuse("sound_make", #"{"sounds":[{"name":"A","note":"H9","recipe":{"layers":[{"source":"saw"}]}}]}"#, "such as E2 or C4")
        await refuse("track_add", #"{"name":"A","instrument":"kazoo","notes":[{"pitches":["E4"],"beats":[0]}]}"#, "make it with sound_make")
        // Some write an object as text.
        #expect(await succeed("sound_make", #"{"sounds":[{"name":"A bell","recipe":"{\"layers\":[{\"source\":\"body\",\"partials\":[[1,1,3],[2.76,0.5,1]]}]}"}]}"#).contains("Made “A bell”"))
    }

    @Test func itSaysWhereARecordingIsDifferent() async {
        let file = Audio(id: "a", name: "My tune", kind: "wav", seconds: 3, tempo: 132, bar: 0.5, key: "E minor", loudness: Data(repeating: 200, count: 120))
        desk.reference = Reference(file, at: URL(filePath: "/Audio/a.wav"), recording: Recording(samples: [0, 1], rate: 10))
        desk.goal = desk.portrait
        #expect(await succeed("sound_make", #"{"sounds":[\#(Self.horn)]}"#).contains("is close to that of the recording"))
        desk.goal?.octaves[0] = -30
        desk.goal?.octaves[4] = -4
        #expect(await succeed("sound_make", #"{"sounds":[\#(Self.horn)]}"#).contains("it has 24 dB more from 45 to 90 Hz, 10 dB less from 720 to 1440 Hz."))
    }

    @Test func aSoundCanBeMadeOfRecordings() async throws {
        let id = String(repeating: "a", count: 64), other = String(repeating: "b", count: 64)
        desk.files = ["oud.wav": Audio(id: id, name: "oud", kind: "wav", seconds: 2, key: "D minor", source: "https://example.org/oud.wav"), "door.wav": Audio(id: other, name: "door", kind: "wav", seconds: 1)]
        let made = await succeed("sound_make", #"{"sounds":[{"name":"Desert oud","recipe":{"layers":[{"source":{"file":"https://example.org/oud.wav","credit":"Somebody, CC0","loop":true},"level":-3},{"source":[{"file":"https://example.org/door.wav","from":0.1,"to":0.4,"note":"D4"}]}]}}]}"#)
        #expect(made.contains("“oud”, 2 seconds long: seconds 0.01 to 2 are used. Helium hears the note D3 in it, 12 cents high, which it puts right."), "\(made)")
        #expect(made.contains("“door”, 1 second long") || made.contains("“door”, 1 seconds long: seconds 0.1 to 0.4 are used. Helium hears no single note in it."), "\(made)")
        let sound = desk.sounds.ideas[0], snippets = sound.hits[0].design.snippets
        #expect(snippets == [Snippet(file: id + ".wav", from: 0.01, to: 2, note: 50.12, loop: .somewhere), Snippet(file: other + ".wav", from: 0.1, to: 0.4, note: 62)])
        #expect(sound.files.map(\.credit) == ["Somebody, CC0", nil])

        // The song knows its files, and lets go of them with the sound.
        _ = await succeed("track_add", #"{"name":"Oud","instrument":"Desert oud","notes":[{"pitches":["D3"],"beats":[0]}]}"#)
        #expect(desk.form.audio == [id, other] && desk.session.audio.map(\.id) == [id, other] && desk.session.tidy.audio.count == 2)
        let again = try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(desk.session))
        #expect(again.song.tracks.values.first?.sound == sound)

        #expect(sound.home == 62)
        let hit = await succeed("sound_make", #"{"sounds":[{"name":"Oud hit","kind":"hit","recipe":{"layers":[{"source":{"file":"https://example.org/oud.wav"}}]}}]}"#)
        #expect(hit.contains("It sounds as it is.") && desk.sounds.ideas[0].hits[0].design.snippets[0].note == nil && desk.sounds.ideas[0].home == 60)
        _ = await succeed("sound_set", #"{"sound":"Oud","play":true}"#)

        // Its recipe can be used for another version as it is.
        let recipe = await succeed("sounds_get", #"{"sound":"Desert oud"}"#)
        #expect(recipe.contains("Made with “oud” from https://example.org/oud.wav, Somebody, CC0 and “door”."), "\(recipe)")
        let text = try #require(recipe.components(separatedBy: "recipe: ").last)
        _ = await succeed("sound_make", #"{"sounds":[{"name":"Deeper oud","like":"Desert oud","recipe":\#(text)}]}"#)
        #expect(desk.sounds.ideas[0].hits == sound.hits && desk.sounds.ideas[0].files.map(\.id) == [id, other])

        await refuse("sound_make", #"{"sounds":[{"name":"A","recipe":{"layers":[{"source":{"file":"recording"}}]}}]}"#, "haven't dropped a recording")
        await refuse("sound_make", #"{"sounds":[{"name":"A","recipe":{"layers":[{"source":{"file":"https://example.org/none.wav"}}]}}]}"#, "nothing at")
        await refuse("sound_make", #"{"sounds":[{"name":"A","recipe":{"layers":[{"source":{"file":"https://example.org/oud.wav","from":5,"to":6}}]}}]}"#, "only 2 seconds long")
        await refuse("sound_make", #"{"sounds":[{"name":"A","recipe":{"layers":[{"source":{"file":"https://example.org/oud.wav","loop":[1.5,0.5]}}]}}]}"#, "[start, end]")
    }

    @Test func aPlugInBecomesASound() async throws {
        let kind = PlugIn.Kind(type: 1, code: 2, maker: 3)
        desk.instruments = [PlugIn.Model(kind: kind, name: "Surge XT", maker: "Surge Synth Team"), PlugIn.Model(kind: kind, name: "DLSMusicDevice", maker: "Apple")]
        #expect(await succeed("plugins_find").contains("2 of the 2 instruments on this Mac"))
        #expect(await succeed("plugins_find", #"{"search":"surge"}"#).contains("Presets of Surge XT: Warm Pad, Glass Bell"))
        let made = await succeed("sound_make", #"{"sounds":[{"name":"Fog","recipe":{"layers":[{"source":{"plugin":"surge","preset":"Warm Pad","parameters":{"Cutoff":0.4}},"players":3},{"source":"noise","level":-30}]}}]}"#)
        #expect(made.contains("recordings of 3 of its notes") && desk.recorded == ["Surge XT Warm Pad -1 Cutoff=0.4 -1"], "\(made)")
        let fog = try #require(desk.sounds.ideas.first), parts = fog.hits[0].design.snippets
        #expect(parts.map(\.note) == [40, 60, 80] && parts.allSatisfy { $0.loop == .somewhere } && fog.files.map(\.name) == ["Surge XT Warm Pad"] && fog.hits[0].design.layers[0].value(.players) == 3)
        _ = await succeed("sound_make", #"{"sounds":[{"name":"Zap","kind":"hit","recipe":{"layers":[{"source":{"plugin":"DLSMusicDevice","program":127,"note":"C5"}}]}}]}"#)
        #expect(desk.recorded.last == "DLSMusicDevice - 127  72")
        await refuse("sound_make", #"{"sounds":[{"name":"Fog","recipe":{"layers":[{"source":{"plugin":"Massive"}}]}}]}"#, "no instrument called Massive")
    }

    @Test func aLargePackIsSearched() async throws {
        let blip = Design([.init(.wave(.sine), [.shape: [(0, 1), (0.1, 0)]])])
        desk.samples = [OwnSound(name: "Night kit", kind: .kit, [.init(name: "Kick 1", drum: .kick, blip), .init(name: "Clap 1", drum: .clap, blip)])]
            + (1...30).map { OwnSound(name: "Kick \($0)", about: "Kick", kind: .hit, blip) } + (1...20).map { OwnSound(name: "Clap \($0)", about: "Clap", kind: .hit, blip) }
        let added = await succeed("pack_add", #"{"file":"https://example.org/Night.zip","credit":"Somebody, CC0"}"#)
        #expect(added.contains("Pack “Night” with 51 sounds: Kick (30, such as “Kick 1”), Clap (20, such as “Clap 1”). Find"), "\(added)")
        #expect(added.contains("“Night kit” is a kit with kick and clap.") && added.contains("2 files were left out"))
        let list = await succeed("sounds_get")
        #expect(list.contains("Find them with search") && !list.contains("Clap 7"))
        #expect(await succeed("sounds_get", #"{"search":"clap night"}"#).components(separatedBy: "\n").count == 21 - 1)
        #expect(await succeed("sounds_get", #"{"search":"cowbell"}"#).contains("No sound of theirs"))
        #expect(await succeed("track_add", #"{"name":"Beat","instrument":"night kit","notes":[{"pitches":["kick"],"beats":[0,4]}]}"#).contains("Night kit"))
        await refuse("pack_add", "{}", "file is missing")
    }

    /// The recipes that agents read have to work, and to sound like what they say.
    @Test func theExampleInTheTextIsARealSound() async throws {
        let text = Tools.makingSounds, start = try #require(text.range(of: "An epic brass section:\n")).upperBound
        let made = await answer("sound_make", #"{"sounds":[{"name":"Epic","note":"C3","recipe":\#(text[start...])}],"play":false}"#)
        #expect(!made.isError, "\(made.text)")
        let sound = try #require(desk.sounds.ideas.first), taste = await Tryout.taste(sound), words = Tools.describe(try #require(taste.portraits.first))
        #expect(words.contains("goes on for as long as it is held") && words.contains("wide"), "\(words)")
        #expect(Recording(taste).rate == 24_000 && abs(Recording(taste).seconds - taste.seconds) < 0.001)
        for tool in Tools.all { #expect((try? JSONSerialization.jsonObject(with: Data(tool.schema.utf8))) != nil, "\(tool.name)") }
        #expect(Tools.waits("sound_make") && Tools.waits("sounds_get") && Tools.waits("sound_set") && Tools.waits("pack_add"))
    }
}
