import AVFAudio
import AudioToolbox
import HeliumDSP
import HeliumSong

/// The Audio Units that tracks go through. Each runs in a process of its own, so one that crashes takes nothing else with it.
@MainActor
public final class Rack {
    /// A plug-in came or went, or needs more time than before.
    var onChange: () -> Void = {}

    private let rate: Double
    private var units: [PlugIn.ID: Unit] = [:]
    private var inserts: [[PlugIn.ID]: Insert] = [:]

    private var observer: (any NSObjectProtocol)?

    init(rate: Double) {
        self.rate = rate
        observer = NotificationCenter.default.addObserver(forName: AVAudioUnitComponentManager.registrationsChangedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.found = nil
                self?.played = nil
            }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: - What there is

    private var found: [PlugIn.Model]?, played: [PlugIn.Model]?

    /// The effects that are installed on this Mac: those by others first, and in the order of the alphabet.
    public var installed: [PlugIn.Model] {
        let models = found ?? Self.find([kAudioUnitType_Effect, kAudioUnitType_MusicEffect])
        found = models
        return models
    }

    /// The instruments, in the same order.
    public var instruments: [PlugIn.Model] {
        let models = played ?? Self.find([kAudioUnitType_MusicDevice])
        played = models
        return models
    }

    private static func find(_ types: [OSType]) -> [PlugIn.Model] {
        let kinds = types.flatMap { type in
            AVAudioUnitComponentManager.shared().components(matching: AudioComponentDescription(componentType: type, componentSubType: 0, componentManufacturer: 0, componentFlags: 0, componentFlagsMask: 0))
        }
        return kinds.compactMap { component in
            let kind = component.audioComponentDescription, isApple = kind.componentManufacturer == kAudioUnitManufacturer_Apple
            guard !(isApple && hidden.contains(kind.componentSubType)) else { return nil }
            // Apple's are called AUReverb2 and the like.
            let name = isApple && component.name.hasPrefix("AU") ? String(component.name.dropFirst(2)) : component.name
            return PlugIn.Model(kind: PlugIn.Kind(type: kind.componentType, code: kind.componentSubType, maker: kind.componentManufacturer), name: name, maker: component.manufacturerName)
        }.sorted { ($0.maker == "Apple" ? 1 : 0, $0.maker.lowercased(), $0.name.lowercased()) < ($1.maker == "Apple" ? 1 : 0, $1.maker.lowercased(), $1.name.lowercased()) }
    }

    /// They do nothing that anybody would notice on a track, send its sound somewhere else, or are instruments with nothing in them.
    private static let hidden: Set<OSType> = [kAudioUnitSubType_NetSend, kAudioUnitSubType_SampleDelay, kAudioUnitSubType_RogerBeep, kAudioUnitSubType_Sampler, kAudioUnitSubType_MIDISynth]

    // MARK: - On a track

    /// What a track goes through. A plug-in that is still loading is left out, and `onChange` tells when it is there.
    func insert(for track: Track) -> Insert? {
        let here = track.plugIns.filter(\.isOn).compactMap { plugIn -> Unit? in
            let unit = unit(for: plugIn)
            unit.set(plugIn.settings)
            return unit.isReady ? unit : nil
        }
        guard !here.isEmpty else { return nil }
        let names = here.map(\.id), delay = Chain.size + here.reduce(0) { $0 + $1.delay }
        if let insert = inserts[names], insert.delay == delay { return insert }
        let chain = Chain(here.compactMap(\.audio), rate: rate), context = Unmanaged.passRetained(chain).toOpaque()
        // The audio thread calls these. Without the word, Swift would insist on the main one.
        let pointer = helium_insert_create(context) { @Sendable context, left, right, frames, beat, tempo, isPlaying in
            Unmanaged<Chain>.fromOpaque(context!).takeUnretainedValue().render(left!, right!, Int(frames), beat: beat, tempo: tempo, isPlaying: isPlaying)
        } _: { @Sendable context in
            Unmanaged<Chain>.fromOpaque(context!).release()
        }
        let insert = Insert(pointer!, delay: delay)
        // An Audio Unit can only be in one place, so a chain that has one of these is over.
        inserts = inserts.filter { Set($0.key).isDisjoint(with: names) }
        inserts[names] = insert
        return insert
    }

    private func unit(for plugIn: PlugIn) -> Unit {
        if let unit = units[plugIn.id] { return unit }
        let unit = Unit(plugIn, rate: rate) { [weak self] in self?.onChange() }
        units[plugIn.id] = unit
        return unit
    }

    /// The plug-in itself, once it has loaded.
    public func open(_ plugIn: PlugIn) async throws -> Unit {
        let unit = unit(for: plugIn)
        try await unit.load()
        return unit
    }

    /// Closes all of the plug-ins, because another song is open.
    public func empty() { (units, inserts) = ([:], [:]) }

    /// Tails of what played before are gone after this. Only for a time when nothing plays.
    func fallSilent() { for unit in units.values where unit.isReady { unit.au?.reset() } }

    // MARK: - One plug-in

    @MainActor
    public final class Unit: Identifiable {
        public let id: PlugIn.ID
        public let name: String
        public private(set) var au: AUAudioUnit?
        fileprivate private(set) var audio: Chain.Link?
        fileprivate var isReady: Bool { audio != nil }
        /// How many frames later its sound comes out.
        fileprivate private(set) var delay = 0

        private let rate: Double
        private var loading: Task<Void, any Error>?
        private var known: NSDictionary?
        private var wanted: Data?
        /// How it was before anybody turned anything, for when the first change is taken back.
        private var first: [String: Any]?
        /// How it was when somebody last looked. While it still moves, a hand is on it.
        private var seen: NSDictionary?
        private let onChange: () -> Void

        fileprivate init(_ plugIn: PlugIn, rate: Double, onChange: @escaping () -> Void) {
            (id, name, wanted, self.rate, self.onChange) = (plugIn.id, plugIn.name, plugIn.settings, rate, onChange)
            let kind = AudioComponentDescription(componentType: plugIn.kind.type, componentSubType: plugIn.kind.code, componentManufacturer: plugIn.kind.maker, componentFlags: 0, componentFlagsMask: 0)
            loading = Task { try await start(kind) }
        }

        fileprivate func load() async throws { try await loading?.value }

        private func start(_ kind: AudioComponentDescription) async throws {
            let au = try await AUAudioUnit.instantiate(with: kind, options: .loadOutOfProcess), format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
            guard au.inputBusses.count > 0, au.outputBusses.count > 0 else { throw CocoaError(.featureUnsupported) }
            try au.inputBusses[0].setFormat(format)
            try au.outputBusses[0].setFormat(format)
            au.inputBusses[0].isEnabled = true
            au.maximumFramesToRender = AUAudioFrameCount(Chain.size)
            self.au = au
            let link = Chain.Link(au)
            restore()
            try au.allocateRenderResources()
            link.isAwake = true
            audio = link
            delay = Int((au.latency * rate).rounded())
            onChange()
        }

        /// Puts it back to how it was, unless that is how it is already.
        fileprivate func set(_ settings: Data?) {
            guard settings != wanted else { return }
            wanted = settings
            restore()
        }

        private func restore() {
            guard let au else { return }
            let isNew = first == nil
            if isNew { first = au.fullState }
            let state = wanted.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
            if let state = state ?? (isNew ? nil : first) { au.fullState = state }
            known = au.fullState.map { $0 as NSDictionary }
        }

        /// Everything that can be turned.
        public var knobs: [PlugIn.Knob] { (au?.parameterTree?.allParameters ?? []).filter { $0.flags.contains(.flag_IsWritable) }.map(Self.knob) }

        private static func knob(_ parameter: AUParameter) -> PlugIn.Knob {
            let (low, high) = (Double(parameter.minValue), Double(parameter.maxValue)), choices = parameter.unit == .boolean ? ["off", "on"] : parameter.valueStrings ?? []
            return PlugIn.Knob(name: parameter.displayName, unit: parameter.unitName ?? "", value: Double(parameter.value), range: low...max(low, high), choices: choices)
        }

        public func turn(_ knob: PlugIn.Knob, to value: Double) {
            guard let parameter = au?.parameterTree?.allParameters.first(where: { $0.displayName == knob.name && $0.flags.contains(.flag_IsWritable) }) else { return }
            parameter.value = AUValue(min(max(value, knob.range.lowerBound), knob.range.upperBound))
        }

        /// How it is set now, if somebody has changed that since the last time this was asked. With `isSettled`, it has to be the
        /// same twice in a row, so that one turn of a knob is one change.
        public func changes(isSettled: Bool = false) -> Data? {
            guard let state = au?.fullState, known?.isEqual(to: state) != true else { return nil }
            defer { seen = state as NSDictionary }
            guard !isSettled || seen?.isEqual(to: state) == true, let data = try? PropertyListSerialization.data(fromPropertyList: state, format: .binary, options: 0) else { return nil }
            (known, wanted) = (state as NSDictionary, data)
            let now = Int(((au?.latency ?? 0) * rate).rounded())
            if now != delay {
                delay = now
                onChange()
            }
            return data
        }
    }
}

/// Plug-ins one after the other, on the audio thread. They work on more frames at a time than the engine does, because each
/// call goes to another process and back. The engine plays the track that much earlier, so nobody hears it.
nonisolated final class Chain: @unchecked Sendable {
    static let size = 256

    /// One plug-in, with everything it needs to be called without asking for memory.
    final class Link: @unchecked Sendable {
        fileprivate let au: AUAudioUnit
        fileprivate let render: AURenderBlock
        fileprivate let input = Stereo(), output = Stereo()
        fileprivate let place = UnsafeMutablePointer<Place>.allocate(capacity: 1)
        fileprivate let pull: AURenderPullInputBlock
        var isAwake = false

        init(_ au: AUAudioUnit) {
            (self.au, render) = (au, au.renderBlock)
            place.initialize(to: Place())
            let (input, place) = (input, place)
            pull = { _, _, frames, _, list in
                input.hand(to: list, frames: Int(frames))
                return noErr
            }
            au.musicalContextBlock = { tempo, beats, unit, beat, toNextBeat, bar in
                let now = place.pointee
                tempo?.pointee = now.tempo * 60
                beats?.pointee = Song.beatsPerBar
                unit?.pointee = 4
                beat?.pointee = now.beat
                toNextBeat?.pointee = Int((now.beat.rounded(.up) - now.beat) / max(now.tempo, 0.1) * now.rate)
                bar?.pointee = (now.beat / Song.beatsPerBar).rounded(.down) * Song.beatsPerBar
                return true
            }
            au.transportStateBlock = { flags, sample, _, _ in
                flags?.pointee = place.pointee.isPlaying ? .moving : []
                sample?.pointee = place.pointee.sample
                return true
            }
        }

        deinit {
            au.musicalContextBlock = nil
            au.transportStateBlock = nil
            au.deallocateRenderResources()
            place.deallocate()
        }
    }

    fileprivate struct Place { var beat = 0.0, tempo = 2.0, rate = 48_000.0, sample = 0.0, isPlaying = false }

    /// Two channels of `size` samples, and the list that Core Audio wants to have of them.
    fileprivate final class Stereo {
        let left = UnsafeMutablePointer<Float>.allocate(capacity: Chain.size), right = UnsafeMutablePointer<Float>.allocate(capacity: Chain.size)
        let list = AudioBufferList.allocate(maximumBuffers: 2)

        init() {
            left.initialize(repeating: 0, count: Chain.size)
            right.initialize(repeating: 0, count: Chain.size)
        }

        deinit {
            left.deallocate()
            right.deallocate()
            free(list.unsafeMutablePointer)
        }

        func reset() -> UnsafeMutablePointer<AudioBufferList> {
            for index in 0..<2 {
                list[index] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(Chain.size * MemoryLayout<Float>.size), mData: index == 0 ? left : right)
            }
            return list.unsafeMutablePointer
        }

        /// A plug-in may bring its own memory, or want to be shown where the samples are.
        func hand(to other: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
            let other = UnsafeMutableAudioBufferListPointer(other), bytes = frames * MemoryLayout<Float>.size
            for index in 0..<min(other.count, 2) {
                let channel = index == 0 ? left : right
                if let data = other[index].mData { memcpy(data, channel, bytes) } else { other[index].mData = UnsafeMutableRawPointer(channel) }
                other[index].mDataByteSize = UInt32(bytes)
            }
        }
    }

