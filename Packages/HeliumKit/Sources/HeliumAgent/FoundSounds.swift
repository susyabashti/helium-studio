import Foundation
import HeliumSong

/// Sounds that are made of recordings: a free one from the web, a file on this Mac, or a piece of what the person dropped.
extension Tools {
    /// What came of the files that a recipe names.
    struct Found {
        /// The recipe with what each file is called on the shelf.
        var recipe: JSON
        var files: [Audio] = []
        /// What there is to say about each.
        var lines: [String] = []
    }

    /// Gets every file that a sound names, and cuts out the part that is meant.
    @MainActor
    static func gather(_ sound: JSON, _ desk: any Desk) async throws -> Found {
        guard case .object(var values) = sound else { return Found(recipe: sound) }
        var found = Found(recipe: sound)
        // A hit is heard the way it is, whatever note there is in it.
        if let recipe = values["recipe"] { values["recipe"] = try await gather(inRecipe: recipe, &found, isHit: values["kind"]?.text?.lowercased() == "hit", desk) }
        if let hits = values["hits"]?.list {
            var list: [JSON] = []
            for hit in hits {
                guard case .object(var parts) = hit, let recipe = parts["recipe"] else { list.append(hit); continue }
                parts["recipe"] = try await gather(inRecipe: recipe, &found, isHit: true, desk)
                list.append(.object(parts))
            }
            values["hits"] = .list(list)
        }
        found.recipe = .object(values)
        return found
    }

    @MainActor
    private static func gather(inRecipe recipe: JSON, _ found: inout Found, isHit: Bool, _ desk: any Desk) async throws -> JSON {
        var recipe = recipe
        // Some put quotes around a whole object.
        if case .text(let text) = recipe, let inside = try? JSONDecoder().decode(JSON.self, from: Data(text.utf8)) { recipe = inside }
        guard case .object(var values) = recipe, let layers = values["layers"]?.list else { return recipe }
        var done: [JSON] = []
        for layer in layers {
            guard case .object(var parts) = layer else { done.append(layer); continue }
            switch parts["source"] {
            case .object(let part): parts["source"] = try await get(part, &found, isHit: isHit, desk)
            case .list(let list):
                var all: [JSON] = []
                for part in list { if case .object(let part) = part { all.append(try await get(part, &found, isHit: isHit, desk)) } else { all.append(part) } }
                parts["source"] = .list(all)
            default: break
            }
            done.append(.object(parts))
        }
        values["layers"] = .list(done)
        return .object(values)
    }

    /// An instrument by somebody else, as the recordings of its notes that Helium makes.
    @MainActor
    private static func play(_ name: String, _ wanted: [String: JSON], _ found: inout Found, isHit: Bool, _ desk: any Desk) async throws -> JSON {
        let models = desk.instruments
        guard let model = match(name, models.map(\.name)) ?? match(name, models.map { $0.maker + $0.name }) else { throw Refusal("There is no instrument called \(name) on this Mac, or more than one. Look for its exact name with plugins_find.") }
        var parameters: [String: Double] = [:]
        if case .object(let values) = wanted["parameters"] { for (name, value) in values { parameters[name] = value.number } }
        let key = isHit ? wanted["note"].flatMap { $0.number.map { Int($0) } ?? $0.text.flatMap(Pitch.parse) } ?? 60 : nil
        let (file, parts) = try await desk.record(models[model], preset: wanted["preset"]?.text, program: wanted["program"]?.number.map { Int($0) }, parameters: parameters, key: key)
        if !found.files.contains(where: { $0.id == file.id }) { found.files.append(file) }
        found.lines.append("Helium has played \(file.name) and kept \(parts.count == 1 ? "a recording of it" : "recordings of \(parts.count) of its notes"). The plug-in isn't needed any more.")
        return try JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(parts))
    }

    /// One part of one file.
    @MainActor
    private static func get(_ wanted: [String: JSON], _ found: inout Found, isHit: Bool, _ desk: any Desk) async throws -> JSON {
        if let name = wanted["plugin"]?.text { return try await play(name, wanted, &found, isHit: isHit, desk) }
        guard let text = wanted["file"]?.text else { throw Refusal("A source that is a sound file needs file: a link, a path on this Mac, or recording for the one that they dropped.") }
        var wanted = wanted
        let sounds = desk.sounds, known = ((sounds.all + sounds.earlier).flatMap(\.files) + desk.session.audio).first { $0.fileName == text }                                 // in a recipe from sounds_get
        if let known {
            if !found.files.contains(known) { found.files.append(known) }
            if wanted["to"] != nil { return .object(wanted) }
        }
        let from = wanted["from"]?.number, to = wanted["to"]?.number
        if let from, let to, to <= from { throw Refusal("to should be later than from.") }
        let given = text == "recording" ? desk.reference : nil
        if text == "recording", given == nil { throw Refusal("They haven't dropped a recording.") }
        let place = try given?.place ?? place(of: text)
        var (file, part) = try await desk.snip(place, from: from, to: to)
        if let given { (file.name, file.source) = (given.file.name, given.file.source) }
        if let name = wanted["name"]?.text { file.name = name }
        if let credit = wanted["credit"]?.text { file.credit = credit }
        guard part.from < file.seconds else { throw Refusal("“\(file.name)” is only \(file.seconds.short) seconds long.") }
        if !found.files.contains(where: { $0.id == file.id }) { found.files.append(file) }

        let heard = isHit ? "It sounds as it is" : part.note.map { note -> String in
            let key = Int(note.rounded()), off = Int(((note - Double(key)) * 100).rounded())
            return "Helium hears the note \(Pitch.name(key)) in it" + (abs(off) < 8 ? "" : ", \(abs(off)) cents \(off > 0 ? "high" : "low"), which it puts right")
        } ?? "Helium hears no single note in it" + (wanted["note"] == nil ? ", so it sounds as it is at the note that the sound is made for" : "")
        found.lines.append("“\(file.name)”, \(file.seconds.short) seconds long: seconds \(part.from.short) to \(part.to.short) are used. \(heard).")
        wanted["file"] = .text(file.fileName)
        (wanted["from"], wanted["to"]) = (.number(part.from), .number(part.to))
        (wanted["name"], wanted["credit"]) = (nil, nil)
        if wanted["note"] == nil, !isHit, let note = part.note { wanted["note"] = .number((note * 100).rounded() / 100) }
        return .object(wanted)
    }
}
