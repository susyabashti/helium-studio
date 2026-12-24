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
    HeliumVoiceKit, HeliumVoiceSynth, HeliumVoiceOrgan, HeliumVoiceBass,
    HeliumVoicePiano, HeliumVoiceTambourine, HeliumVoiceArpeggiator, HeliumVoiceLead,
} HeliumVoice;

typedef enum { HeliumDrumNone, HeliumDrumKick, HeliumDrumClap, HeliumDrumHat } HeliumDrum;

typedef struct {
    double beat;       // from the start of the loop
    double length;     // in beats
    float pitch;       // MIDI note number
    float velocity;    // 0 to 1
    int32_t drum;      // a HeliumDrum, for the kit only
} HeliumNote;

// Notes that repeat every loop between two moments of the song.
typedef struct {
    int32_t lane;
    int32_t voice;
    double from;       // in beats since the song started, included
    double to;         // not included
    const HeliumNote *notes;
    int32_t noteCount;
} HeliumPart;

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

// Control thread. `set_parts` copies what it is given.
void helium_engine_set_parts(HeliumEngine *engine, const HeliumPart *parts, int32_t count);
void helium_engine_play(HeliumEngine *engine);
void helium_engine_pause(HeliumEngine *engine);
void helium_engine_seek(HeliumEngine *engine, double beat);
void helium_engine_set_tempo(HeliumEngine *engine, double beatsPerMinute);
void helium_engine_set_level(HeliumEngine *engine, int32_t lane, float level);
void helium_engine_set_volume(HeliumEngine *engine, float volume);

// Any thread.
HeliumClock helium_engine_clock(const HeliumEngine *engine);
bool helium_engine_is_silent(const HeliumEngine *engine);

// Audio thread. `hostTime` is when the first frame reaches the output.
void helium_engine_render(HeliumEngine *engine, float *left, float *right, int32_t frames, uint64_t hostTime);

#ifdef __cplusplus
}
#endif

#endif
