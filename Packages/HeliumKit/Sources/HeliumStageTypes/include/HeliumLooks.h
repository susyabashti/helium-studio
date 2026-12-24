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

enum { LookLineCount = 10 };                            // the most there is room for, and a choir has six

/// One line of light, for a melody or a voice. Its points are a row in the path buffer.
typedef struct {
    simd_float3 color;
    float phase;                            // where in the loop the song is, from 0 to 1
    float strength;
    float width;
    float row;
    float place;                            // where the look puts it
    int isVoice;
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

// MARK: - Pixel

enum { PixelShadeCount = 7 };                           // colours in the picture at a time
enum { PixelStarCount = 80, PixelLinkCount = 48, PixelBarCount = 48 };
enum { PixelKickCount = 10, PixelClapCount = 4, PixelSwellCount = 24, PixelKeyCount = 4 };

/// The light of one time of day: around the moon or the sun, along the horizon, of the stars, and on the clouds.
typedef struct {
    float disc, horizon, stars, clouds;
    float sun;                              // 0 is the moon, and 1 the sun
} PixelAir;

/// Distances are parts of the height of the picture, counted from the middle of the horizon. Pixels are counted from the bottom left.
///
/// Where there are two of a thing, the first is for pixels that the new light hasn't reached yet.
typedef struct {
    simd_float2 pixel;                      // how large one is
    simd_float2 middle;                     // the one in the middle of the horizon
    simd_float2 cell;                       // how large one is on the display
    float corner, height;                   // where the first one starts there, and how high the picture is
    simd_float3 shades[2 * PixelShadeCount];// from black to almost white
    PixelAir air[2];
    simd_float4 disc[2];                    // the moon or the sun: where it stands, how large it is, how far away its shadow
    float front, runs, scatter;             // how far the new light has come, whether it runs outward, and how torn its edge is
    float time, shift;                      // shift is how far the picture was turned
    float cover;                            // how high the clouds stand
    float bass;
    float listen, think, spot;              // spot is where the light of the agent runs along the horizon
    simd_float2 birds;                      // the first one of the flock
    float flap;                             // and how often they have beaten their wings
    float head, loop;                       // where melodies are written, and how long a loop of them is
    simd_float4 stars[PixelStarCount];      // which pixel, how bright
    simd_float4 links[PixelLinkCount];      // from one pixel to another
    float traces[PixelLinkCount];           // how bright each link is
    simd_float4 kicks[PixelKickCount];      // how far out, how strong
    simd_float4 claps[PixelClapCount];      // where in the clouds, how bright
    simd_float4 swells[PixelSwellCount];    // how far in from the horizon, how strong
    float keys[PixelKeyCount];
    float bars[PixelBarCount];              // how loud somebody was, the last moment first
    int starCount, linkCount, kickCount, clapCount, swellCount, lineCount;
} PixelUniforms;

// MARK: - Cell

enum { CellCount = 4, CellEchoCount = 10, CellBeadCount = 12, CellDotCount = 6 };
enum { CellDrawingWidth = 1120, CellDrawingHeight = 840 };

/// A cell of glass, and the note that burns in it. One without a radius isn't there.
typedef struct {
    simd_float2 middle;
    float radius, angle;
    float from, to;                         // the part of its channels that is open
    float lift, struck;                     // how far it has come forward, and how bright it is since somebody struck it
    simd_float3 color;
    float share;                            // how much of the glass takes its colour
    simd_float2 lamp;                       // where the note is, which is not always the middle of the cell
    float light, spread;
} GlassCell;

/// The glass is a flat body with round edges that stands in front of a dark wall. Its cells are about one unit large.
typedef struct {
    simd_float3x3 pose;                     // from the glass to whoever looks at it
    simd_float3 eye;
    GlassCell cells[CellCount];
    simd_float3 joins;                      // how softly the first two cells flow together, the other two, and both pairs
    simd_float3 wire;                       // the light in the channels
    simd_float3 drop;                       // where the agent runs along the edge, and how large it is there
    simd_float3 lamp;                       // and its light
    simd_float2 middle, unit;               // of the picture, in pixels, and how long one unit is there
    simd_float2 box;                        // how far the drawing goes to each side
    simd_float2 squash;
    float hole;                             // around somebody's words
    float voice, sway, time;                // how far the edge moves with them, or by itself
    float keep;                             // how sharply cells that come forward are cut out of the others
    float far;                              // the eye
    float deep, top;                        // half as deep as the glass, and as high as the highest cell
    float glow, rim, dome;                  // of the light inside, along the edges, and how round the faces are
    simd_float2 blend;                      // how colours run into each other
    simd_float2 halo;                       // around the body: close to it and far away
    float head;                             // where melodies are sung
    float light;
    simd_float4 echoes[CellEchoCount];      // outlines that run outward: how far, how bright
    simd_float4 beads[CellBeadCount];       // where, how bright
    simd_float4 dots[CellDotCount];         // where, how large, how bright
    simd_float4 sung[LookLineCount];        // of every line at its head: how much voice, how hot
    int echoCount, beadCount, dotCount, lineCount;
} CellUniforms;

// MARK: - Dream

enum { DreamRingCount = 9, DreamSparkCount = 24, DreamSprayCount = 6 };

/// All the cells that came from one drop.
typedef struct {
    simd_float3 one, other;                 // its two colours
    float cells;                            // how many there are before they divide
    float angle;                            // where the first of them is
    float turn;                             // which way the channels in the glass run
    float light;
} DreamRing;

/// Distances are parts of the radius of the disc. Depth counts how often a drop has divided on the way there, and so does time.
typedef struct {
    DreamRing rings[DreamRingCount];        // the newest first
    simd_float2 middle, radius;             // of the disc, in pixels
    simd_float2 square;                     // how large the pixels at the rim are
    simd_float2 drift;                      // which point of the disc has come to the middle
    simd_float3 wire;                       // the light in the channels
    float age, open;                        // of the newest drop, and how far the disc has opened around somebody's words
    float voice, time;
    float lamp, think;                      // where the light of the agent is, and how bright
    float rim;                              // the depth where cells become pixels
    float arms;                             // at which angle melodies leave the heart
    float pull;                             // how far the lens draws the colours apart
    float light;
    simd_float4 sparks[DreamSparkCount];    // which ring, at which angle, how bright
    simd_float4 sprays[DreamSprayCount];    // how bright, and a number for its pattern
    int sparkCount, sprayCount, lineCount;
} DreamUniforms;

#endif
