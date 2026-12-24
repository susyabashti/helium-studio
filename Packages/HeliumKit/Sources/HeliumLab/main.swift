// helium-lab frames <folder> <width> <height> <beat> [<beat> ...]    pictures of the session at those beats
// helium-lab idle <folder> <width> <height> <seconds>                the finished song, turning in silence
// helium-lab speed <width> <height>                                  how long a frame of the full song takes
// helium-lab poses <folder> <width> <height>                         while somebody talks or hums, and while an agent works
// helium-lab timeline <folder> <width> <height>                      the ring unrolls into the timeline, and tracks open there
// helium-lab wall <folder> <width> <height>                          the picture moves to a wall, and what a projector gets
// helium-lab sound <file.wav> [<beats>]                              the session as sound
// helium-lab hear <recording> [<recording> ...]                      what the app would understand, and how soon
// helium-lab hum <recording> [<recording> ...]                       the notes in it, if it starts on the first beat
//
// All of them use the demo song. To use another one, start with: helium-lab --song <file.helium> ...

import CoreImage
import Foundation
import HeliumSong
import HeliumSound
import HeliumStage
import HeliumTalk
import Metal
import QuartzCore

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

/// Plays the finished song, and takes pictures along the way.
struct Reel {
    var stage: Rehearsal
    private var beat = 2.0, taken = 0
    private let folder: URL

    init(width: Double, height: Double, folder: String) throws {
        stage = try Rehearsal(width: Int(width), height: Int(height))
        stage.input.arrangement = finished
        stage.input.isIdle = false
        stage.input.scale = height / 800
        self.folder = URL(filePath: folder)
        try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
    }

