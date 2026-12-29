// helium-lab frames <folder> <width> <height> <beat> [<beat> ...]    pictures of the session at those beats
// helium-lab idle <folder> <width> <height> <seconds>                the finished song, turning in silence
// helium-lab speed <width> <height>                                  how long a frame of the full song takes
// helium-lab poses <folder> <width> <height>                         while somebody talks or hums, and while an agent works
// helium-lab timeline <folder> <width> <height>                      the ring unrolls into the timeline, and tracks open there
// helium-lab sing <folder> <width> <height>                          somebody sings, and turns into other people
// helium-lab wall <folder> <width> <height>                          the picture moves to a wall, and what a projector gets
// helium-lab covers <folder>                                         the small pictures of all looks, for the settings of the app
// helium-lab sound <file.wav> [<beats>]                              the session as sound
// helium-lab mix <file.wav or file.m4a>                              the whole song, as the app exports it
// helium-lab sounds <file.heliumpack> <folder>                       every sound in a pack on its own, and how soon somebody hears it
// helium-lab file <recording> <folder>                               what there is to know about a sound file, and how it goes with the song
// helium-lab grow <folder>                                           longer songs: one with sections and a sound file, one with every track there can be
// helium-lab hear <recording> [<recording> ...]                      what the app would understand, and how soon
// helium-lab voices <recording> <folder>                             a recording that starts on the first beat, as every voice
// helium-lab hum <recording> [<recording> ...]                       the notes in it, if it starts on the first beat
//
// All of them use the demo song. To use another one, start with: helium-lab --song <file.helium> ...
// Pictures show the ring. For another look, start with: helium-lab --look <name> ... and for the timeline: helium-lab --view timeline ...

import AVFAudio
import CoreImage
import Foundation
import HeliumSong
import HeliumSound
import HeliumStage
import HeliumTalk
import Metal
import QuartzCore

var given = Array(CommandLine.arguments.dropFirst()), chosen: [String: String] = [:]
while given.count > 1, ["--song", "--look", "--view"].contains(given[0]) {
    chosen[given[0]] = given[1]
    given.removeFirst(2)
}
let arguments = given
let played = chosen["--song"].map(song) ?? DiscoSession.session
let chosenLook = chosen["--look"].map(called) ?? .ring
let view = chosen["--view"] == "timeline" ? StageInput.View.timeline : .ring

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func song(at path: String) -> Session {
    do { return AudioFile.unpack(try Songbook().open(URL(filePath: path))) } catch { fail("\(path) can't be opened. \(error.localizedDescription)") }
}

func called(_ name: String) -> Look {
    guard let look = Look(rawValue: name.lowercased()) else { fail("There is no look called \(name). There are \(Look.allCases.map(\.rawValue).joined(separator: ", ")).") }
    return look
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

    init(width: Int, height: Int, look: Look = chosenLook) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw StageError.needsMetal4 }
        renderer = try StageRenderer(device: device)
        try renderer.prepare(look)
        input.look = look
        input.view = view
        input.lanes = TimelineLayout.lanes(for: played.song.tracks.keys)
        input.takes = Dictionary(played.takes.map { ($0.id, $0.line) }) { $1 }
        input.audio = Dictionary(played.audio.map { ($0.id, $0) }) { $1 }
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

    /// `finish` can still change the picture, for example cut out a part of it.
    func save(_ url: URL, _ finish: (CIImage) -> CIImage = { $0 }) throws {
        renderer.finishDrawing()
        let row = texture.width * 8
        var pixels = Data(count: row * texture.height)
        pixels.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        }
        let image = CIImage(bitmapData: pixels, bytesPerRow: row, size: size.cgSize, format: .RGBAh, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3))
        try CIContext().writePNGRepresentation(of: finish(image), to: url, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!)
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

/// How the song came to be, step by step. One with several sections plays from start to end instead.
let session = played.form.order.count > 1 ? Arrangement(played.form) : Arrangement(played, from: 0, spacing: Song.beats)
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

