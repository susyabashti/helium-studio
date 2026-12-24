// What Swift hands to the shaders of the looks beside the ring. `HeliumStageTypes.h` includes this file.

#ifndef HELIUM_LOOKS_H
#define HELIUM_LOOKS_H

#include <simd/simd.h>

enum {
    LookBufferUniforms,
    LookBufferLines,
    LookBufferPath,
    LookBufferInstances,
};

/// One line of light, for a melody or a voice. Its points are a row in the path buffer.
typedef struct {
    simd_float3 color;
    float phase;                            // where in the loop the song is, from 0 to 1
    float strength;
    float width;
    float row;
    float place;                            // where the look puts it
} LookLine;

// MARK: - Bloom

enum { BloomRings = 58, BloomRound = 330 };             // the points of the flower, for each of its two layers
enum { BloomFieldRings = 24, BloomFieldRound = 132 };   // and those beyond the petals
enum { BloomThreadLength = 2600 };
enum { BloomKickCount = 10, BloomStabCount = 16, BloomSparkCount = 40 };

/// The shape a chord gives to the petals.
typedef struct {
    float petals, twist, width, turn;
    float weave;                            // how many times the finer pattern goes round
} BloomShape;

typedef struct {
    simd_float4x4 viewProjection;
    simd_float3 color[4];                   // of the new shape above and below, and of the old one
    BloomShape shape, old;
    float front;                            // how far out the new shape has grown
    float fold, open, thin;                 // folded up just before a chord, and thinned out to rays around somebody's words
    float voice, time;
    float heart, tips;                      // where the petals begin and end
    float lens;                             // pixels for one unit at a distance of one unit
    float focus, blur;                      // where it is sharp, and how fast it gets soft away from there
    float roll, fieldRoll, fieldLight;      // how far the points have drifted out
    float light, core;
    float glint, glintLight, glintTime;
    float head, think;                      // where the light of the agent is, and how bright
    simd_float4 kicks[BloomKickCount];      // how far out, how strong in the flower, and beyond it
    simd_float4 stabs[BloomStabCount];
    simd_float4 sparks[BloomSparkCount];    // how far out, at which angle, how bright
    int kickCount, stabCount, sparkCount;
} BloomUniforms;

#endif
