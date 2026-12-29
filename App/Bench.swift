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

    @ObservationIgnored private let book = Soundbook()
    @ObservationIgnored private let engine: SoundEngine
    @ObservationIgnored private var turn: Task<Void, Never>?

    init(_ engine: SoundEngine) {
        self.engine = engine
        sounds = book.open()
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
                heard = sounds[index]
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
