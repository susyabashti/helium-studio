import HeliumSong
import simd

/// How a lane looks. Each family takes one line of helium's emission spectrum, longest wavelength outermost. The voices in the
/// middle have the light of all of them together, which is white.
struct LaneLook {
    /// Linear light, in Display P3.
    var color: SIMD3<Float>
    /// The ring's radius, for as long as there is only one of each family. See `Nest` for more of them.
    var radius: Float
    /// Half the height of its glass, and the height of one row of notes.
    var halfHeight: Float
    var rowHeight: Float
    /// The height of one row in the timeline, as a part of its lane.
    var flatRow: Float
    /// How pitch becomes a row: the note in the middle, and how many semitones make one row.
    var middle: Double
    var span: Double

    /// How high above the middle of the ring to draw a note.
    func height(of note: Note) -> Float {
        note.row.map { Float($0) * rowHeight } ?? height(of: Double(note.pitch))
    }

    func height(of pitch: Double) -> Float {
        Float((pitch - middle) / span) * rowHeight
    }

    /// The same look, moved and squeezed only as far as it takes to keep every note inside the glass.
    func fitting(_ notes: [Note]) -> LaneLook {
        let pitches = notes.lazy.filter { $0.row == nil }.map(\.pitch)
        guard let low = pitches.min(), let high = pitches.max() else { return self }
        return fitting(low: Double(low), high: Double(high))
    }

    func fitting(low: Double, high: Double) -> LaneLook {
        let rows = Double(halfHeight / rowHeight)
        if low >= middle - rows * span, high <= middle + rows * span { return self }
        var look = self
        look.middle = (low + high) / 2
        look.span = max(span, (high - low) / 2 / (rows * 0.9))
        return look
    }
}

/// How a note looks.
struct NoteLook {
    var radius: Float
    /// How bright it burns at the needle, how white, and how hard it flashes when struck.
    var cool: Float
    var hot: Float
    var flash: Float

    static let kick = NoteLook(radius: 0.0100, cool: 3.4, hot: 2.6, flash: 2.6)
    static let clap = NoteLook(radius: 0.0060, cool: 2.4, hot: 1.6, flash: 1.6)
    static let hat = NoteLook(radius: 0.0036, cool: 2.0, hot: 1.0, flash: 0.8)
    static let tom = NoteLook(radius: 0.0080, cool: 2.8, hot: 2.0, flash: 2.0)
    static let crash = NoteLook(radius: 0.0070, cool: 2.8, hot: 2.4, flash: 3.0)
}

extension Lane {
    /// The colour of its light: red, green and blue in linear Display P3.
    public var light: SIMD3<Float> { look.color }

    /// The pitch in the middle of its glass.
    public var middle: Double { look.middle }

    var look: LaneLook { Self.looks[place] }

    /// By their place, from the outermost inwards. The second ring of a family is paler than the first one, and the third is
    /// darker and halfway to the next line, so nobody takes a ring for its neighbour.
    private static let looks = first.indices.flatMap { family in
        let own = first[family].color, next = family + 2 < first.count ? first[family + 1].color : [1.00, 0.160, 0.620], between = (own + next) / 2
        let colors = family + 1 < first.count ? [own, simd_mix(own, .one, SIMD3(repeating: 0.42)), between / between.max() * 0.6] : [own, [1.00, 0.620, 0.340], [1.00, 0.500, 0.720]]
        return colors.map { color in
            var look = first[family]
            look.color = color
            return look
        }
    }

    private static let first = [
        LaneLook(color: [1.00, 0.070, 0.200], radius: 1.000, halfHeight: 0.040, rowHeight: 0.026, flatRow: 0.16, middle: 40, span: 6),      // 706.5 nm
        LaneLook(color: [1.00, 0.190, 0.085], radius: 0.905, halfHeight: 0.046, rowHeight: 0.026, flatRow: 0.17, middle: 45, span: 6.5),    // 667.8 nm
        LaneLook(color: [1.00, 0.500, 0.150], radius: 0.812, halfHeight: 0.050, rowHeight: 0.022, flatRow: 0.15, middle: 60, span: 5),      // 587.6 nm
        LaneLook(color: [0.220, 1.00, 0.640], radius: 0.722, halfHeight: 0.050, rowHeight: 0.022, flatRow: 0.15, middle: 72, span: 4),      // 501.6 nm
        LaneLook(color: [0.300, 0.860, 1.00], radius: 0.642, halfHeight: 0.024, rowHeight: 0.020, flatRow: 0.15, middle: 54, span: 4),      // 492.2 nm
        LaneLook(color: [0.090, 0.360, 1.00], radius: 0.570, halfHeight: 0.056, rowHeight: 0.020, flatRow: 0.14, middle: 81, span: 4.2),    // 471.3 nm
        LaneLook(color: [0.500, 0.230, 1.00], radius: 0.490, halfHeight: 0.062, rowHeight: 0.016, flatRow: 0.085, middle: 70, span: 1.6),    // 447.1 nm
        LaneLook(color: [0.800, 0.840, 0.950], radius: 0.405, halfHeight: 0.070, rowHeight: 0.016, flatRow: 0.085, middle: 62, span: 1.6),
    ]

    /// A lead is one line of light rather than separate notes, because that is how a voice moves.
    var isLine: Bool { family == .lead }

    /// How the lane's notes look, unless the note is a drum of its own.
    var noteLook: NoteLook { Self.noteLooks[family.rawValue] }

    private static let noteLooks: [NoteLook] = [
        .kick,
        NoteLook(radius: 0.0082, cool: 3.0, hot: 1.9, flash: 1.2),
        NoteLook(radius: 0.0044, cool: 2.2, hot: 1.7, flash: 0.10),
        NoteLook(radius: 0.0046, cool: 2.8, hot: 2.0, flash: 1.9),
        NoteLook(radius: 0.0042, cool: 2.6, hot: 1.6, flash: 1.4),
        NoteLook(radius: 0.0058, cool: 3.2, hot: 2.4, flash: 2.0),
        NoteLook(radius: 0.0070, cool: 2.4, hot: 1.6, flash: 1.0),      // on the ring they are drawn as a line instead
        NoteLook(radius: 0.0070, cool: 2.4, hot: 1.6, flash: 1.0),
    ]

    func noteLook(of note: Note) -> NoteLook {
        switch note.drum {
        case .kick: .kick
        case .clap, .snare: .clap
        case .hat, .openHat, .rim, .cowbell: .hat
        case .tom: .tom
        case .crash: .crash
        case nil: noteLook
        }
    }
}
