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

// A lane is one track. They have the numbers of `Lane` in HeliumSong.
#define HELIUM_LANE_COUNT 24
// The usual loop. A part that says nothing about its period goes round like this.
#define HELIUM_LOOP_BEATS 16

typedef enum {
    HeliumVoiceKit, HeliumVoiceTambourine, HeliumVoiceShaker, HeliumVoiceBass, HeliumVoiceSynth,
    HeliumVoiceOrgan, HeliumVoicePiano, HeliumVoiceBell, HeliumVoiceLead,
    HeliumVoiceTones, HeliumVoiceToneKit,      // these two play what somebody recorded, see HeliumTone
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

// One note of an instrument, or one of its drums, as somebody recorded it at HELIUM_TONE_RATE.
#define HELIUM_TONE_RATE 48000

typedef struct {
    const float *left, *right;                 // the same twice if there is only one side
    int32_t frames;
    float pitch;                               // the MIDI note number that was played, with cents
    int32_t top;                               // the highest note that it is good for. In a kit, the HeliumDrum that it is
    int32_t loopStart, loopEnd;                // a note that is held goes round between these. Both are 0 if it dies away by itself
} HeliumTone;

// All tones of one instrument, lowest first. `release` is called once, on the control thread, when nothing can play them any more, and
// then what they point to can go.
typedef struct HeliumBank HeliumBank;
typedef void (*HeliumBankRelease)(void *context);

// A recording that is ready to play, at the speed the song has.
typedef struct HeliumSound HeliumSound;

// Something made by others that a track goes through, such as an Audio Unit. `render` changes the samples in place, on
// the audio thread. `beat` is the one of the first frame that goes in. `release` is called once, on the control thread, when
// nothing can call `render` any more.
typedef struct HeliumInsert HeliumInsert;
typedef void (*HeliumInsertRender)(void *context, float *left, float *right, int32_t frames, double beat, double beatsPerSecond, bool isPlaying);
typedef void (*HeliumInsertRelease)(void *context);

// Notes that come again and again between two moments of the song.
typedef struct {
    int32_t lane;
    HeliumPatch patch;
    const HeliumBank *bank;                    // what the two voices with tones play, or null
    float brightness;                          // -1 to 1
    float level;                               // 1 is as it was made
    float pan;                                 // -1 left to 1 right
    float effects[HELIUM_EFFECT_COUNT];
    double from;                               // in beats since the song started, included
    double to;                                 // not included
    double origin;                             // the notes are counted from this beat on
    double period;                             // and after so many beats they come again
    const HeliumNote *notes;
    int32_t noteCount;
    const HeliumSound *sound;                  // plays along with the notes, or null
    double soundBeats;                         // how long it is
    double soundStart;                         // at this beat of the song, `soundPassed` beats of it are over
    double soundPassed;                        // below 0 there is a pause before it begins
    double soundPeriod;                        // after so many beats it is back there. 0 if it never is
    const HeliumInsert *insert;                // or null
    int32_t ahead;                             // how many frames the insert is behind, so the track plays that much earlier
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
void helium_engine_set_trim(HeliumEngine *engine, float trim);      // how far the mix is turned down before the limiter; 1 is not at all
void helium_engine_set_bare(HeliumEngine *engine);                  // for listening only, before it plays: leaves out the limiter

// Any thread.
HeliumClock helium_engine_clock(const HeliumEngine *engine);
bool helium_engine_is_silent(const HeliumEngine *engine);

// Audio thread. `hostTime` is when the first frame reaches the output.
void helium_engine_render(HeliumEngine *engine, float *left, float *right, int32_t frames, uint64_t hostTime);

// Any thread. A song keeps the banks, sounds and inserts it was given, so these only let go of them. Making one can take a moment.
HeliumBank *helium_bank_create(const HeliumTone *tones, int32_t count, void *context, HeliumBankRelease release);
void helium_bank_destroy(HeliumBank *bank);
HeliumSound *helium_sound_create(const float *left, const float *right, int32_t frames);
void helium_sound_destroy(HeliumSound *sound);
int32_t helium_sound_length(const HeliumSound *sound);
void helium_sound_read(const HeliumSound *sound, float *left, float *right);
HeliumInsert *helium_insert_create(void *context, HeliumInsertRender render, HeliumInsertRelease release);
void helium_insert_destroy(HeliumInsert *insert);

// A voice that was recorded, and what it is turned into.
typedef struct {
    const float *samples;
    int32_t count;
    double rate;                               // of the samples, and of the sound that is made from them
    double lead;                               // seconds before the singer comes in
    double seconds;                            // how long the loop took back then
    const float *pitches;                      // what was sung every hundredth of a second, as MIDI note numbers. 0 is silence, or noise
    int32_t pitchCount;
} HeliumTake;

// One of the people who sing it.
typedef struct {
    const float *pitches;                      // as many as in the take, or null to leave them as they are
    float size;                                // of the throat; 1 is the one that was recorded
    float gain, pan;
    float delay;                               // in seconds
} HeliumSinger;

// What a vocoder plays from one beat of the loop to another. Without any pitches it whispers.
typedef struct {
    double from, to;                           // in seconds of the new loop
    float pitches[8];
    int32_t count;
} HeliumChord;

typedef struct {
    double start;                              // where in the loop the singer came in, 0 to 1
    double seconds;                            // how long the loop takes now
    const HeliumSinger *singers;
    int32_t singerCount;
    const HeliumChord *chords;                 // null if there is no vocoder
    int32_t chordCount;
} HeliumArrangement;

HeliumSound *helium_sing(const HeliumTake *take, const HeliumArrangement *arrangement);

// What makes any other sound as loud as a voice that was sung this way.
float helium_sound_gain(const float *left, const float *right, int32_t frames, double sampleRate);

// MARK: Sounds that are made from nothing

#define HELIUM_STEP 32                         // whatever moves in a design has a value for every so many frames, at HELIUM_TONE_RATE
#define HELIUM_DESIGN_LAYERS 12
#define HELIUM_DESIGN_PLAYERS 16
#define HELIUM_DESIGN_PARTIALS 64

typedef enum {
    HeliumSourceWave,                          // a wave with these harmonics
    HeliumSourceSaw, HeliumSourceSquare,
    HeliumSourcePulse,                         // a square whose upper half can be narrower than the lower one
    HeliumSourceNoise,
    HeliumSourceString,                        // plucked, or struck
    HeliumSourceBody,                          // something hard that rings: each partial has its own pitch and dies away by itself
    HeliumSourceTones,                         // what somebody recorded
} HeliumSource;

typedef enum { HeliumFilterNone, HeliumFilterLow, HeliumFilterSteep, HeliumFilterHigh, HeliumFilterBand, HeliumFilterNotch } HeliumFilter;

// How something moves while a note sounds: a value for each step, and the last one from then on. Null if there is none.
typedef struct { const float *values; int32_t count; } HeliumMotion;

// A place in the spectrum that is louder than its surroundings, or quieter.
typedef struct { float hertz, decibels, width; } HeliumPeak;

// One of the sounds that together are a design. All of them play at the same time.
typedef struct {
    int32_t source;
    float partials[3 * HELIUM_DESIGN_PARTIALS]; // a wave: how strong each harmonic is. A body: how high, how strong and how many seconds, for each
    int32_t partialCount;
    float colour;                              // of noise: 0 is white, 1 is pink, 2 is a rumble. Of a string: how bright it is, 0 to 1
    float ring;                                // seconds until a string has died away
    const HeliumTone *tones; int32_t toneCount; // lowest first
    float shift;                               // in semitones, away from the note
    float hertz;                               // above 0, it sounds at this pitch whatever the note is
    int32_t players;
    float detune;                              // in cents: how far apart the players are
    float loose;                               // 0 to 1: how little they play like one machine
    float width;                               // 0 to 1: how far apart they sit
    float pan;                                 // -1 to 1
    float gain;
    HeliumMotion pitch;                        // in semitones
    HeliumMotion level;                        // 0 to 1
    HeliumMotion bend; float ratio;            // how far a sine at `ratio` times the pitch bends the wave, in turns
    HeliumMotion narrow;                       // how wide the upper half of a pulse is, 0 to 1
    HeliumMotion drive;                        // 0 to 1
    int32_t filter;
    HeliumMotion cutoff;                       // in hertz, at middle C
    HeliumMotion resonance;                    // 0 to 1
    float follow;                              // how far the cutoff goes along with the note, 0 to 1
    float vibrato, vibratoRate, vibratoDelay;  // in semitones, times a second, and seconds until it is all there
    HeliumPeak peaks[8]; int32_t peakCount;
} HeliumLayer;

// What all of them go through together.
typedef struct {
    float drive, crush, squeeze, chorus, width; // 0 to 1, and a width of 1 is as it was made
    float lows, mids, highs;                   // in decibels
    float echo, echoTime;                      // 0 to 1, and in seconds
    float space, spaceTime, spaceTone;         // how much of a room, how many seconds it rings, and from 0, dark, to 1, bright
    HeliumMotion lowpass, highpass;            // in hertz
} HeliumFinish;

typedef struct HeliumDesign HeliumDesign;

// Any thread. A design can be played on several threads at once. The motions and tones have to stay as long as it does.
HeliumDesign *helium_design_create(const HeliumLayer *layers, int32_t count, const HeliumFinish *finish);
void helium_design_destroy(HeliumDesign *design);
// The first `frames` of a note at HELIUM_TONE_RATE. The same note always sounds the same.
void helium_design_play(const HeliumDesign *design, float pitch, int32_t frames, float *left, float *right);
// Finds two places between `first` and `last` that are alike, and melts one into the other, so that a note can go round between them.
void helium_design_loop(float *left, float *right, int32_t first, int32_t last, int32_t *start, int32_t *end);

#define HELIUM_SILENCE (-100.0f)
#define HELIUM_BANDS 18                        // half an octave each, from 45 Hz up
#define HELIUM_MOMENTS 20                      // in a second

// What music sounds like, in numbers.
typedef struct {
    float loudness;                            // in LUFS, or HELIUM_SILENCE
    float brightness;                          // in decibels: how much changes from one sample to the next, against how much there is
    float punch;                               // in decibels: how far the hits stand out of the rest
    float width;                               // how much of it differs between left and right, 0 to 1
} HeliumImpression;

// Any thread. `levels` gets the power in each band as the ear takes it, moment by moment, or is null.
HeliumImpression helium_listen(const float *left, const float *right, int32_t frames, double sampleRate, float *levels);

#ifdef __cplusplus
}
#endif

#endif