    /// Changes something, plays on, and takes pictures at these times after the change.
    mutating func pictures(_ name: String, at times: [Double], _ change: (inout StageInput) -> Void) throws {
        change(&stage.input)
        var now = 0.0
        for time in times {
            for _ in 0..<Int(((time - now) * Rehearsal.rate).rounded()) {
                stage.advance(to: beat)
                beat += beatsPerFrame
            }
            now = time
            stage.draw()
            taken += 1
            try stage.save(folder.appending(path: String(format: "%02d-%@-%.2f.png", taken, name, time)))
        }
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

    // Somebody hums a new lead for one loop from beat 8 on, and their voice settles onto the notes.
    var stage = try Rehearsal(width: Int(number(2)), height: Int(number(3)))
    let tune: [(beat: Double, pitch: Double)] = [(0, 62), (1.5, 65), (2, 69), (4, 72), (5.5, 70), (6, 69), (8, 65), (9, 67), (10, 69), (11.5, 67), (12, 64), (14, 62)]
    let live = LiveHum(start: 8), end = 8 + Song.beats
    var quiet = played.song, answer = played.song
    quiet.tracks[.lead] = nil
    stage.input.arrangement = finished
    stage.input.isIdle = false
    stage.input.voice = { 0.5 }
    var beat = 0.0
    for wanted in [7.5, 12, 17, 23.5, end + 0.3, end + 1, end + 3, end + 12] {
        while beat < wanted {
            beat += beatsPerFrame
            if beat > 4, stage.input.singer == nil {
                stage.input.arrangement.change(to: quiet, at: 8)
                stage.input.singer = StageInput.Singer(hum: live, lane: .lead, from: 8, middle: 74)
                stage.input.attention = .hum
            }
            let sung = beat - 8
            if stage.input.attention == .hum, sung < Song.beats {
                let note = tune.last { $0.beat <= sung }, next = tune.first { $0.beat > sung }?.beat ?? Song.beats
                let slide = 0.7 * exp(-(sung - (note?.beat ?? 0)) * 6), shake = 0.25 * sin(sung * 17)
                live.add(Hum.Reading(beat: sung, pitch: next - sung > 0.2 ? note.map { $0.pitch - slide + shake } : nil, loudness: note == nil ? -60 : -20))
            }
            if beat > end + 0.25, stage.input.attention == .hum {
                answer.tracks[.lead] = Track(name: "Lead", instrument: .softLead, notes: live.hum.notes(in: quiet, near: 74))
                stage.input.arrangement.change(to: answer, at: end)
                stage.input.attention = .music
            }
            stage.advance(to: beat)
        }
        stage.draw()
        try stage.save(URL(filePath: arguments[1]).appending(path: "humming-\(wanted).png"))
    }

case "timeline":
    var reel = try Reel(width: number(2), height: number(3), folder: arguments[1])
    func open(_ lane: Lane) -> StageInput.OpenTrack? { played.song.tracks[lane].map { StageInput.OpenTrack(lane: lane, rows: NoteRows(for: $0, on: lane)) } }
    try reel.pictures("ring", at: [3]) { _ in }
    try reel.pictures("unrolling", at: [0.15, 0.3, 0.45, 0.6, 0.8, 1.1, 3]) { $0.view = .timeline }
    try reel.pictures("piano", at: [0.2, 2]) { $0.open = open(.piano) }
    try reel.pictures("drums", at: [0.2, 2]) { $0.open = open(.drums) }
    try reel.pictures("lead", at: [2]) { $0.open = open(.lead) }
    try reel.pictures("closed", at: [2]) { $0.open = nil }
    try reel.pictures("agent", at: [1]) { $0.attention = .agent(.bass) }
    try reel.pictures("back", at: [0.2, 0.4, 0.7, 1.2, 3]) { ($0.attention, $0.view) = (.music, .ring) }

case "wall":
    var reel = try Reel(width: number(2), height: number(3), folder: arguments[1])
    let hung = Corners(CGRect(x: 0.267, y: 0.116, width: 0.466, height: 0.42))
    try reel.pictures("ring", at: [3]) { _ in }
    try reel.pictures("room", at: [0.1, 0.2, 0.35, 0.5, 0.8, 3]) { ($0.wall, $0.hasRoom) = (hung, true) }
    try reel.pictures("bright", at: [1]) { $0.brightness = 1.8 }
    try reel.pictures("talking", at: [2]) { ($0.brightness, $0.attention) = (1, .voice) }
    try reel.pictures("back", at: [0.2, 0.5, 3]) { ($0.attention, $0.wall) = (.music, nil) }

    var projector = try Reel(width: number(2), height: number(3), folder: arguments[1] + "/projector")
    let crooked = Corners.full.moving(.topLeft, to: [0.12, 0.05]).moving(.topRight, to: [0.93, 0.16]).moving(.bottomRight, to: [0.97, 0.86]).moving(.bottomLeft, to: [0.06, 0.97])
    try projector.pictures("full", at: [3]) { $0.wall = .full }
    try projector.pictures("crooked", at: [1]) { $0.wall = crooked }
    try projector.pictures("talking", at: [2]) { $0.attention = .voice }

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

case "hum":
    for path in arguments.dropFirst() {
        let live = LiveHum(start: 0), start = CACurrentMediaTime() + 0.2, beatsPerSecond = played.song.tempo / 60, end = start + Song.beats / beatsPerSecond
        try await Ear(.file(URL(filePath: path))).hum(from: start, until: { CACurrentMediaTime() > end + 0.12 }) { time, pitch, loudness in
            live.add(Hum.Reading(beat: (time - start) * beatsPerSecond, pitch: pitch, loudness: loudness))
        }
        print(path)
        for feel in Hum.Feel.allCases {
            let notes = live.hum.notes(in: played.song, feel: feel)
            print("\(feel.rawValue):", notes.map { "\(Pitch.name($0.pitch)) at \($0.beat.formatted(.number.precision(.fractionLength(0...2)))) for \($0.length.formatted(.number.precision(.fractionLength(0...2))))" }.joined(separator: ", "))
        }
    }

case "sound":
    guard arguments.count > 1 else { fail("Which file?") }
    let beats = arguments.count > 2 ? number(2) : Double(played.steps.count + 1) * Song.beats
    try SoundFile.write(SoundFile.render(session, beats: beats), to: URL(filePath: arguments[1]))

default:
    fail("Use: helium-lab frames | idle | speed | poses | timeline | wall | sound | hear | hum")
}
