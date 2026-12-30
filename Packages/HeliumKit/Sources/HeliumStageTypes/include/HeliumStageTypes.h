// What Swift hands to the shaders. Both sides include this file, so the layouts can't drift apart.

#ifndef HELIUM_STAGE_TYPES_H
#define HELIUM_STAGE_TYPES_H

#include <simd/simd.h>

/// The radius the curve is measured along.
#define STAGE_RADIUS 0.8f

/// The light map holds how bright each lane is at each angle, one row per lane, the outermost first.
enum { StageLightWidth = 384, StageLightRows = 24 };

/// Samples in a drawn line, once round the loop.
enum { StagePathLength = 1024 };

enum { StageRippleCount = 5 };

enum {
    StageBufferUniforms,
    StageBufferMesh,
    StageBufferInstances,
    StageBufferLight,
    StageBufferPath,
    StageBufferPost = StageBufferUniforms,
};

typedef struct {
    simd_float4x4 viewProjection;
    simd_float3x3 ring;
    simd_float3 eye;
    simd_float3 lift;
    simd_float3 rippleColor;
    simd_float4 ripples[StageRippleCount];  // radius, strength, width
    simd_float2 fog;                        // where depth starts to dim, and how fast
    float unroll;                           // 0 is a ring, 1 is a straight timeline
    float length;
    float mirrored;                         // 1 while drawing the reflection
    float wet;                              // how much the floor reflects
    float thickness;
    float stout;                            // how much thicker a tube is drawn, because one with few sides looks thinner than a round one
    float sheen;
    float time;
    float needle;                           // where along the curve the needle is
    float loop;                             // seconds in one turn
    float rest;                             // how bright a note is when it isn't playing
    float live;                             // 0 paused, 1 playing
    float pointScale;
    float soft;                             // how far the light of the glass takes to end at its outline, seen from a distance of 1
} StageUniforms;

/// One strip of glass.
typedef struct {
    float offset, height, halfHeight, alpha;
    float lane;                             // its row in the light map; those next to it light it too
} StageGlass;

typedef struct {
    simd_float3 color;
    float position, halfLength;             // along the curve, in turns
    float offset, height, row;              // across it, above the floor, up the strip
    float radius;
    float flash;                            // how hard it was just struck
    float written;                          // seconds since it was written; negative for a take being written over
    float spin;                             // seconds since it became an organ, or -1
    float cool, hot;                        // how it glows after the needle, and how white it gets under it
    float strength;
    float late;                             // how far its own needle is from the one there is now, in turns
} StageNote;

/// One line of light, for a melody or a voice.
typedef struct {
    simd_float3 color;
    float offset, height, radius, gain;
    float phase;
    float row;                              // its row in the path buffer
    float sideways;                         // 0 if the path rises like pitch, 1 if it swings in and out of the ring
} StageLine;

/// A point of a line.
typedef struct {
    float height, light, width, heat;
} StagePathPoint;

typedef struct {
    simd_float3 position;
    simd_float3 color;
    float size;
} StageSpark;

/// The needle of the timeline: an upright line with a dot on top, in pixels.
typedef struct {
    float x, top, bottom;
    float width;
    float light;                            // 0 while there is none
} StageNeedle;

/// While one look gives way to another, two pictures lie on top of each other.
enum { StageLayerCount = 2 };

/// How the picture of one look becomes light on the display.
typedef struct {
    float share;                            // how much of it there is to see
    float exposure;
    float bloom;
    float bleach;                           // how far very hot light goes toward white
} StageLayer;

typedef struct {
    simd_float3x3 toPicture;                // from a point of the view to a point of the picture, both from 0 to 1
    simd_float2 texel;
    simd_float2 weights;
    StageLayer layers[StageLayerCount];
    float headroom;                         // how much brighter than white the display can go
    float seed;
    float feather;                          // how much of the picture fades out toward its edges
    float room;                             // how much of the room around it there is to see
    float aspect;                           // how wide the view is for its height
    simd_float2 middle;                     // where the middle of the picture is in the view
    float height;                           // how high the picture is there, 1 if it is as high as the view
    StageNeedle needle;
} StagePost;

// MARK: - From a look to the timeline

/// The looks that become the timeline in a way of their own.
enum { PassageOrb, PassageAurora, PassageBloom, PassagePixel, PassageCell, PassageDream };
enum { PassageLaneCount = 24, PassageCellCount = 4 };

/// How far a look has become the timeline, for the last step of a picture. The first picture is the look, and the second the timeline.
/// Places are points from the top left, and sizes are half of the width and the height.
typedef struct {
    int look;
    float way;                              // 0 is the look, and 1 the timeline
    float pixel;                            // how large a pixel is, in points
    simd_float2 size;                       // of the whole picture, all of it
    simd_float2 middle, reach;              // of the look
    simd_float2 lanesMiddle, lanesReach;    // of all the lanes together
    simd_float2 square, corner;             // of the pixels that a look is made of, and where the first one begins
    simd_float4 cells[PassageCellCount];    // where the cells of a look are, and how large
    simd_float4 lanes[PassageLaneCount];    // the middle of each lane from the top, its height, the cell it comes from, and how round it is
    simd_float4 strips[PassageLaneCount];   // where that cell's part of the lane is by now, and how large
    int laneCount, cellCount;
} StagePassage;

/// What the last step needs to know while somebody is on the way.
typedef struct {
    StagePost post;
    StagePassage passage;
} StageCrossing;

#include "HeliumLooks.h"
#include "HeliumSheet.h"

#endif