case "covers":
    /// A look at one of its best moments: which part of the picture to cut out, as shares of its size from the top left corner, how bright,
    /// and for how many beats it has been going.
    struct Cover {
        var look: Look
        var beat: Double, middle: SIMD2<Double>, side: Double
        var brightness = 1.0, lead = 12.0
    }
    let covers = [
        Cover(look: .ring, beat: 124.2, middle: [0.535, 0.505], side: 0.60, brightness: 2.4),
        Cover(look: .orb, beat: 117.2, middle: [0.5, 0.475], side: 0.80),
        Cover(look: .aurora, beat: 119.2, middle: [0.47, 0.46], side: 0.86, brightness: 1.35, lead: 70),
        Cover(look: .bloom, beat: 122.3, middle: [0.5, 0.47], side: 0.90),
        Cover(look: .cell, beat: 115.2, middle: [0.505, 0.49], side: 0.80),
        Cover(look: .pixel, beat: 122.3, middle: [0.5, 0.60], side: 0.76),
        Cover(look: .dream, beat: 124.4, middle: [0.5, 0.485], side: 0.94),
    ]
    let size = 1200.0, small = 240.0
    for cover in covers {
        var stage = try Rehearsal(width: Int(size), height: Int(size), look: cover.look)
        stage.input.arrangement = session
        stage.input.isIdle = false
        (stage.input.scale, stage.input.brightness) = (2, cover.brightness)
        for beat in stride(from: cover.beat - cover.lead, through: cover.beat, by: beatsPerFrame) { stage.advance(to: beat) }
        stage.draw()
        let side = cover.side * size, corner = (cover.middle * size - side / 2).clamped(lowerBound: [0, 0], upperBound: [size - side, size - side])
        try stage.save(URL(filePath: arguments[1]).appending(path: "\(cover.look.rawValue).png")) {
            $0.transformed(by: CGAffineTransform(translationX: -corner.x, y: corner.y + side - size)).clampedToExtent()
                .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: small / side])
                .cropped(to: CGRect(x: 0, y: 0, width: small, height: small))
        }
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

