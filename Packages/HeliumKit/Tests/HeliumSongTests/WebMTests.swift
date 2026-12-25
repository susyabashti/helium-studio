import Foundation
@testable import HeliumSong
import Testing

/// Boxes that are made up here, so everybody knows what is in them.
struct WebMTests {
    /// An element. Without a length, it is one that somebody was still recording.
    private func element(_ name: [UInt8], _ content: [UInt8], hasLength: Bool = true) -> [UInt8] {
        name + (hasLength ? [0x08] + (0..<4).reversed().map { UInt8(content.count >> ($0 * 8) & 0xFF) } : [0x01] + [UInt8](repeating: 0xFF, count: 7)) + content
    }

    private func film(_ packets: [[UInt8]], codec: String = "A_OPUS", hasLength: Bool = true) -> Data {
        let head = Array("OpusHead".utf8) + [1, 1, 0x38, 0x01, 0x80, 0xBB, 0, 0, 0, 0, 0]
        let picture = element([0xAE], element([0xD7], [1]) + element([0x86], Array("V_VP9".utf8)))
        let sound = element([0xAE], element([0xD7], [2]) + element([0x86], Array(codec.utf8)) + element([0x63, 0xA2], head) + element([0xE1], element([0x9F], [1])))
        let blocks = packets.enumerated().flatMap { index, packet in
            element([0xA3], [0x81, 0, 0, 0x80, 9, 9, 9]) + (index % 2 == 0 ? element([0xA3], [0x82, 0, 0, 0x80] + packet) : element([0xA0], element([0xA1], [0x82, 0, 0, 0] + packet) + element([0x9B], [20]) + element([0x75, 0xA2], [0x65, 0xB9, 0xAA])))
        }
        let time = element([0x1F, 0x43, 0xB6, 0x75], element([0xE7], [0]) + blocks, hasLength: hasLength)
        let all = element([0x18, 0x53, 0x80, 0x67], element([0xEC], [0, 0]) + element([0x16, 0x54, 0xAE, 0x6B], picture + sound) + time, hasLength: hasLength)
        return Data(element([0x1A, 0x45, 0xDF, 0xA3], element([0x42, 0x82], Array("webm".utf8))) + all)
    }

    @Test(arguments: [true, false]) func theSoundIsFoundBesideThePicture(hasLength: Bool) throws {
        let packets: [[UInt8]] = [[0xFC, 1, 2], [0xFC, 3], [0xFC, 4, 5, 6]], file = film(packets, hasLength: hasLength)
        #expect(Audio.kind(of: file) == "webm" && !WebM.isOne(Data("RIFF".utf8)))
        let track = try #require(WebM.read(file))
        #expect(track == WebM.Track(number: 2, isOpus: true, channels: 1, lead: 312, rest: 320, packets: packets.map { Data($0) }))
        let sound = try #require(WebM.sound(in: file))
        #expect(Audio.kind(of: sound) == "caf" && sound.suffix(9).elementsEqual(packets.joined()))
    }

    @Test func aPacketSaysHowLongItIs() {
        #expect([[0xFC], [0xFD, 0], [0x78], [0x18], [0xE3, 3], []].map { WebM.samples(in: Data($0 as [UInt8])) } == [960, 1920, 960, 2880, 360, 0])
    }

    @Test func otherBoxesAreLeftAlone() {
        #expect(WebM.sound(in: film([[0xFC]], codec: "A_VORBIS")) == nil && WebM.sound(in: film([])) == nil && WebM.sound(in: Data("RIFF".utf8)) == nil && WebM.sound(in: Data()) == nil)
        // One that ends in the middle, wherever that is, is no trouble.
        let file = film([[0xFC, 1, 2], [0xFC, 3]])
        for count in 0..<file.count { _ = WebM.sound(in: file.prefix(count)) }
        #expect(WebM.read(file.dropLast(20))?.packets.count == 1)
    }
}
