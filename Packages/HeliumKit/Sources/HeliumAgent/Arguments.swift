import Foundation
import HeliumSong

/// What agents send. They are read generously: a number may arrive as text, one thing where a list belongs, and a
/// list wrapped in quotes.
struct Arguments {
    private let values: [String: JSON]

    init(_ text: String) throws {
        guard let values = try? JSONDecoder().decode([String: JSON].self, from: Data((text.isEmpty ? "{}" : text).utf8)) else {
            throw Refusal("The arguments should be one JSON object.")
        }
        self.values = values.filter { $0.value != .null }
    }

    func has(_ name: String) -> Bool { values[name] != nil }

    func text(_ name: String) throws -> String? {
        guard let value = values[name] else { return nil }
        guard let text = value.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { throw Refusal("\(name) should be text.") }
        return text
    }

    func number(_ name: String, in range: ClosedRange<Double>) throws -> Double? {
        guard let value = values[name] else { return nil }
        guard let number = value.number, range.contains(number) else { throw Refusal("\(name) should be a number from \(range.lowerBound.plain) to \(range.upperBound.plain).") }
        return number
    }

    func flag(_ name: String) throws -> Bool? {
        guard let value = values[name] else { return nil }
        switch value {
        case .bool(let flag): return flag
        case .text("true"): return true
        case .text("false"): return false
        default: throw Refusal("\(name) should be true or false.")
        }
    }

    func list(_ name: String) throws -> [JSON]? {
        guard let value = values[name] else { return nil }
        return value.list ?? [value]
    }

    /// One of a fixed set of names.
    func choice<T: CaseIterable & RawRepresentable<String>>(_ name: String, _ kind: T.Type) throws -> T? {
        guard let text = try text(name) else { return nil }
        let wanted = Self.simple(text)
        guard let found = T.allCases.first(where: { Self.simple($0.rawValue) == wanted }) else {
            throw Refusal("There is no \(name) called \(text). Choose from: \(T.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return found
    }

    /// Numbers from 0 to 1 by name.
    func amounts<T: CaseIterable & RawRepresentable<String> & Hashable>(_ name: String, _ kind: T.Type) throws -> [T: Double] {
        guard let value = values[name] else { return [:] }
        guard case .object(let entries) = value else { throw Refusal("\(name) should be an object such as {\"echo\":0.4}.") }
        return try entries.reduce(into: [:]) { amounts, entry in
            guard let found = T.allCases.first(where: { Self.simple($0.rawValue) == Self.simple(entry.key) }) else {
                throw Refusal("\(name) has no \(entry.key). Choose from: \(T.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            guard let amount = entry.value.number, (0...1).contains(amount) else { throw Refusal("\(entry.key) should be a number from 0 to 1.") }
            amounts[found] = amount
        }
    }

    /// Anything by name.
    func settings(_ name: String) throws -> [String: JSON] {
        guard let value = values[name] else { return [:] }
        guard case .object(let entries) = value else { throw Refusal("\(name) should be an object such as {\"Mix\":30}.") }
        return entries
    }

    func require<T>(_ name: String, _ value: T?) throws -> T {
        guard let value else { throw Refusal("\(name) is missing.") }
        return value
    }

    /// Lower case without spaces or dashes, so `Poly-Synth` finds `poly synth`.
    static func simple(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
}

extension Double {
    /// Without a needless `.0`, and never more than three decimals.
    var plain: String {
        let rounded = (self * 1000).rounded() / 1000
        return rounded == rounded.rounded() && abs(rounded) < 1e15 ? String(Int(rounded)) : String(rounded)
    }
}
