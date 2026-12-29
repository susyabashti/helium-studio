import Foundation
import HeliumSong

/// Has the sounds ready that somebody made, away from the main thread, and keeps what the song needs of them.
@MainActor
final class Pantry {
    /// More of a sound is ready to be heard.
    var onReady: () -> Void = {}

    private let bakery = Bakery(), shelf = Shelf()
    /// The notes of each sound, and what the engine plays them from. The one that was used last is at the end.
    private var baked: [(key: Batch.Key, tones: [Int: Tone], bank: Tones)] = []
    private var baking: [Batch: Task<Void, Never>] = [:]
    /// How each of these sounds was the last time that it was ready. That is still heard while another version is on its way.
    private var latest: [OwnSound.ID: Batch.Key] = [:]
    /// What was asked for since the pantry was tidied up.
    private var needed: Set<Batch.Key> = []

    /// What a track plays its notes from. Nil as long as there is nothing, and then it is on its way.
    func tones(for sound: OwnSound, notes: [Note]) -> Tones? {
        let batch = Batch(sound, notes: notes)
        guard !batch.places.isEmpty else { return nil }
        needed.insert(batch.key)
        if let bank = finished(batch) {
            latest[sound.id] = batch.key
            return bank
        }
        // Without its files a sound can't be made. It is asked for again once they are back.
        guard hasFiles(batch) else { return nil }
        bake(batch)
        if let part = baked.last(where: { $0.key == batch.key }) { return part.bank }          // only a few of its notes are missing
        guard let before = latest[sound.id] ?? sound.parent.flatMap({ latest[$0] }), before.kind == batch.key.kind else { return nil }
        needed.insert(before)
        return baked.last { $0.key == before }?.bank
    }

    private func hasFiles(_ batch: Batch) -> Bool {
        batch.key.hits.flatMap(\.design.snippets).allSatisfy { snippet in shelf.place(named: snippet.file).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    }

    /// Only what is there already.
    func finished(_ batch: Batch) -> Tones? {
        guard let index = baked.firstIndex(where: { $0.key == batch.key }), batch.places.isSubset(of: baked[index].tones.keys) else { return nil }
        baked.append(baked.remove(at: index))
        return baked.last?.bank
    }

    private func bake(_ batch: Batch) {
        guard baking[batch] == nil else { return }
        baking[batch] = Task {
            let done = baked.first { $0.key == batch.key }?.tones ?? [:], more = await bakery.bake(batch, without: Set(done.keys))
            baking[batch] = nil
            let index = baked.firstIndex { $0.key == batch.key }, tones = (index.map { baked.remove(at: $0).tones } ?? [:]).merging(more) { old, _ in old }
            baked.append((batch.key, tones, batch.key.bank(of: tones)))
            onReady()
        }
    }

    /// Returns once every sound in an arrangement can be heard.
    func prepare(_ arrangement: Arrangement) async {
        let batches = Set(arrangement.parts.compactMap { part in part.track.sound.map { Batch($0, notes: part.track.notes) } }).filter { !$0.places.isEmpty && finished($0) == nil && hasFiles($0) }
        for batch in batches { bake(batch) }
        for batch in batches { await baking[batch]?.value }
    }

    /// The song has asked for all it needs. Of the rest only the last few are kept, for somebody who changes their mind.
    func tidy() {
        let spare = Set(baked.map(\.key).filter { !needed.contains($0) }.suffix(4)), stay = needed.union(spare).union(baking.keys.map(\.key))
        baked.removeAll { !stay.contains($0.key) }
        latest = latest.filter { stay.contains($0.value) }
        needed = []
        Task { await bakery.keep(stay) }
    }
}
