import Foundation

/// Videos and sounds from the web often come as WebM. macOS knows the Opus sound in them, but not the box it comes in. This takes
/// the sound out and puts it into a box that macOS opens, without changing it.
public enum WebM {
    /// Whether a file begins like one.
    public static func isOne(_ start: Data) -> Bool { start.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) }

    /// The first sound in it, as a CAF file. Nil if there is none, or one of another kind.
    public static func sound(in file: Data) -> Data? {
        guard let track = read(file), !track.packets.isEmpty, 1...2 ~= track.channels else { return nil }
        return box(track)
    }

    struct Track: Equatable {
        var number = 0
        var isOpus = false
        var channels = 2
        /// How many samples at the start only warm up the decoder.
        var lead = 0
        /// How many at the end are only there to fill the last packet.
        var rest = 0
        var packets: [Data] = []
    }

    // MARK: - Out of one box

    /// A WebM file is made of elements in elements, each with a name, a length and what is in it. The names are different on every
    /// floor, so it is enough to go through them one by one and to step into the few that matter. That way it doesn't matter
    /// either that a browser leaves out the lengths of the large ones while it records.
    static func read(_ file: Data) -> Track? { file.withUnsafeBytes(read) }

    private static func read(_ bytes: UnsafeRawBufferPointer) -> Track? {
        var at = 0, tracks: [Track] = [], chosen: Int?

        func number(_ count: Int, keepingMark: Bool) -> Int? {
            guard count <= 8, at + count <= bytes.count else { return nil }
            var value = Int(bytes[at])
            if !keepingMark { value &= 0xFF >> count }
            for index in 1..<max(count, 1) { value = value << 8 | Int(bytes[at + index]) }
            at += count
            return value
        }
        /// The zeros in front of the first bit say how many more bytes there are.
        func next(keepingMark: Bool) -> Int? { at < bytes.count ? number(bytes[at].leadingZeroBitCount + 1, keepingMark: keepingMark) : nil }

        while let name = next(keepingMark: true) {
            guard let length = next(keepingMark: false) else { break }
            switch name {
            case 0x1853_8067, 0x1654_AE6B, 0x1F43_B675, 0xA0, 0xE1:              // the file, its tracks, a stretch of time, a block in it, what a sound is like
                continue
            case 0xAE:                                                          // a track
                tracks.append(Track())
                continue
            default: break
            }
            guard length <= bytes.count - at else { break }                     // it ends in the middle
            let content = bytes[at..<(at + length)]
            at += length
            var value: Int { content.prefix(7).reduce(0) { $0 << 8 | Int($1) } }
            switch name {
            case 0xD7 where !tracks.isEmpty: tracks[tracks.count - 1].number = value
            case 0x86 where !tracks.isEmpty: tracks[tracks.count - 1].isOpus = String(decoding: content, as: UTF8.self) == "A_OPUS"
            case 0x63A2 where !tracks.isEmpty && content.count >= 12:           // how the sound begins
                let head = Array(content)
                (tracks[tracks.count - 1].channels, tracks[tracks.count - 1].lead) = (Int(head[9]), Int(head[10]) | Int(head[11]) << 8)
            case 0xA3, 0xA1:                                                    // a piece of a track: its number, two bytes for when, one for how
                chosen = chosen ?? tracks.firstIndex(where: \.isOpus)
                guard let chosen, let first = content.first, first != 0 else { continue }
                let count = first.leadingZeroBitCount + 1
                guard content.count > count + 3 else { continue }
                let number = content.dropFirst().prefix(count - 1).reduce(Int(first) & 0xFF >> count) { $0 << 8 | Int($1) }
                guard number == tracks[chosen].number else { continue }
                guard content[content.startIndex + count + 2] & 0x06 == 0 else { return nil }   // several in one, which nobody does with Opus
                tracks[chosen].packets.append(Data(content.dropFirst(count + 3)))
            case 0x75A2:                                                        // what to leave out of the block before, in billionths of a second
                if let chosen, content.count <= 4, content.first ?? 0x80 < 0x80 { tracks[chosen].rest = (value * 48 + 500_000) / 1_000_000 }
            default: break
            }
        }
        return chosen.map { tracks[$0] }
    }

    // MARK: - Into another one

    /// How many samples a packet holds, at 48,000 a second. Its first byte says so.
    static func samples(in packet: Data) -> Int {
        guard let first = packet.first else { return 0 }
        let kind = Int(first >> 3), one = kind < 12 ? [480, 960, 1920, 2880][kind & 3] : kind < 16 ? [480, 960][kind & 1] : [120, 240, 480, 960][kind & 3]
        let count = switch first & 3 { case 0: 1; case 1, 2: 2; default: packet.count > 1 ? Int(packet[packet.startIndex + 1] & 63) : 0 }
        return one * count
    }

    private static func box(_ track: Track) -> Data {
        var file = Data("caff".utf8)
        func add(_ number: some FixedWidthInteger) { withUnsafeBytes(of: number.bigEndian) { file += Data($0) } }
        func chunk(_ name: String, _ length: Int) { file += Data(name.utf8); add(Int64(length)) }
        file += [0, 1, 0, 0]

        let lengths = track.packets.map(samples), same = Set(lengths).count == 1 ? lengths[0] : 0
        chunk("desc", 32)
        add((48_000.0).bitPattern); file += Data("opus".utf8); add(UInt32(0)); add(UInt32(0)); add(UInt32(same)); add(UInt32(track.channels)); add(UInt32(0))

        // How long every packet is: seven bits in a byte, with a mark on all but the last.
        var table = Data()
        func note(_ number: Int) {
            let parts = sequence(first: number) { $0 >> 7 == 0 ? nil : $0 >> 7 }.map { UInt8($0 & 0x7F) }.reversed()
            table += parts.dropLast().map { $0 | 0x80 } + [parts.last!]
        }
        for (packet, length) in zip(track.packets, lengths) {
            note(packet.count)
            if same == 0 { note(length) }
        }
        chunk("pakt", 24 + table.count)
        add(Int64(track.packets.count)); add(Int64(max(lengths.reduce(0, +) - track.lead - track.rest, 0))); add(Int32(track.lead)); add(Int32(track.rest))
        file += table

        chunk("data", 4 + track.packets.reduce(0) { $0 + $1.count })
        add(UInt32(0))
        for packet in track.packets { file += packet }
        return file
    }
}
