import Foundation
import Testing
@testable import HeliumSong

struct DesignTests {
    private func read(_ json: String) throws -> Design { try JSONDecoder().decode(Design.self, from: Data(json.utf8)) }

    private func mistake(_ json: String) -> String? {
        do { _ = try read(json) } catch { return (error as? DesignMistake)?.description ?? "\(error)" }
        return nil
    }

    @Test func readsWhatAnAgentWrites() throws {
        let design = try read("""
            {"layers":[
              {"source":"saw","players":8,"detune":14,"cutoff":[[0,300],[0.2,2400]],"shape":[[0,0],[0.08,1]],"vibrato":0.08,"peaks":[[420,4,1]]},
              {"source":"trumpet","level":-3,"players":4},
              {"source":"noise","color":1,"filter":"band","cutoff":{"from":200,"to":3200,"rate":2}},
              {"source":"sine","octave":-1,"pitch":{"value":[[0,12],[0.1,0]],"depth":0.5,"rate":5,"shape":"triangle","delay":0.3}}
            ],"finish":{"space":0.4,"space_time":3,"lowpass":[[0,400],[1,9000]]},"release":0.4}
            """)
        #expect(design.layers.map(\.source) == [.wave(.saw), .recorded(.trumpet), .wave(.noise), .wave(.sine)])
        #expect(design.layers[0].filter == .low && design.layers[0].value(.players) == 8 && design.layers[0].values[.cutoff]?.end == 2400)
        // It goes round the middle of 200 and 3200 Hz, two octaves to each side.
        let sweep = try #require(design.layers[2].values[.cutoff])
        #expect(abs(sweep.start - 800) < 0.01 && abs(sweep.wobble!.depth - 2) < 0.001 && sweep.wobble!.rate == 2)
        #expect(design.layers[3].values[.pitch]?.wobble == .init(depth: 0.5, rate: 5, shape: .triangle, delay: 0.3))
        #expect(design.value(.space) == 0.4 && design.finish[.lowpass]?.end == 9000 && design.release == 0.4)
        #expect(design.value(.spaceTone) == 0.5 && design.layers[1].value(.width) == 0.6)

        let again = try JSONDecoder().decode(Design.self, from: JSONEncoder().encode(design))
        #expect(again == design)
    }

