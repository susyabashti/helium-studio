// The sound engine, as a C interface so Swift can call it without C++ interop.
//
// One thread controls the engine (the app's main thread) and one thread renders (the audio thread).
// The two only meet through atomics, so rendering never waits.

#ifndef HELIUM_DSP_H
#define HELIUM_DSP_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define HELIUM_LANE_COUNT 7
#define HELIUM_LOOP_BEATS 16

// The order matches `Lane` in HeliumSong, outermost ring first.
typedef enum {
    HeliumLaneDrums, HeliumLaneBass, HeliumLaneChords, HeliumLanePiano,
    HeliumLaneTambourine, HeliumLaneArpeggiator, HeliumLaneLead,
} HeliumLane;

typedef enum {
    HeliumVoiceKit, HeliumVoiceTambourine, HeliumVoiceShaker, HeliumVoiceBass, HeliumVoiceSynth,
    HeliumVoiceOrgan, HeliumVoicePiano, HeliumVoiceBell, HeliumVoiceLead,
} HeliumVoice;

// The order matches `Drum` in HeliumSong.
typedef enum {
    HeliumDrumNone, HeliumDrumKick, HeliumDrumClap, HeliumDrumOpenHat, HeliumDrumSnare,
    HeliumDrumHat, HeliumDrumRim, HeliumDrumTom, HeliumDrumCowbell, HeliumDrumCrash,
} HeliumDrum;

// The order matches `Effect` in HeliumSong. Each has an amount from 0 to 1.
typedef enum {
    HeliumEffectReverb, HeliumEffectEcho, HeliumEffectChorus, HeliumEffectPhaser, HeliumEffectRotary,
    HeliumEffectTremolo, HeliumEffectDrive, HeliumEffectLowpass, HeliumEffectHighpass, HeliumEffectPump,
} HeliumEffect;

#define HELIUM_EFFECT_COUNT 10

typedef struct {
    double beat;       // from the start of the loop
    double length;     // in beats
    float pitch;       // MIDI note number
    float velocity;    // 0 to 1
    int32_t drum;      // a HeliumDrum, for the kit only
} HeliumNote;

// An instrument: one of the voices, and how it is set up. Times are in seconds.
typedef struct {
    int32_t voice;
    float gain;
    float attack, decay, sustain, release;     // `sustain` is a share of the peak
    float tone;                                // moves the filter; 1 is where the voice was made
    float resonance;
    float sweep;                               // how long the filter takes to move
    float spread;                              // detuning; 1 is what the voice was made with
    float weight;                              // how much there is at the very bottom
    float ratio, depth, ring;                  // bells: the pitch and strength of what bends them, and how long they sound at least
} HeliumPatch;

// Notes that repeat every loop between two moments of the song.
typedef struct {
    int32_t lane;
    HeliumPatch patch;
    float brightness;                          // -1 to 1
    float level;                               // 1 is as it was made
    float pan;                                 // -1 left to 1 right
    float effects[HELIUM_EFFECT_COUNT];
    double from;                               // in beats since the song started, included
    double to;                                 // not included
    const HeliumNote *notes;
    int32_t noteCount;
} HeliumPart;

// From a moment on, the song goes this fast.
typedef struct {
    double from;
    double beatsPerSecond;
} HeliumPace;

// Where the song was when a buffer started, and when that buffer reaches the output.
typedef struct {
    double beat;
    double beatsPerSecond;
    uint64_t hostTime;
    bool playing;
} HeliumClock;

typedef struct HeliumEngine HeliumEngine;

HeliumEngine *helium_engine_create(double sampleRate);
void helium_engine_destroy(HeliumEngine *engine);

// Control thread. `set_song` copies what it is given.
void helium_engine_set_song(HeliumEngine *engine, const HeliumPart *parts, int32_t partCount, const HeliumPace *paces, int32_t paceCount);
void helium_engine_play(HeliumEngine *engine);
void helium_engine_pause(HeliumEngine *engine);
void helium_engine_seek(HeliumEngine *engine, double beat);
void helium_engine_set_level(HeliumEngine *engine, int32_t lane, float level);
void helium_engine_set_volume(HeliumEngine *engine, float volume);
void helium_engine_set_away(HeliumEngine *engine, float away);      // 0 is here, 1 is in the next room

// Any thread.
HeliumClock helium_engine_clock(const HeliumEngine *engine);
bool helium_engine_is_silent(const HeliumEngine *engine);

// Audio thread. `hostTime` is when the first frame reaches the output.
void helium_engine_render(HeliumEngine *engine, float *left, float *right, int32_t frames, uint64_t hostTime);

#ifdef __cplusplus
}
#endif

#endif