case "sing":
    // A made-up take: a line with a slide into every note, and a breath here and there.
    let tune: [(beat: Double, pitch: Double)] = [(0, 50), (1, 53), (2, 57), (3.5, 55), (4, 53), (6, 52), (7, 53), (8, 57), (9, 60), (10, 58), (11.5, 57), (12, 55), (14, 50)]
    let readings = stride(from: -0.5, to: Song.beats, by: 0.02).map { beat in
        let index = tune.lastIndex { $0.beat <= beat }, since = index.map { beat - tune[$0].beat } ?? 0, next = index.map { $0 + 1 < tune.count ? tune[$0 + 1].beat : Song.beats } ?? 0
        let from = index.map { $0 > 0 ? tune[$0 - 1].pitch : tune[$0].pitch - 2 } ?? 0, isBreath = index.map { [2, 6, 9, 12].contains($0) } == true && next - beat < 0.45
        return Hum.Reading(beat: beat, pitch: isBreath ? nil : index.map { tune[$0].pitch + (from - tune[$0].pitch) * exp(-since * 9) + 0.25 * sin(beat * 17) * min(since, 1) }, loudness: index == nil || isBreath ? -60 : -20 - since * 2)
    }
    func singing(_ voice: Voice) -> Song {
        var song = played.song
        song.tracks[.vocals] = Track(name: "Vocals", Vocal(take: "lab", voice: voice))
        return song
    }
    var stage = try Rehearsal(width: Int(number(2)), height: Int(number(3))), beat = 2.0, taken = 0
    let live = LiveHum(start: 8), end = 8 + Song.beats
    stage.input.arrangement = finished
    (stage.input.isIdle, stage.input.scale, stage.input.voice) = (false, number(3) / 800, { 0.5 })
    stage.input.takes = ["lab": Hum(start: 8, readings)]
    /// Plays on, and takes a picture.
    func picture(_ name: String, after seconds: Double) throws {
        for _ in 0..<Int((seconds * Rehearsal.rate).rounded()) {
            let next = beat + beatsPerFrame
            for reading in readings where reading.beat > beat - 8 && reading.beat <= next - 8 { live.add(reading) }
            beat = next
            stage.advance(to: beat)
        }
        stage.draw()
        taken += 1
        try stage.save(URL(filePath: arguments[1]).appending(path: String(format: "%02d-%@.png", taken, name)))
    }
    try FileManager.default.createDirectory(at: URL(filePath: arguments[1]), withIntermediateDirectories: true)
    let second = played.song.tempo / 60
    try picture("before", after: 2 / second)
    (stage.input.singer, stage.input.attention) = (StageInput.Singer(hum: live, lane: .vocals, from: 8, middle: Lane.vocals.middle), .hum)
    try picture("counting-in", after: 4 / second)
    for bar in 1...4 { try picture("singing-\(bar)", after: (bar == 4 ? 3.9 : 4) / second) }
    stage.input.arrangement.change(to: singing(.natural), at: end)
    stage.input.attention = .music
    for seconds in [0.3, 1, 3] { try picture("sung", after: seconds) }
    try picture("natural", after: end / second)
    for voice in Voice.allCases.dropFirst() {
        stage.input.arrangement = Arrangement(always: singing(voice))
        if voice == .choir { for _ in 0..<3 { try picture("becoming-choir", after: 0.12) } }
        try picture(voice.rawValue, after: 2)
    }
    (stage.input.view, stage.input.lanes, stage.input.arrangement) = (.timeline, TimelineLayout.lanes(for: singing(.harmony).tracks.keys), Arrangement(always: singing(.harmony)))
    try picture("timeline", after: 3)
    stage.input.open = StageInput.OpenTrack(lane: .vocals)
    for seconds in [0.15, 2] { try picture("open", after: seconds) }
    stage.input.arrangement = Arrangement(always: singing(.choir))
    try picture("open-choir", after: 2)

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
        let held = try await ear.hear(until: .when { false }, expecting: Phrases.expected(in: played.form)) { print(time(), $0) }
        print(time(), "= \(held.text)", held.heard.map { "(\($0))" } ?? "")
        let clicked = try await ear.hear(until: .quiet { false }, expecting: Phrases.expected(in: played.form)) { _ in }
        print(time(), "= \(clicked.text) (clicked)")
    }