    @Test func movesNumbersIntoTheirRange() throws {
        let design = try read(#"{"layers":[{"source":"saw","players":40,"level":99,"cutoff":999999,"shape":[[0,-3],[1,7]]}],"finish":{"space":3}}"#)
        #expect(design.layers[0].value(.players) == 16 && design.layers[0].value(.level) == 12 && design.layers[0].value(.cutoff) == 20_000)
        #expect(design.layers[0].values[.shape]?.points.map(\.value) == [0, 1] && design.value(.space) == 1)
    }

    @Test func saysWhatIsWrong() {
        #expect(mistake(#"{"layers":[]}"#)?.contains("at least one layer") == true)
        #expect(mistake(#"{"layers":[{"source":"tuba"}]}"#)?.contains("no source called tuba. Choose from: sine") == true)
        #expect(mistake(#"{"layers":[{"cutoff":3}]}"#)?.contains("needs a source") == true)
        #expect(mistake(#"{"layers":[{"source":"saw","cut_off":300}]}"#)?.contains("nothing called cut_off") == true)
        #expect(mistake(#"{"layers":[{"source":"saw"}],"finish":{"reverb":1}}"#)?.contains("finish has nothing called reverb") == true)
        #expect(mistake(#"{"layers":[{"source":"saw","detune":[[0,1],[1,2]]}]}"#)?.contains("detune should be a number from 0 to 100") == true)
        #expect(mistake(#"{"layers":[{"source":"saw","cutoff":[[1,200],[0,300]]}]}"#)?.contains("in the order of time") == true)
        #expect(mistake(#"{"layers":[{"source":"saw","cutoff":{"from":200,"to":300}}]}"#)?.contains("goes back and forth") == true)
        #expect(mistake(#"{"layers":[{"source":"saw","cutoff":{"depth":2,"rate":3}}]}"#)?.contains("from and to, or value and depth") == true)
        #expect(mistake(#"{"layers":[{"source":"body"}]}"#)?.contains("needs partials") == true)
        #expect(mistake(#"{"layers":[{"source":"saw","filter":"wide"}]}"#)?.contains("low, steep, high, band, notch") == true)
        #expect(mistake(#"{"layers":[{"source":"saw"}],"reverb":1}"#)?.contains("layers, finish, release") == true)
    }

    @Test func goesFromPointToPoint() {
        let motion = Motion([(0, 100), (1, 400), (2, 400)]), values = motion.values(every: 0.5, count: 7, isFrequency: true, in: 20...20_000)
        #expect(zip(values, [100, 200, 400, 400, 400, 400, 400]).allSatisfy { abs($0 - $1) < 0.01 })
        #expect(Motion([(0, 0), (1, 1)]).values(every: 0.25, count: 5, isFrequency: false, in: 0...1) == [0, 0.25, 0.5, 0.75, 1])
        #expect(Motion(0.3).values(every: 0.1, count: 50, isFrequency: false, in: 0...1) == [0.3])
        let wobble = Motion([(0, 0.5)], wobble: .init(depth: 0.5, rate: 1, shape: .square)).values(every: 0.25, count: 4, isFrequency: false, in: 0...1)
        #expect(wobble == [1, 1, 0, 0])
        for shape in Motion.Shape.allCases {
            let round = (0..<400).map { shape.value(at: Double($0) / 100) }
            #expect(round.max()! > 0.97 && round.min()! < -0.97 && round.allSatisfy { abs($0) <= 1 } && abs(round.reduce(0, +)) < 5, "\(shape)")
        }
    }

    private let horn = Design([.init(.wave(.saw), [.players: 6, .shape: [(0, 0), (0.1, 1)], .cutoff: [(0, 300), (0.3, 1800)]], filter: .low)], finish: [.space: 0.4, .drive: 0.2])
    private let hit = Design([.init(.wave(.sine), [.hertz: 50, .shape: [(0, 0), (0.002, 1), (0.8, 0)]]), .init(.wave(.body), partials: [[1, 1, 1.4], [1.6, 0.5, 0.7]])])

    @Test func knowsHowLongItLasts() {
        #expect(horn.lasts == nil && horn.fade > 0.2)
        #expect(abs(hit.lasts! - 1.42) < 0.001)
        #expect(Design([.init(.wave(.string), [.ring: 3])]).lasts! > 3)
        #expect(Design([.init(.wave(.sine), [.shape: Motion([(0, 1), (1, 0)], wobble: .init(depth: 0.5, rate: 3))])]).lasts == nil)
    }

    @Test func dialsTurnBothWays() {
        for dial in Dial.allCases {
            #expect(horn.turned([dial: 0]) == horn)
            #expect(horn.turned([dial: 0.5]) != horn && horn.turned([dial: -0.5]) != horn, "\(dial)")
            #expect(horn.turned([dial: 9]) == horn.turned([dial: 1]))
        }
        #expect(horn.turned([.brightness: 0.5]).layers[0].values[.cutoff]!.end > 1800 && horn.turned([.brightness: -0.5]).layers[0].values[.cutoff]!.end < 1800)
        #expect(horn.turned([.size: 1]).layers[0].value(.players) == 12 && horn.turned([.size: -1]).layers[0].value(.players) == 2)
        #expect(horn.turned([.start: 1]).layers[0].values[.shape]!.points[1].time < 0.02 && horn.turned([.start: -1]).layers[0].values[.shape]!.points[1].time > 0.3)
        #expect(hit.turned([.length: 1]).lasts! > 2.4 && hit.turned([.length: -1]).lasts! < 0.7)
        #expect(horn.turned([.distance: -1]).value(.space) == 0 && horn.turned([.distance: 1]).value(.space) > 0.8)
        // Whatever somebody does with them, it is still something that can be written down.
        for first in Dial.allCases { for second in Dial.allCases where first != second { for way in [-1.0, 1.0] {
            let turned = hit.turned([first: way, second: -way])
            #expect((try? JSONDecoder().decode(Design.self, from: JSONEncoder().encode(turned))) != nil)
        } } }
    }

    @Test func knowsHowFarADialGoes() {
        let sound = OwnSound(name: "Horn", horn)
        #expect(sound.reach(of: .brightness) == -1...1 && sound.reach(of: .distance) == -1...1)
        // A sound without any roughness can't get cleaner, and one that is close can't get closer.
        let sine = OwnSound(name: "Sine", Design([.init(.wave(.sine))]))
        #expect(sine.reach(of: .roughness).lowerBound == 0 && sine.reach(of: .roughness).upperBound == 1)
    }
}

struct SoundsTests {
    private func sound(_ name: String) -> OwnSound { OwnSound(name: name, Design([.init(.wave(.saw))])) }

