// What Swift hands to the shaders of the sheet, which is the whole song laid out from left to right. `HeliumStageTypes.h` includes this file.

#ifndef HELIUM_SHEET_H
#define HELIUM_SHEET_H

#include <simd/simd.h>

enum {
    SheetBufferUniforms,
    SheetBufferLanes,
    SheetBufferInstances,
    SheetBufferLight,
};

/// How many places for each beat the light of a lane has.
enum { SheetLightRate = 16 };

/// Lengths are in pixels, and times in beats.
typedef struct {
    simd_float2 size;                       // of the picture
    float left, right;                      // where the lanes begin and end
    float start, beat;                      // the beat at the left end, and how long one is
    float scale;                            // pixels in one point
    float needle;                           // which beat plays
    float since;                            // for how long it has played without a jump
    float round, length;                    // what goes round and round, and how long it is. 0 if nothing does
    float seconds;                          // in one beat
    float live;                             // 0 paused, 1 playing
    float rest;                             // how bright a note is when it isn't playing
    float time;                             // in seconds
} SheetUniforms;

typedef struct {
    simd_float3 color;
    float middle, height;                   // where it is, from the top
    float light;                            // how much there is to see of it
    float squeeze;                          // how much smaller its notes are while another lane is open
    float open;                             // 1 when every pitch has a row of its own
    float center, row;                      // the row in the middle then, and how high one is
    float cool, hot;                        // how its glass glows after the needle
    float turning;                          // a speaker that turns
    float glow;                             // light that shows where somebody works
    int count;                              // places with light
} SheetLane;

/// A strip of glass, which is one block.
typedef struct {
    float from, to;
    float light;
    float edge;                             // how white its outline is
    float glow;
    int lane;
    int isDark;                             // nobody has lit it yet
} SheetPane;

enum {
    SheetNoteTube,                          // one note
    SheetNoteLine,                          // a piece of a melody, which makes way for its notes when the lane opens
    SheetNoteHidden,                        // a note of that melody
    SheetNoteBand,                          // a moment of a sound file, as high as it is loud
};

typedef struct {
    float from, to;                         // in beats
    float height, end;                      // how high above the middle, in lanes, where it begins and where it ends
    float row, last;                        // the same in rows, for an open lane
    float radius, tail;                     // how thick, for a picture that is one high. A band has its loudness here, and a single note
                                            // has how hard it is struck in the place of the second one
    float cool, hot, flash;
    float light;
    float strike;                           // the beat on which it is struck
    float limit;                            // where its block ends
    float gap;                              // how many beats later the next one usually follows
    int kind;
} SheetNote;

#endif