case "voices":
    // What the recording lacks to the end of the loop is silence.
    let source = try AVAudioFile(forReading: URL(filePath: arguments[1])), folder = URL(filePath: arguments[2])
    let all = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: AVAudioFrameCount(source.length))!
    try source.read(into: all)
    let tempo = played.song.tempo, seconds = Song.beats * 60 / tempo, lead = 0.25
    var samples = try TakeFile.convert(Array(UnsafeBufferPointer(start: all.floatChannelData![0], count: Int(all.frameLength))), from: source.processingFormat.sampleRate, to: TakeFile.rate)
    samples = [Float](repeating: 0, count: Int(lead * TakeFile.rate)) + samples + [Float](repeating: 0, count: Int(seconds * TakeFile.rate))
    samples = Array(samples.prefix(Int((seconds + 2 * lead) * TakeFile.rate)))
    func timed<Result>(_ name: String, _ work: () throws -> Result) rethrows -> Result {
        let start = ContinuousClock.now
        defer { print(name, "\(Int(start.duration(to: .now) / .milliseconds(1))) ms") }
        return try work()
    }
    func loudness(_ sound: some Collection<Float>) -> Double { 10 * log10(sound.reduce(0) { $0 + Double($1 * $1) } / Double(max(sound.count, 1)) + 1e-10) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    let packed = try timed("packing") { try TakeFile.pack(samples) }
    print(packed.count / 1000, "kB, unpacked again", try timed("unpacking") { try TakeFile.unpack(packed) }.count == samples.count)
    let line = Hum(start: 0, Hum(start: 0, timed("listening") { Tape.readings(of: samples, from: -lead * tempo / 60, tempo: tempo) }).sung(during: -1..<Song.beats + 1))
    print(line.tones(in: played.song.harmony).map { "\(Pitch.name($0.pitch))@\($0.beats.lowerBound.formatted(.number.precision(.fractionLength(1))))" }.joined(separator: " "))
    let take = Take(id: "lab", tempo: tempo, lead: lead, line: line, sound: packed)
    for voice in Voice.allCases {
        var song = played.song
        song.tracks[.vocals] = Track(name: "Vocals", Vocal(take: "lab", voice: voice))
        let mixed = timed(voice.rawValue) { SoundFile.render(Arrangement(always: song), beats: Song.beats, takes: [take]) }
        try SoundFile.write(mixed, to: folder.appending(path: "\(voice.rawValue)-with-music.wav"))
        for lane in Lane.band { song.tracks[lane] = nil }
        try SoundFile.write(SoundFile.render(Arrangement(always: song), beats: Song.beats, takes: [take]), to: folder.appending(path: "\(voice.rawValue).wav"))
    }

    // The same as if it had been recorded next to the speakers, and how much of the music is left once it was taken out.
    let music = SoundFile.render(finished, beats: Song.beats + 2 * lead * tempo / 60).left, sung = loudness(samples)
    for quieter in [30.0, 20, 12, 6] {
        let gain = Float(pow(10, (sung - quieter - loudness(music)) / 20)), room = zip(samples, music).map { $0 + $1 * gain }
        let clean = try timed("taking out music that is \(Int(quieter)) dB below the voice") { try TakeFile.withoutMusic(room, rate: TakeFile.rate) }
        let alone = try TakeFile.withoutMusic(samples, rate: TakeFile.rate), block = 4800
        let quiet = stride(from: block, to: samples.count - 2 * block, by: block).filter { samples[($0 - block)..<($0 + 2 * block)].allSatisfy { abs($0) < 0.002 } }.flatMap { $0..<$0 + block }
        print("  voice \(Int(loudness(alone) - sung)) dB, music in the gaps from \(Int(loudness(quiet.map { room[$0] }) - sung)) to \(Int(loudness(quiet.map { clean[$0] }) - sung)) dB")
        try SoundFile.write((room, room), to: folder.appending(path: "room-\(Int(quieter)).wav"))
        try SoundFile.write((clean, clean), to: folder.appending(path: "clean-\(Int(quieter)).wav"))
    }

case "hum":
    for path in arguments.dropFirst() {
        let live = LiveHum(start: 0), start = CACurrentMediaTime() + 0.2, beatsPerSecond = played.song.tempo / 60, end = start + Song.beats / beatsPerSecond
        try await Ear(.file(URL(filePath: path))).follow(from: start, until: { CACurrentMediaTime() > end + 0.12 }) { time, pitch, loudness in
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

case "mix":
    guard arguments.count > 1 else { fail("Which file?") }
    let file = URL(filePath: arguments[1]), start = ContinuousClock.now
    try await Mixdown.write(played.form, takes: played.takes, audio: played.audio, as: SoundKind(rawValue: file.pathExtension) ?? .wav, to: file)
    print("\(Int(played.form.whole.beats)) beats in \(start.duration(to: .now).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))")

case "sounds":
    let pack = try Soundbook().open(URL(filePath: arguments[1])), folder = URL(filePath: arguments[2])
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func timed(_ sound: OwnSound) async -> (Tryout.Taste, String) {
        let start = ContinuousClock.now, taste = await Tryout.taste(sound)
        return (taste, start.duration(to: .now).formatted(.units(allowed: [.milliseconds])))
    }
    for sound in pack.sounds {
        let (taste, first) = await timed(sound), (_, turned) = await timed(sound.next { $0.dials = [.brightness: 0.3, .size: 0.4] })
        try SoundFile.write((taste.left, taste.right), to: folder.appending(path: "\(sound.name).wav"))
        print("\(sound.name): ready in \(first), after a dial in \(turned)")
    }

case "file":
    let folder = URL(filePath: arguments[2]), shelf = Shelf(folder: folder.appending(path: "Audio")), start = ContinuousClock.now
    let file = try await AudioFile.learn(URL(filePath: arguments[1]), shelf: shelf), clip = Clip(file, at: played.song.tempo)
    func short(_ number: Double) -> String { number.formatted(.number.precision(.fractionLength(0...3))) }
    print("\(file.name).\(file.kind), \(short(file.seconds)) seconds, learned in \(start.duration(to: .now).formatted(.units(allowed: [.milliseconds])))")
    print("tempo \(file.tempo.map(short) ?? "unknown"), a bar at \(file.bar.map(short) ?? "unknown"), key \(file.key ?? "unknown"), \(short(file.gain)) dB")
    print("something to hear:", file.sounding.map { "\(short($0.lowerBound)) to \(short($0.upperBound))" }.joined(separator: ", "))
    print("in the song: from \(short(clip.from)) to \(short(clip.to)) on beat \(short(clip.beat)), \(short(clip.speed(at: played.song.tempo))) times as fast, again after \(short(clip.period(at: played.song.tempo))) beats")
    var song = played
    song.keep(file)
    song.add(did: "Added a file", [.add(.vocals, Track(name: file.name, clip)), .order([SongForm.Turn(SongForm.first, times: 4)])])
    try await Mixdown.write(song.form, takes: song.takes, audio: song.audio, to: folder.appending(path: "with the song.wav"), shelf: shelf)
    try await Mixdown.write(song.form, without: Set(Lane.band), takes: song.takes, audio: song.audio, to: folder.appending(path: "alone.wav"), shelf: shelf)

case "grow":
    let folder = URL(filePath: arguments[1]), shelf = Shelf(folder: folder.appending(path: "Audio")), book = Songbook(folder: folder), tempo = played.song.tempo
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // A line of the song at another speed, as if somebody had found it somewhere.
    var line = Song()
    (line.tempo, line.tracks[.lead]) = (100, played.song.tracks[.lead])
    line.tracks[.lead]?.instrument = .strings
    let found = folder.appending(path: "Found line 100 BPM.wav")
    try SoundFile.write(SoundFile.render(Arrangement(always: line), beats: 2 * Song.beats), to: found)
    let file = try await AudioFile.learn(found, shelf: shelf)

    var sections = played
    sections.keep(file)
    sections.add(did: "Added the line", [.add(.vocals, Track(name: "Found line", Clip(file, at: tempo)))])
    sections.add(did: "Added a chorus", [
        .renameSection(SongForm.first, "Verse"), .addSection(2, name: "Chorus", like: SongForm.first), .within(2, .rest(.vocals, true)), .within(2, .rest(.tambourine, true)),
        .within(2, .write(.bass, (played.song.tracks[.bass]?.notes ?? []).map { Note(beat: $0.beat, length: $0.length / 2, pitch: $0.pitch + 12) }, from: 0, to: Song.beats)),
    ])
    sections.add(did: "Added a break", [.addSection(3, name: "Break", like: SongForm.first)] + [Lane.drums, .bass, .chords, .lead].map { .within(3, .rest($0, true)) })
    sections.add(did: "Verse, chorus, break, chorus", [.order([.init(1), .init(2, times: 2), .init(3), .init(2)])])
    sections.title = "Sections"
    try book.save(shelf.packed(sections), to: folder.appending(path: "Sections.helium"))

    var full = played
    full.title = "Everybody"
    for lane in Lane.allCases where full.song.tracks[lane] == nil {
        guard var track = played.song.tracks[lane.family] ?? played.song.tracks[.chords] else { continue }
        (track.name, track.mix.level) = ("\(track.name) \(lane.rawValue / 8 + 1)", -9)
        full.add(did: "Added \(track.name)", [.add(lane, track)])
    }
    try book.save(full, to: folder.appending(path: "Everybody.helium"))
    print(folder.path)

default:
    fail("Use: helium-lab frames | idle | speed | poses | timeline | sing | wall | sound | mix | file | grow | hear | hum | voices")
}
