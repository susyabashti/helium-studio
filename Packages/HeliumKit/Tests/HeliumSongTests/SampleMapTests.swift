import Foundation
@testable import HeliumSong
import Testing

struct SampleMapTests {
    @Test func aMapSaysWhichKeyPlaysWhat() {
        let map = SampleMap("""
        // A horn with two loudnesses, two takes and a key that switches to short notes
        <control> default_path=Samples\\Horn\\
        #define $END wav
        #include "more/Low.sfz"
        <global> loop_mode=loop_sustain sw_default=24
        <group> lovel=0 hivel=90 sw_last=24
        <region> sample=Soft C4.$END lokey=c4 hikey=e4 pitch_keycenter=60
        <group> lovel=91 hivel=127 sw_last=24
        <region> sample=Hard C4.$END lokey=c4 hikey=e4 pitch_keycenter=60 tune=-20 loop_start=1000 loop_end=9000 seq_position=1
        <region> sample=Hard C4 b.$END lokey=c4 hikey=e4 pitch_keycenter=60 seq_position=2
        <region> key=67 sample=Hard G4.$END /* the top */ offset=48
        <group> sw_last=25 <region> sample=Short.$END key=60
        <group> sw_last=24 trigger=release <region> sample=Noise.$END lokey=0 hikey=127
        """) { $0 == "more/Low.sfz" ? "<group> sw_last=24 <region> sample=Low C2.wav lokey=24 hikey=48 pitch_keycenter=36\n<region> sample=*sine key=100" : nil }
        // The text in between begins with what comes first.
        #expect(map.regions.map(\.path) == ["Samples/Horn/Low C2.wav", "Samples/Horn/Hard C4.wav", "Samples/Horn/Hard G4.wav"])
        #expect(map.regions.map(\.keys) == [24...48, 60...64, 67...67] && map.regions.map(\.note) == [36, 60.2, 67])
        #expect(map.regions[1].loop == 1000...9000 && map.regions[2].loop == nil && map.regions[2].offset == 48 && !map.isKit)
    }

    @Test func aPianoThatGoesRoundDiesAway() throws {
        #expect(SampleMap("<region>sample=a.wav").envelope.shape == nil)
        let harp = try #require(SampleMap("<region>sample=a.wav loop_mode=loop_continuous ampeg_decay=6 ampeg_sustain=0 ampeg_release=1").envelope.shape)
        #expect(harp.start == 1 && harp.end == 0 && abs(harp.length - 6) < 1e-9 && zip(harp.points, harp.points.dropFirst()).allSatisfy { $0.value > $1.value && $0.time < $1.time })
        let strings = try #require(SampleMap("<region>sample=a.wav ampeg_attack=0.4 ampeg_decay=1 ampeg_sustain=50").envelope.shape)
        #expect(strings.points.first == .init(0, 0) && strings.points[1] == .init(0.4, 1) && abs(strings.end - 0.5) < 1e-9 && abs(strings.length - 1.4) < 1e-9)
    }

    @Test func aMapOfDrumsIsAKit() throws {
        let map = SampleMap("<region>sample=a/Kick.wav key=36\n<region>sample=a/Snare 2.wav key=38\n<region>sample=a/x1.wav key=46\n<region>sample=a/Shaker.wav key=70")
        #expect(map.isKit && !SampleMap("<region>sample=a.wav key=60 <region>sample=b.wav key=62").isKit)
        func file(_ digit: String) -> Audio { Audio(id: String(repeating: digit, count: 64), name: digit, kind: "wav", seconds: 1) }
        let files = ["a/Kick.wav": file("1"), "a/Snare 2.wav": file("2"), "a/x1.wav": file("3"), "a/Shaker.wav": file("4")]
        let pack = PackPlan.pack(named: "Old", [.init(path: "Kits/Dusty_Kit.sfz", map: map), .init(path: "Gone.sfz", map: SampleMap("<region>sample=b.wav key=1"))], files) { _ in 44_100 }
        let kit = try #require(pack.sounds.first)
        #expect(pack.sounds.count == 1 && kit.name == "Dusty Kit" && kit.about == "Kits" && kit.kind == .kit && kit.hits.map(\.drum) == [.kick, .openHat, .snare] && kit.files.count == 3)
    }

