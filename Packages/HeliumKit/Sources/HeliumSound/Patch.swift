import Foundation
import HeliumDSP
import HeliumSong

extension HeliumPart {
    /// Without its notes, which are somewhere else.
    init(_ part: Arrangement.Part) {
        let track = part.track
        self.init()
        lane = Int32(part.lane.rawValue)
        patch = HeliumPatch(track)
        brightness = Float(track.timbre.brightness)
        level = track.mix.isMuted ? 0 : Float(pow(10, track.mix.level / 20))
        pan = Float(track.mix.pan)
        withUnsafeMutableBytes(of: &effects) { bytes in
            for (slot, effect) in zip(bytes.bindMemory(to: Float.self).indices, Effect.allCases) {
                bytes.bindMemory(to: Float.self)[slot] = Float(track.amount(of: effect))
            }
        }
        from = part.from
        to = part.to
        noteCount = Int32(track.notes.count)
    }
}

extension HeliumPatch {
    init(_ track: Track) {
        self.init(track.instrument, track.timbre)
        guard let sound = track.sound, sound.kind != .kit, let design = sound.played.first?.design else { return }
        if track.timbre.release == nil { release = Float(design.fade) }
        if sound.kind == .hit { ring = Float(design.lasts ?? 16) }
    }

    init(_ instrument: Instrument, _ timbre: Timbre = Timbre()) {
        self.init(instrument)
        if let attack = timbre.attack { self.attack = Float(max(attack, 0.001)) }
        if let release = timbre.release { self.release = Float(max(release, 0.005)) }
    }

    /// How each instrument is set up. The voices themselves are in Voices.hpp.
    private init(_ instrument: Instrument) {
        switch instrument {
        case .discoKit: self.init(HeliumVoiceKit)
        case .eightOhEightKit: self.init(HeliumVoiceKit, tone: 1.15, weight: 4.5)
        case .acousticKit: self.init(HeliumVoiceToneKit, gain: 1)
        case .tambourine: self.init(HeliumVoiceTambourine)
        case .shaker: self.init(HeliumVoiceShaker)

        case .analogBass: self.init(HeliumVoiceBass, attack: 0.004, decay: 0.16, sustain: 0.667, release: 0.022, resonance: 1.995, sweep: 0.07)
        case .subBass: self.init(HeliumVoiceBass, gain: 1.1, attack: 0.006, decay: 0.3, sustain: 0.85, release: 0.07, tone: 0.3, resonance: 0.8, sweep: 0.05, spread: 0.55, weight: 1.6)
        case .acidBass: self.init(HeliumVoiceBass, gain: 0.8, attack: 0.003, decay: 0.2, sustain: 0.6, release: 0.03, tone: 1.5, resonance: 6.5, sweep: 0.11, weight: 0.35)

        case .polySynth: self.init(HeliumVoiceSynth, attack: 0.025, decay: 0.4, sustain: 0.75, release: 0.10, resonance: 1.109, sweep: 1.4)
        case .warmPad: self.init(HeliumVoiceSynth, gain: 1.1, attack: 0.45, decay: 1.2, sustain: 0.9, release: 0.70, tone: 0.32, resonance: 0.8, sweep: 2.5, spread: 1.3)
        case .strings: self.init(HeliumVoiceSynth, attack: 0.16, decay: 1.0, sustain: 0.9, release: 0.32, tone: 1.05, resonance: 0.6, sweep: 0.8, spread: 1.15)
        case .brass: self.init(HeliumVoiceSynth, gain: 1.15, attack: 0.035, decay: 0.25, sustain: 0.7, release: 0.08, tone: 1.2, resonance: 1.0, sweep: 0.14, spread: 0.6)
        case .superSaw: self.init(HeliumVoiceSynth, attack: 0.008, decay: 0.6, sustain: 0.85, release: 0.16, tone: 2.6, resonance: 0.8, sweep: 0.3, spread: 1.9)
        case .organ: self.init(HeliumVoiceOrgan, gain: 0.562, attack: 0.008, decay: 0.2, sustain: 0.872, release: 0.03)

        case .housePiano: self.init(HeliumVoicePiano, attack: 0.002, decay: 0.19, sustain: 0.248, release: 0.05)
        case .electricPiano: self.init(HeliumVoiceBell, attack: 0.003, decay: 1.1, sustain: 0.05, release: 0.09, sweep: 0.35, ratio: 1, depth: 1.3)
        case .glassPluck: self.init(HeliumVoiceBell, attack: 0.002, decay: 0.085, sustain: 0, release: 0.03, sweep: 0.06, ratio: 3.004, depth: 1.9, ring: 0.3)
        case .marimba: self.init(HeliumVoiceBell, gain: 1.4, attack: 0.001, decay: 0.16, sustain: 0, release: 0.05, sweep: 0.018, ratio: 3.93, depth: 1.45, ring: 0.6)
        case .bell: self.init(HeliumVoiceBell, gain: 0.75, attack: 0.001, decay: 0.75, sustain: 0, release: 0.3, sweep: 0.5, ratio: 3.51, depth: 1.4, ring: 2.4)

        // Recorded, so there is only how loud they are and how they start and stop. See Tones.swift.
        case .bassGuitar: self.init(HeliumVoiceTones, gain: 1.25, attack: 0.001, release: 0.06)
        case .piano: self.init(HeliumVoiceTones, gain: 0.84, attack: 0.001, release: 0.12)
        case .acousticGuitar, .electricGuitar: self.init(HeliumVoiceTones, gain: 0.72, attack: 0.001, release: 0.14)
        case .rockGuitar: self.init(HeliumVoiceTones, gain: 0.39, attack: 0.001, release: 0.07)
        case .stringOrchestra: self.init(HeliumVoiceTones, gain: 0.52, attack: 0.06, release: 0.3)
        case .choir: self.init(HeliumVoiceTones, gain: 0.57, attack: 0.05, release: 0.35)
        case .violin: self.init(HeliumVoiceTones, gain: 0.45, attack: 0.03, release: 0.12)
        case .trumpet: self.init(HeliumVoiceTones, gain: 0.69, attack: 0.012, release: 0.09)
        case .saxophone: self.init(HeliumVoiceTones, gain: 0.61, attack: 0.012, release: 0.09)
        case .flute: self.init(HeliumVoiceTones, gain: 0.55, attack: 0.012, release: 0.09)

        // Made before, so the same goes for these. See Baking.swift.
        case .own: self.init(HeliumVoiceTones, attack: 0.001, release: 0.15)
        case .ownKit: self.init(HeliumVoiceToneKit)

        case .softLead: self.init(HeliumVoiceLead, attack: 0.014, release: 0.035, resonance: 1.175)
        case .brightLead: self.init(HeliumVoiceLead, gain: 0.8, attack: 0.008, release: 0.03, tone: 2.4, resonance: 1.3, spread: 2.4)
        case .vocals, .audio: self.init(HeliumVoiceLead)                      // they have no notes of their own
        }
    }

    private init(
        _ voice: HeliumVoice, gain: Float = 1, attack: Float = 0.002, decay: Float = 0.2, sustain: Float = 1, release: Float = 0.05,
        tone: Float = 1, resonance: Float = 1, sweep: Float = 0.1, spread: Float = 1, weight: Float = 1, ratio: Float = 1, depth: Float = 1, ring: Float = 0
    ) {
        self.init(
            voice: Int32(voice.rawValue), gain: gain, attack: attack, decay: decay, sustain: sustain, release: release, tone: tone,
            resonance: resonance, sweep: sweep, spread: spread, weight: weight, ratio: ratio, depth: depth, ring: ring
        )
    }
}
