import Foundation
@testable import HeliumSong
import Testing

struct PackPlanTests {
    @Test(arguments: [
        ("Drums/Kicks/Hard 01.wav", Drum.kick), ("KSHMR_Kick_03.wav", .kick), ("BD 12.wav", .kick), ("Bass Drum.wav", .kick), ("Hats/OpenHat_1.wav", .openHat), ("Hats/HH_Closed.wav", .hat),
        ("Snares/Clap layer.wav", .clap), ("SnareTight2.wav", .snare), ("Cymbals/Ride.wav", .crash), ("RimShot.wav", .rim), ("Toms/Low.wav", .tom),
        ("Bass/Bass One Shot C.wav", nil), ("Synths/Hatsune.wav", nil), ("FX/Riser.wav", nil), ("Kick Pack/Synths/Pluck.wav", .kick),
    ])
    func namesSayWhichDrumItIs(path: String, drum: Drum?) { #expect(PackPlan.drum(in: path) == drum) }

    @Test func namesSayTheNote() {
        func said(_ name: String) -> [Int?]? { PackPlan.said(in: name).map { [$0.tone, $0.octave] } }
        #expect(said("Pluck C#3") == [1, 3] && said("Bass_F") == [5, nil] && said("Lead [Bb]") == [10, nil] && said("Stab Gm") == [7, nil] && said("Oud D3 soft") == [2, 3])
        #expect(said("A Riser") == nil && said("Kick 01") == nil && said("Take B") == nil && said("Big Drop") == nil)
    }

    private func item(_ path: String, _ seconds: Double = 0.5, note: Double? = nil) -> PackPlan.Item {
        let name = String(path.split(separator: "/").last!.split(separator: ".")[0]), id = String((path.utf8.reduce(7) { $0 &* 31 &+ UInt64($1) }), radix: 16)
        let file = Audio(id: String(repeating: "0", count: 64 - id.count) + id, name: name, kind: "wav", seconds: seconds)
        return PackPlan.Item(path: path, file: file, part: Snippet(file: file.fileName, from: 0, to: seconds, note: note))
    }

    @Test func aFolderOfSamplesBecomesAPack() throws {
        let pack = PackPlan.pack(named: "Night", [
            item("Night/Drums/Kick 2.wav", note: 33), item("Night/Drums/Kick 10.wav"), item("Night/Drums/Snare.wav"), item("Night/Drums/Hat closed.wav"),
            item("Night/Synth/Pluck_F.wav", note: 65.1), item("Night/Synth/Pluck_G.wav", note: 65.1), item("Night/Synth/Stab.wav", note: 52.2), item("Night/Loops/Top_loop_124bpm.wav", 7.74), item("Night/FX/Impact.wav"),
            item("Night/Long jam.wav", 90), item("Night/Vox/Impact.wav"),
        ])
        #expect(pack.name == "Night" && pack.sounds.map(\.name) == ["Night kit", "Hat closed", "Kick 2", "Kick 10", "Snare", "Impact", "Top loop 124bpm", "Pluck F", "Pluck G", "Stab", "Impact 2"])
        let sounds = Dictionary(uniqueKeysWithValues: pack.sounds.map { ($0.name, $0) }), kit = try #require(sounds["Night kit"])
        #expect(kit.kind == .kit && kit.hits.map(\.drum) == [.kick, .snare, .hat] && kit.hits.map(\.name) == ["Kick 2", "Snare", "Hat closed"] && kit.files.count == 3)
        #expect(kit.fileNames == Set(kit.files.map(\.fileName)))
        func note(_ name: String) -> Double? { sounds[name]?.hits[0].design.snippets[0].note }
        #expect(sounds["Kick 2"]?.kind == .hit && note("Kick 2") == nil && sounds["Kick 2"]?.about == "Kick")
        #expect(sounds["Pluck F"]?.kind == .notes && note("Pluck F") == 65.1 && note("Pluck G") == 67 && note("Stab") == 52.2 && sounds["Stab"]?.home == 52)
        #expect(sounds["Top loop 124bpm"]?.kind == .hit && sounds["Top loop 124bpm"]?.about == "A loop at 124 beats per minute" && sounds["Impact"]?.kind == .hit)
    }
}
