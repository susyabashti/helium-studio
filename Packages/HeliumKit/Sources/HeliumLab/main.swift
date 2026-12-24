// helium-lab frames <folder> <width> <height> <beat> [<beat> ...]    pictures of the session at those beats
// helium-lab idle <folder> <width> <height> <seconds>                the finished song, turning in silence
// helium-lab speed <width> <height>                                  how long a frame of the full song takes
// helium-lab poses <folder> <width> <height>                         while somebody talks, and while an agent works
// helium-lab sound <file.wav> [<beats>]                              the session as sound
// helium-lab hear <recording> [<recording> ...]                      what the app would understand, and how soon
//
// All of them use the demo song. To use another one, start with: helium-lab --song <file.helium> ...

import CoreImage
import Foundation
import HeliumSong
import HeliumSound
import HeliumStage
import HeliumTalk
import Metal

let given = Array(CommandLine.arguments.dropFirst())
let hasSong = given.count > 1 && given[0] == "--song"
let arguments = hasSong ? Array(given.dropFirst(2)) : given
let played = hasSong ? song(at: given[1]) : DiscoSession.session

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func song(at path: String) -> Session {
    do { return try Songbook().open(URL(filePath: path)) } catch { fail("\(path) can't be opened. \(error.localizedDescription)") }
}

func number(_ index: Int) -> Double {
    guard arguments.indices.contains(index), let value = Double(arguments[index]) else { fail("Argument \(index + 1) should be a number.") }
    return value
}

/// Plays the stage frame by frame, exactly as the app would, without a window.
struct Rehearsal {
    static let rate = 60.0

    let renderer: StageRenderer
    let texture: any MTLTexture
    var director = StageDirector()
    var input = StageInput()
    let size: SIMD2<Double>

    init(width: Int, height: Int) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw StageError.needsMetal4 }
        renderer = try StageRenderer(device: device)
        size = [Double(width), Double(height)]
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StageRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw StageError.missing("a picture") }
        self.texture = texture
        let set = try device.makeResidencySet(descriptor: MTLResidencySetDescriptor())
        set.addAllocation(texture)
        set.commit()
        renderer.use(set)
    }

    mutating func advance(to beat: Double) {
        director.update(input, clock: Moment(beat: beat, isPlaying: true), seconds: 1 / Self.rate, size: size)
    }

    func draw() {
        renderer.draw(director.frame, to: texture)
    }

    func save(_ url: URL) throws {
        renderer.finishDrawing()
        let row = texture.width * 8
        var pixels = Data(count: row * texture.height)
        pixels.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        }
        let image = CIImage(bitmapData: pixels, bytesPerRow: row, size: size.cgSize, format: .RGBAh, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3))
        try CIContext().writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!)
        print(url.path)
    }
}

extension SIMD2<Double> {
    var cgSize: CGSize { CGSize(width: x, height: y) }
}

let session = Arrangement(played, from: 0, spacing: Song.beats)
let finished = Arrangement(always: played.song)
let beatsPerFrame = played.song.tempo / 60 / Rehearsal.rate

switch arguments.first {
case "frames":
    var stage = try Rehearsal(width: Int(number(2)), height: Int(number(3)))
    stage.input.arrangement = session
    stage.input.isIdle = false
    var beat = -4.0
    for wanted in arguments.indices.dropFirst(4).map({ number($0) }).sorted() {
        while beat < wanted {
            beat = min(beat + beatsPerFrame, wanted)
            stage.advance(to: beat)
        }
        stage.draw()
        try stage.save(URL(filePath: arguments[1]).appending(path: "beat-\(wanted.formatted(.number.grouping(.never))).png"))
    }

case "idle":
    var stage = try Rehearsal(width: Int(number(2)), height: Int(number(3)))
    stage.input.arrangement = finished
    for _ in 0..<Int(number(4) * Rehearsal.rate) { stage.advance(to: 0) }
    stage.draw()
    try stage.save(URL(filePath: arguments[1]).appending(path: "idle.png"))

case "speed":
    var stage = try Rehearsal(width: Int(number(1)), height: Int(number(2)))
    stage.input.arrangement = finished
    stage.input.isIdle = false
    var gpu: [Double] = [], cpu: [Double] = []
    for frame in 0..<600 {
        let start = ContinuousClock.now
        stage.advance(to: Double(frame) * beatsPerFrame)
        stage.draw()
        let spent = ContinuousClock.now - start
        stage.renderer.finishDrawing()
        cpu.append(Double(spent.components.attoseconds) / 1e15)
        gpu.append(stage.renderer.lastGPUTime * 1000)
    }
    func summary(_ times: [Double]) -> String {
        let sorted = times.dropFirst(60).sorted()
        return String(format: "median %.2f ms, 99%% under %.2f ms", sorted[sorted.count / 2], sorted[sorted.count * 99 / 100])
    }
    print("\(Int(stage.size.x)) × \(Int(stage.size.y))\ngraphics: \(summary(gpu))\nprocessor: \(summary(cpu))")

case "poses":
    /// Plays the finished song, and takes pictures at these times after `attention` changes.
    func pictures(_ name: String, of arrangement: Arrangement, _ attention: StageInput.Attention, at times: [Double]) throws {
        var stage = try Rehearsal(width: Int(number(2)), height: Int(number(3)))
        stage.input.arrangement = arrangement
        stage.input.isIdle = false
        var frame = 0
        func play(_ seconds: Double) {
            for _ in 0..<Int(seconds * Rehearsal.rate) {
                stage.advance(to: Double(frame) * beatsPerFrame)
                frame += 1
            }
        }
        play(3)
        stage.input.attention = attention
        stage.input.voice = { 0.6 }
        var now = 0.0
        for time in times {
            play(time - now)
            now = time
            stage.draw()
            try stage.save(URL(filePath: arguments[1]).appending(path: "\(name)-\(time).png"))
        }
        stage.input.attention = .music
        play(0.4)
        stage.draw()
        try stage.save(URL(filePath: arguments[1]).appending(path: "\(name)-back.png"))
    }
    try pictures("talking", of: finished, .voice, at: [0.2, 0.5, 2.5])
    try pictures("working", of: finished, .agent(.bass), at: [0.3, 1.5])
    try pictures("empty", of: Arrangement(), .music, at: [1.5])

case "hear":
    for path in arguments.dropFirst() {
        let ear = Ear(.file(URL(filePath: path)))
        try await ear.getReady()
        let start = ContinuousClock.now
        @Sendable func time() -> String { String(format: "%5d ms", Int(start.duration(to: .now) / .milliseconds(1))) }
        print(path)
        // As if the key was let go at the end of the recording, and then as if the microphone was clicked.
        let held = try await ear.hear(until: .when { false }, expecting: Phrases.expected(in: played.song)) { print(time(), $0) }
        print(time(), "= \(held)")
        let clicked = try await ear.hear(until: .quiet { false }, expecting: Phrases.expected(in: played.song)) { _ in }
        print(time(), "= \(clicked) (clicked)")
    }

case "sound":
    guard arguments.count > 1 else { fail("Which file?") }
    let beats = arguments.count > 2 ? number(2) : Double(played.steps.count + 1) * Song.beats
    try SoundFile.write(SoundFile.render(session, beats: beats), to: URL(filePath: arguments[1]))

default:
    fail("Use: helium-lab frames | idle | speed | poses | sound | hear")
}