    @Test func aSoundFontHasManyInstruments() throws {
        let font = try #require(SoundFont(Self.font))
        #expect(font.instruments.map(\.name) == ["Glass", "Drums"] && font.instruments.map(\.isKit) == [false, true])
        let glass = font.instruments[0].map.regions
        #expect(glass.map(\.keys) == [0...59, 60...127] && glass.map(\.note) == [48, 72.5] && glass[0].loop == 10...90 && glass[1].loop == nil)
        #expect(glass[0].envelope.fall == 6 && glass[0].envelope.decay == 2 && glass[0].envelope.release == nil)
        let two = try #require(font.file(at: glass[0].path)), one = try #require(font.file(at: glass[1].path))
        #expect(two.count == 44 + 400 && two[22] == 2 && one.count == 44 + 200 && one[22] == 1)
        #expect(two[44] == 1 && two[46] == 2 && one[44] == 3, "Both sides, one sample after the other")
        #expect(font.file(at: "99.wav") == nil && SoundFont(Data("RIFF".utf8)) == nil && SoundFont(Self.font.prefix(200)) == nil)
        for count in stride(from: 0, to: Self.font.count, by: 7) { _ = SoundFont(Self.font.prefix(count))?.instruments }

        let files = Dictionary(uniqueKeysWithValues: glass.enumerated().map { ($1.path, Audio(id: String(repeating: "\($0)", count: 64), name: "a", kind: "wav", seconds: 0.1)) })
        let pack = PackPlan.pack(named: "Font", font.instruments.map { .init(path: "Font.sf2/\($0.name)", map: $0.map, isKit: $0.isKit) }, files) { _ in 1000 }
        let parts = try #require(pack.sounds.first?.hits.first?.design.snippets)
        #expect(pack.sounds.count == 1 && parts.map(\.note) == [48, 72.5] && parts.map(\.top) == [59, 127] && parts[0].loop == .between(0.01, 0.09) && pack.sounds[0].home == 73)
    }

    /// Two instruments and four recordings of a hundred samples: the left and the right side of one, one by itself, and a drum.
    static let font: Data = {
        func number(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        func joined(_ parts: [Data]) -> Data { parts.reduce(Data(), +) }
        func chunk(_ name: String, _ data: Data) -> Data { Data(name.utf8) + number(data.count, 4) + data }
        func list(_ name: String, _ parts: [Data]) -> Data { chunk("LIST", Data(name.utf8) + parts.reduce(Data(), +)) }
        func name(_ text: String) -> Data { Data(text.utf8) + Data(count: 20 - text.utf8.count) }
        func words(_ list: [(Int, Int)]) -> Data { list.reduce(Data()) { $0 + number($1.0, 2) + number($1.1, 2) } }
        let samples = (1...4).reduce(Data()) { all, value in all + (0..<100).reduce(Data()) { data, _ in data + number(value, 2) } }
        func head(_ text: String, _ index: Int, note: Int, kind: Int, partner: Int) -> Data {
            let start = index * 100
            return joined([name(text), number(start, 4), number(start + 100, 4), number(start + 10, 4), number(start + 90, 4), number(1000, 4), number(note, 1), number(0, 1), number(partner, 2), number(kind, 2)])
        }
        func preset(_ text: String, _ place: Int, bank: Int, bag: Int) -> Data { joined([name(text), number(place, 2), number(bank, 2), number(bag, 2), Data(count: 12)]) }
        let heads = [
            head("Low L", 0, note: 48, kind: 4, partner: 1), head("Low R", 1, note: 48, kind: 2, partner: 0), head("High", 2, note: 72, kind: 1, partner: 0),
            head("Kick", 3, note: 60, kind: 1, partner: 0), head("EOS", 0, note: 0, kind: 0, partner: 0),
        ]
        let parts: [Data] = [
            chunk("phdr", joined([preset("Drums", 0, bank: 128, bag: 0), preset("Glass", 3, bank: 0, bag: 1), preset("EOP", 0, bank: 0, bag: 2)])),
            chunk("pbag", words([(0, 0), (1, 0), (2, 0)])),
            chunk("pgen", words([(41, 1), (41, 0), (0, 0)])),
            chunk("inst", joined([name("Glass"), number(0, 2), name("Drums"), number(4, 2), name("EOI"), number(5, 2)])),
            // The first zone of the glass is for all of it: it goes round.
            chunk("ibag", [0, 3, 6, 9, 13, 16].reduce(Data()) { $0 + number($1, 2) + number(0, 2) }),
            chunk("igen", words([(54, 1), (36, 1200), (37, 60), (43, 59 << 8), (58, 48), (53, 0), (43, 59 << 8), (58, 48), (53, 1), (43, 127 << 8 | 60), (54, 0), (52, -50), (53, 2), (43, 36 << 8 | 36), (56, 0), (53, 3), (0, 0)])),
            chunk("shdr", joined(heads)),
        ]
        let data = joined([Data("sfbk".utf8), list("sdta", [chunk("smpl", samples)]), list("pdta", parts)])
        return joined([Data("RIFF".utf8), number(data.count, 4), data])
    }()
}
