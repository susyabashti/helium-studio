/// What a sound looks like, and what there is to say about it in numbers.
public struct Portrait: Hashable, Sendable {
    /// How far it swings, from 0 to 1, moment by moment from its start to its end.
    public var shape: [Float]
    /// How bright it is at the same moments: 0 is as low as anybody hears, and 1 is a hiss.
    public var brightness: [Float]
    /// How long that is.
    public var seconds: Double
    /// It goes on for as long as somebody holds it.
    public var isHeld: Bool
    /// Seconds until it is there.
    public var attack: Double
    /// How much of it differs between left and right.
    public var width: Double
    /// How loud each octave is against the whole sound, in decibels, from 45 Hz up.
    public var octaves: [Double]

    public init(shape: [Float], brightness: [Float], seconds: Double, isHeld: Bool, attack: Double, width: Double, octaves: [Double]) {
        (self.shape, self.brightness, self.seconds, self.isHeld, self.attack, self.width, self.octaves) = (shape, brightness, seconds, isHeld, attack, width, octaves)
    }

    /// The number of moments.
    public static let moments = 160

    /// What there is to see of silence.
    public static let still = Portrait(
        shape: (0..<moments).map { let way = Float($0) / Float(moments - 1) * 2 - 1; return 0.012 * (1 - way * way) }, brightness: (0..<moments).map { 0.2 + 0.6 * Float($0) / Float(moments - 1) },
        seconds: 2, isHeld: false, attack: 0, width: 0, octaves: []
    )

    /// Several of them, one after the other, such as the drums of a kit. Nil if there are none.
    public static func joined(_ all: [Portrait]) -> Portrait? {
        guard all.count > 1, var whole = all.first else { return all.first }
        whole.shape = (0..<moments).map { let place = $0 * all.count; return all[place / moments].shape[place % moments] }
        whole.brightness = (0..<moments).map { let place = $0 * all.count; return all[place / moments].brightness[place % moments] }
        (whole.seconds, whole.isHeld) = (Double(all.count) / 2, false)        // Helium plays one of them each half second
        return whole
    }
}
