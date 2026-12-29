import Foundation
import HeliumAgent
import HeliumSong
import HeliumSound
import Observation

/// The sounds that somebody has made, and a way to hear them without a song around them.
@Observable
final class Bench {
    /// Every change is on the disk right away.
    var sounds: Sounds {
        didSet {
            guard sounds != oldValue else { return }
            do {
                try book.save(sounds, since: oldValue)
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
        }
    }
    /// Why the last change could not be written to the disk.
    private(set) var failure: String?
    /// The one that is heard on its own right now.
    private(set) var heard: OwnSound?
    /// Since when, in seconds since the Mac was started.
    private(set) var began: TimeInterval = 0
    /// The one that was heard last.
    private(set) var last: OwnSound.ID?
    /// Ideas that nobody has to decide about any more.
    private(set) var settled: Set<OwnSound.ID> = []

    @ObservationIgnored private let book = Soundbook()
    @ObservationIgnored private let engine: SoundEngine
    @ObservationIgnored private var turn: Task<Void, Never>?

    init(_ engine: SoundEngine) {
        self.engine = engine
        sounds = book.open()
        settle()
    }

    func settle() { settled.formUnion(sounds.ideas.map(\.id)) }

    // MARK: - Packs

    /// Takes in a folder, a zip file or a pack from another Mac.
    func add(_ place: URL, named name: String? = nil, credit: String? = nil, source: String? = nil, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> (pack: Pack, left: Int) {
        let (opened, left) = try await PackFolder.open(place, named: name, progress: progress)
        var pack = opened
        // Somebody may drop the same one again.
        func names(_ pack: Pack) -> Set<String> { pack.sounds.reduce(into: []) { $0.formUnion($1.fileNames) } }
        if let known = sounds.packs.first(where: { $0.id == pack.id || $0.name == pack.name && !names(pack).isEmpty && names($0).isSuperset(of: names(pack)) }) { return (known, left) }
        for sound in pack.sounds.indices {
            for file in pack.sounds[sound].files.indices {
                if let credit { pack.sounds[sound].files[file].credit = credit }
                if let source { pack.sounds[sound].files[file].source = source }
            }
        }
        sounds.add(pack)
        return (sounds.packs.last { $0.id == pack.id } ?? pack, left)
    }

    /// Writes a pack to a file for another Mac, with all of its sound files.
    func export(_ pack: Pack, to file: URL) async throws {
        try await Task.detached { try Soundbook().write(Shelf().packed(pack), to: file) }.value
    }

    // MARK: - Trying

    /// Plays some sounds one after the other. With `key` it is that note alone.
    func audition(_ sounds: [OwnSound], key: Int? = nil) {
        turn?.cancel()
        let tastes = sounds.map { taste(of: $0, key: key) }                  // the later ones are made while the first one is heard
        turn = Task {
            for (index, taste) in tastes.enumerated() {
                let taste = await taste.value
                if index > 0 { try? await Task.sleep(for: .milliseconds(350)) }
                guard !Task.isCancelled else { return }
                (heard, last, began) = (sounds[index], sounds[index].id, ProcessInfo.processInfo.systemUptime)
                await engine.audition(taste)
                guard !Task.isCancelled else { return }
            }
            stop()
        }
    }

    func stop() {
        turn?.cancel()
        (turn, heard) = (nil, nil)
        engine.endAudition()
    }

    /// What makes a sound the way it is. Its name isn't part of that.
    private struct Key: Hashable {
        var kind: OwnSound.Kind, home: Int, designs: [Design], drums: [Drum?], note: Int?
    }

    /// The last ones, because an agent listens to the same sounds as the person.
    @ObservationIgnored private var tastes: [(key: Key, taste: Task<Tryout.Taste, Never>)] = []

    func taste(of sound: OwnSound, key: Int? = nil) -> Task<Tryout.Taste, Never> {
        let hits = sound.played, wanted = Key(kind: sound.kind, home: sound.home, designs: hits.map(\.design), drums: hits.map(\.drum), note: key)
        if let known = tastes.first(where: { $0.key == wanted }) { return known.taste }
        let taste = Task.detached(priority: .userInitiated) { await Tryout.taste(sound, key: key) }
        tastes = tastes.suffix(11) + [(wanted, taste)]
        return taste
    }
}