    private let links: [Link]
    private let rate: Double
    private let waiting = Stereo(), done = Stereo()
    private var filled = 0, sample = 0.0, next = 0.0

    init(_ links: [Link], rate: Double) { (self.links, self.rate) = (links, rate) }

    func render(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int, beat: Double, tempo: Double, isPlaying: Bool) {
        if isPlaying {
            // After a jump, what waits here belongs to another place in the song.
            if abs(beat - next) > 0.001 {
                filled = 0
                memset(done.left, 0, Self.size * MemoryLayout<Float>.size)
                memset(done.right, 0, Self.size * MemoryLayout<Float>.size)
            }
            next = beat + Double(frames) * tempo / rate
        }
        for frame in 0..<frames {
            (waiting.left[filled], waiting.right[filled]) = (left[frame], right[frame])
            (left[frame], right[frame]) = (done.left[filled], done.right[filled])
            filled += 1
            if filled == Self.size {
                filled = 0
                let first = beat - Double(Self.size - 1 - frame) * tempo / rate
                process(Place(beat: first, tempo: tempo, rate: rate, sample: sample, isPlaying: isPlaying))
                sample += Double(Self.size)
            }
        }
    }

    private func process(_ place: Place) {
        let bytes = Self.size * MemoryLayout<Float>.size
        memcpy(done.left, waiting.left, bytes)
        memcpy(done.right, waiting.right, bytes)
        for link in links where link.isAwake {
            memcpy(link.input.left, done.left, bytes)
            memcpy(link.input.right, done.right, bytes)
            link.place.pointee = place
            var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
            time.mSampleTime = place.sample
            time.mFlags = .sampleTimeValid
            // One that fails is left out, and the track goes on without it.
            guard link.render(&flags, &time, AUAudioFrameCount(Self.size), 0, link.output.reset(), link.pull) == noErr else { continue }
            for index in 0..<2 { if let data = link.output.list[index].mData { memcpy(index == 0 ? done.left : done.right, data, bytes) } }
        }
    }
}
