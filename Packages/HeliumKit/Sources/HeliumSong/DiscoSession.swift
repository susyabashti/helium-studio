/// The session from the reference video: a disco track in D minor, built one request at a time.
public enum DiscoSession {
    public static let session: Session = {
        var session = Session(title: "Disco in D minor")
        session.add(said: "We want some chords, kind of disco-y. D minor seven, two bars, into F major seven, into G.", did: "Added chords and a disco beat", [
            .chords(progression),
            .add(.chords, Track(name: "Chords", instrument: .polySynth, notes: Chord.notes(progression))),
            .add(.drums, Track(name: "Drums", instrument: .discoKit, notes: drums)),
        ])
        session.add(said: "Can you change it to more like an organ, but with a Leslie and a kind of phaser on it?", did: "Chords are now an organ", [
            .instrument(.chords, .organ), .effect(.chords, .rotary, 1), .effect(.chords, .phaser, 1),
        ])
        session.add(said: "Let’s bring in a bass line.", did: "Added a bass line", [
            .add(.bass, Track(name: "Bass", instrument: .analogBass, notes: plainBass)),
        ])
        session.add(said: "Make the bass line more alive.", did: "Bass walks between the chords", [
            .write(.bass, livelyBass, from: 0, to: Song.beats),
        ])
        session.add(said: "How about a housey piano? The classic house piano sound.", did: "Added a house piano", [
            .add(.piano, Track(name: "Piano", instrument: .housePiano, notes: piano)),
        ])
        session.add(said: "An arpeggiator type thing, sparkling on top of everything.", did: "Added an arpeggiator", [
            .add(.arpeggiator, Track(name: "Arpeggiator", instrument: .glassPluck, notes: arpeggio)),
        ])
        session.add(said: "Bring in a tambourine.", did: "Added a tambourine", [
            .add(.tambourine, Track(name: "Tambourine", instrument: .tambourine, notes: tambourine)),
        ])
        session.add(said: "I want to put in a lead line. I’ll sing it to you.", did: "Added the lead line", [
            .add(.lead, Track(name: "Lead", instrument: .softLead, notes: melody)),
        ])
        return session
    }()

    // MARK: - Notes

    static let drums: [Note] = (0..<16).flatMap { beat -> [Note] in
        let b = Double(beat)
        var notes = [Note(.kick, beat: b, length: 0.34)]
        if beat % 2 == 1 { notes.append(Note(.clap, beat: b, length: 0.16, velocity: 0.8)) }
        notes.append(Note(.openHat, beat: b + 0.5, length: 0.12, velocity: 0.5))
        return notes
    }

    static let progression = [Chord(name: "Dm7", beats: 8), Chord(name: "Fmaj7", beats: 4), Chord(name: "G", beats: 4)]

    static let plainBass: [Note] = {
        let roots = [[38, 38, 38, 38], [38, 38, 38, 36], [41, 41, 41, 41], [43, 43, 43, 45]]
        let offsets = [0, 1.5, 2, 3.5]
        return roots.enumerated().flatMap { bar, pitches in
            zip(offsets, pitches).enumerated().map { index, hit in
                Note(beat: Double(bar) * 4 + hit.0, length: index % 2 == 0 ? 1 : 0.4, pitch: hit.1, velocity: 0.9)
            }
        }
    }()

    static let livelyBass: [Note] = {
        let offsets = [0, 0.5, 0.75, 1, 1.5, 1.75, 2, 2.5, 2.75, 3, 3.5, 3.75]
        let bars = [
            [38, 50, 38, 38, 50, 48, 38, 50, 45, 48, 50, 45],
            [38, 50, 38, 38, 50, 48, 38, 50, 45, 41, 43, 40],
            [41, 53, 41, 41, 53, 48, 41, 45, 48, 50, 48, 45],
            [43, 55, 43, 43, 55, 53, 43, 47, 50, 43, 47, 48],
        ]
        return bars.enumerated().flatMap { bar, pitches in
            zip(offsets, pitches).enumerated().map { index, hit in
                Note(beat: Double(bar) * 4 + hit.0, length: index % 3 == 2 ? 0.2 : 0.36, pitch: hit.1, velocity: hit.1 > 46 ? 0.8 : 1)
            }
        }
    }()

    static let piano: [Note] = {
        let shapes = [[69, 72, 74, 77], [69, 72, 74, 77], [69, 72, 76, 81], [67, 71, 74, 79]]
        let offsets = [0, 0.75, 1.5, 2.5, 3.25]
        return shapes.enumerated().flatMap { bar, pitches in
            offsets.flatMap { offset in
                pitches.enumerated().map { row, pitch in
                    Note(beat: Double(bar) * 4 + offset, length: 0.34, pitch: pitch, velocity: offset == 0 ? 1 : 0.82, row: Double(row) - 1.5)
                }
            }
        }
    }()

    static let arpeggio: [Note] = {
        let bars = [
            [74, 77, 81, 84, 86, 84, 81, 77], [74, 77, 81, 84, 86, 84, 81, 77],
            [72, 77, 81, 84, 88, 84, 81, 77], [74, 79, 83, 86, 91, 86, 83, 79],
        ]
        return (0..<64).map { index in
            Note(beat: Double(index) / 4, length: 0.1, pitch: bars[index / 16][index % 8], velocity: index % 4 == 0 ? 1 : 0.7)
        }
    }()

    static let tambourine: [Note] = {
        let eighths = (0..<32).map { index in Note(beat: Double(index) / 2, length: 0.07, pitch: 54, velocity: index % 2 == 1 ? 1 : 0.45, row: 0) }
        let extra = (0..<8).map { index in Note(beat: Double(index) * 2 + 1.75, length: 0.05, pitch: 54, velocity: 0.35, row: 0) }
        return eighths + extra
    }()

    static let melody: [Note] = {
        let line: [(Double, Double, Int)] = [
            (0.5, 1, 69), (1.5, 0.5, 72), (2, 1.5, 74), (3.5, 0.5, 72),
            (4, 1.5, 69), (5.5, 0.5, 67), (6, 1, 65), (7, 0.75, 67),
            (8, 1, 69), (9, 1, 72), (10, 1.5, 76), (11.5, 0.5, 74),
            (12, 1, 74), (13, 1, 71), (14, 1, 67), (15, 0.75, 69),
        ]
        return line.map { Note(beat: $0.0, length: $0.1, pitch: $0.2) }
    }()
}
