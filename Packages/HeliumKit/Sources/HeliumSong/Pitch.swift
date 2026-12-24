/// Names for MIDI note numbers. C4 is middle C, which is 60.
public enum Pitch {
    static let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    private static let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    public static func name(_ pitch: Int) -> String {
        "\(names[((pitch % 12) + 12) % 12])\(Int((Double(pitch) / 12).rounded(.down)) - 1)"
    }

    /// Reads `D4`, `Bb3`, `F♯2` or a number.
    public static func parse(_ text: String) -> Int? {
        if let number = Int(text) { return (0...127).contains(number) ? number : nil }
        guard let (tone, rest) = parseTone(text[...]), let octave = Int(rest) else { return nil }
        let pitch = tone + (octave + 1) * 12
        return (0...127).contains(pitch) ? pitch : nil
    }

    /// Reads the letter and its sharps or flats, as semitones above C. That is -1 for Cb and 12 for B#.
    static func parseTone(_ text: Substring) -> (tone: Int, rest: Substring)? {
        guard let first = text.first, var tone = letters[Character(first.uppercased())] else { return nil }
        var rest = text.dropFirst()
        while let sign = rest.first {
            if sign == "#" || sign == "♯" { tone += 1 } else if sign == "b" || sign == "♭" { tone -= 1 } else { break }
            rest = rest.dropFirst()
        }
        return (tone, rest)
    }
}
