import Foundation
@testable import HeliumSong
import Testing

struct VersionTests {
    private let line = [Note(beat: 0, length: 1, pitch: 40), Note(beat: 8, length: 1, pitch: 43)]

    private var session: Session {
        var session = Session(title: "Two ways", tempo: 120)
        session.add(said: "a bass", did: "Added a bass", [.add(.bass, Track(name: "Bass", instrument: .subBass, notes: line))])
        session.add(did: "Added a chorus", [.renameSection(1, "Verse"), .addSection(2, name: "Chorus", like: 1)])
        session.add(did: "Faster", [.tempo(140)])
        return session
    }

    @Test func aSongHasOneVersionAtFirst() throws {
        #expect(session.versions.map(\.name) == ["First version"] && session.version == 1 && session.steps(of: 1).count == 3)
        // A file from before there were versions looks the same as ever.
        let text = String(decoding: try JSONEncoder().encode(session), as: UTF8.self)
        let copy = try JSONDecoder().decode(Session.self, from: Data(text.utf8))
        #expect(!text.contains("version") && copy == session)
    }

    @Test func goingBackAndOnFromThereLeavesTheOldWay() throws {
        var session = session
        let old = session.form, new = session.branch(after: 2)
        #expect(new.name == "Version 2" && new.origin == .init(version: 1, step: 2) && session.version == 2)
        #expect(session.steps.map(\.did) == ["Added a bass", "Added a chorus"] && session.form.tempo == 120)
        session.add(did: "Slower", [.tempo(90)])
        // Nobody else had that number.
        #expect(session.steps.last?.id == 4 && session.form.tempo == 90)
        #expect(session.form(of: 1) == old && session.steps(of: 1).map(\.id) == [1, 2, 3] && session.shared(with: 1) == 2)
        #expect(session.nextSection == 3)

        let copy = try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(session))
        #expect(copy == session)
        session.open(1)
        #expect(session.form == old && session.form(of: 2).tempo == 90 && session.steps(of: 2).count == 3)
        session.removeVersion(1)
        #expect(session.versions.count == 2, "The one that is open stays")
        session.removeVersion(2)
        #expect(session.versions.map(\.id) == [1] && session.form == old)
        #expect(copy.versions.count == 2)
    }

    @Test func aStepIsLeftOutOfOneVersionOnly() {
        var session = session
        session.branch(named: "Without a chorus", after: 3)
        session.setStep(2, isOn: false)
        session.correct(said: "a bass", to: "a bass line", after: 0)
        #expect(session.form.sections.count == 1 && session.form(of: 1).sections.count == 2)
        #expect(session.steps(of: 1)[0].said == "a bass line" && session.steps[0].said == "a bass line")
    }

    @Test func recordingsOfAnotherVersionStay() {
        var session = session
        session.keep(Take(id: "one", tempo: 120, lead: 0, line: Hum(start: 0, []), sound: Data()))
        session.keep(Take(id: "two", tempo: 120, lead: 0, line: Hum(start: 0, []), sound: Data()))
        session.add(did: "Recorded a voice", [.add(.vocals, Track(name: "Vocals", Vocal(take: "one")))])
        session.branch(after: 1)
        #expect(session.tidy.takes.map(\.id) == ["one"])
    }

    @Test func aPartComesFromAnotherVersion() throws {
        var session = session
        session.branch(after: 3)
        session.add(did: "Another chorus", [Change.length(32).within(2), Change.write(.bass, [Note(beat: 20, length: 2, pitch: 50)], from: 0, to: 32).within(2), .add(.lead, Track(name: "Lead", instrument: .bell, notes: line)), Change.lay(.lead, [Block(start: 4, length: 8, notes: line)]).within(2)])
        let other = session.form
        session.open(1)
        #expect(session.form.taking(1, from: other)?.isEmpty == false, "The verse has a lead there")
        let changes = try #require(session.form.taking(2, from: other))
        session.add(did: "The other chorus", changes)
        #expect(session.form[2]?.loop.length == 32 && session.form[2]?.loop.tracks[.bass]?.notes.map(\.pitch) == [50])
        #expect(session.form[2]?.loop.tracks[.lead]?.notes == other[2]?.loop.tracks[.lead]?.notes && session.form[1]?.loop.tracks[.bass]?.notes == line)
        #expect(session.form.taking(2, from: other) == nil)
    }

    @Test func olderHeliumsAreTold() throws {
        let book = Songbook(folder: FileManager.default.temporaryDirectory.appending(path: "Versions \(UUID())")), file = book.file(for: "Two ways")
        defer { try? FileManager.default.removeItem(at: book.folder) }
        var session = session
        try book.save(session, to: file)
        #expect(try text(of: file).contains("\"format\":3"))
        session.branch(after: 1)
        try book.save(session, to: file)
        #expect(try text(of: file).contains("\"format\":6"))
        #expect(try book.open(file) == session)
    }

    private func text(of file: URL) throws -> String { String(decoding: try Data(contentsOf: file), as: UTF8.self) }
}