    @Test func offersKeepsAndReplaces() {
        var sounds = Sounds()
        let ideas = sounds.offer([sound("Horns"), sound("horns"), sound("trumpet"), sound("Too many")])
        #expect(ideas.map(\.name) == ["Horns", "horns 2", "trumpet 2"])
        sounds.keep(ideas[1].id)
        #expect(sounds.packs.map(\.name) == ["My sounds"] && sounds.kept.map(\.name) == ["horns 2"] && sounds.ideas.count == 2)

        let darker = ideas[1].next { $0.dials[.brightness] = -0.5 }
        sounds.replace(ideas[1].id, with: darker)
        #expect(sounds.kept == [darker] && sounds.parent(of: darker) == ideas[1] && sounds.find("Horns-2") == darker)

        sounds.offer([sound("Horns")])
        #expect(sounds.ideas.map(\.name) == ["Horns"] && sounds[ideas[0].id] != nil)
        let film = sounds.addPack("Film")
        sounds.keep(darker.id, in: film)
        #expect(sounds.packs.map(\.sounds.count) == [0, 1] && sounds.pack(of: darker.id)?.name == "Film")
        sounds.remove(darker.id)
        #expect(sounds.kept.isEmpty && sounds[darker.id] == darker)
    }

    @Test func remembersThemOnTheMac() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)", directoryHint: .isDirectory), book = Soundbook(folder: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(book.open() == Sounds())
        var sounds = Sounds()
        let ideas = sounds.offer([sound("One"), sound("Two")]), second = sounds.addPack("Second"), first = sounds.addPack("First")
        sounds.keep(ideas[0].id, in: first)
        try book.save(sounds, since: Sounds())
        #expect(book.open() == sounds)

        let old = sounds
        sounds.removePack(second)
        sounds.renamePack(first, "Mine")
        try book.save(sounds, since: old)
        #expect(book.open() == sounds && sounds.packs.map(\.name) == ["Mine"])
    }

    @Test func songsCarryThem() throws {
        var session = Session(title: "Own"), kit = OwnSound(name: "Kit", kind: .kit, [.init(name: "Boom", drum: .kick, Design([.init(.wave(.sine))]))])
        kit.dials[.roughness] = 0.4
        session.add(did: "Kit", [.add(.drums, Track(name: "Drums", kit, notes: [Note(.kick, beat: 0, length: 0.3)]))])
        session.add(did: "Piano", [.add(.piano, Track(name: "Piano", instrument: .piano, notes: [Note(beat: 0, length: 1, pitch: 60)]))])
        session.add(did: "Horn", [.sound(.piano, sound("Horn"))])
        #expect(session.song.tracks[.drums]?.instrument == .ownKit && session.song.tracks[.piano]?.instrument == .own && session.song.tracks[.piano]?.instrumentName == "Horn")

        let folder = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)", directoryHint: .isDirectory), book = Songbook(folder: folder), file = book.file(for: "Own")
        defer { try? FileManager.default.removeItem(at: folder) }
        try book.save(session, to: file)
        #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains(#""format":5"#))
        #expect(try book.open(file).song == session.song)

        // Another instrument takes its place, and the sound is gone with it.
        session.add(did: "Flute", [.instrument(.piano, .flute)])
        #expect(session.song.tracks[.piano]?.sound == nil)
    }
}
