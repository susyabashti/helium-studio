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
enum { BloomLaneCount = 24 };
enum { BloomKickCount = 10, BloomStabCount = 16, BloomSparkCount = 40 };

/// The shape a chord gives to the petals.
typedef struct {
    float petals, twist, width, turn;
    float weave;                            // how many times the finer pattern goes round
} BloomShape;

/// A lane of the timeline, where the points gather. Up is 1 and down is -1, as in the picture.
typedef struct {
    simd_float3 color;
    float middle, reach;
} BloomLane;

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
    float way, turn;                        // how far the points have flown into the lanes, and how far the flower is turned round
    simd_float2 along;                      // the middle of the lanes, and how far they reach to each side
    float grain;                            // how large a point is there, in pixels
    BloomLane lanes[BloomLaneCount];
    int laneCount;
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

// MARK: - Orb

enum { OrbSurfaceSize = 384, OrbRoomSize = 192 };       // how wide the faces of its two cubes are
enum { OrbRings = 150, OrbRound = 300 };                // the points of the drop, from behind its rim to the front, and around
enum { OrbFoldCount = 4, OrbTouchCount = 8, OrbLampCount = 16, OrbPuffCount = 16, OrbGrainCount = 2600 };

/// One of the slow waves that bend the silk on the surface.
typedef struct {
    simd_float3x3 turn;                     // which way it runs, and how fine it is
    simd_float3 shift;                      // how far it has come
    float strength;
} OrbFold;

/// A ring that spreads over the surface from where something touched it.
typedef struct {
    simd_float3 from;
    float reach, height, width;             // reach and width are angles
} OrbTouch;

/// A lamp in the room, a rectangle of light. One way points to its middle, and the others along its sides.
typedef struct {
    simd_float3 way, side, up;
    simd_float3 color;
    simd_float2 size, soft;                 // half of its width and height, and how softly it ends there
} OrbLamp;

/// A hoop of light behind the drop. Its sizes are angles.
typedef struct {
    simd_float3 color;
    simd_float3 waves;                      // how far the three waves in it have come
    float reach, width, soft, tremble;
} OrbHoop;

/// One grain of the dust around the rim.
typedef struct {
    float angle, away, depth, size;         // where it floats, seen from the drop, whose radius is 1
    simd_float3 chance;                     // what makes it different from the others, from 0 to 1
    int puff;                               // which puff lets it go. One without is never let go
} OrbGrain;

/// The drop has a radius of 1. It is drawn into a picture of its own first.
typedef struct {
    simd_float2 size;                       // of the whole picture, in pixels
    simd_float2 middle, radius;             // of the drop there
    simd_float2 corner, extent;             // where its own picture begins, and how large that is

    OrbFold folds[OrbFoldCount];
    OrbTouch touches[OrbTouchCount];
    simd_float3 flow;                       // how far the large folds and the two finer pleats along them have come
    float folded;                           // how deep they are
    float clear;                            // how smooth the front is, where words are
    float beat, climb;                      // the waves that kicks send up: how high they are, and how far they have come
    simd_float2 wobble;
    float voice, tremor;                    // the same for somebody's voice
    simd_float4 lean;                       // which way the bass pulls the drop, and how much

    OrbLamp lamps[OrbLampCount];
    OrbHoop hoops[2];                       // the light of the house, and the light of a voice

    float sung[LookLineCount];              // how much each line sounds where the song is now
    simd_float2 puffs[OrbPuffCount];        // how far they blow the dust out, and how bright it gets
    float dust, shine, time;
    int touchCount, lampCount, lineCount;
} OrbUniforms;

// MARK: - Aurora

#define AURORA_REACH 4.6f                               // seconds from the middle of the curtain to its ends
#define AURORA_TALL 1.3f                                // how high it is
#define AURORA_LONG 6.0f                                // and how long each half of it, along the cloth

/// The picture in the water is only drawn where the water can show it, plus a margin below the frame, so nothing is cut off there.
/// These are parts of the height of the whole picture.
#define AURORA_BELOW_FROM -0.12f
#define AURORA_BELOW_TALL 0.58f

enum { AuroraLightWidth = 1024, AuroraLightHeight = 256 };  // the light on the cloth: across is time, and up is pitch
enum { AuroraRaysWidth = 2048, AuroraRaysHeight = 32 };
enum { AuroraStripCount = 640, AuroraRows = 14 };       // the cloth is made of strips
enum { AuroraSheetCount = 4, AuroraRingCount = 16, AuroraVoiceLength = 260 };

/// A note as light on the cloth.
typedef struct {
    simd_float3 color, cooled;              // where it begins, and on its way up
    float age, length;                      // seconds since it was struck, and for how long it is held
    float height, tail;                     // where it begins, and how tall its rays are
    float flash;                            // how much brighter it is while it is struck
    float rise, fall;                       // how many seconds it takes to come and to go
    float held;                             // how much it gives way while it is held, from 0 to 1
} AuroraNote;

/// An edge between two strips of cloth. It stands on the water in one place and leans to another. The third number is the way it faces.
typedef struct {
    simd_float3 foot, top;
    float side;                             // where on the cloth it is, from -1 at one end to 1 at the other
} AuroraEdge;

/// The cloth hangs in a few layers, one behind the other. Where there are two numbers, the first is for its folds, and the second for where
/// it faces whoever looks.
typedef struct {
    float forward, back, up;                // where it hangs
    float late;                             // how far behind the music it is, as a part of its length
    simd_float2 light, soft;                // how bright, and how much the notes on it melt into each other
    simd_float2 own;                        // how much light there is that no note has brought
    float lines, agent;                     // how much there is of melodies, and of the light of the agent
} AuroraSheet;

typedef struct {
    simd_float3 eye;
    simd_float2 facing;                     // the sine and the cosine of the way it looks
    simd_float2 lens;                       // how far it sees to the side and up, at a distance of 1
    float raised;                           // how far the lens is shifted up
    float isBelow;                          // 1 for the picture in the water

    AuroraSheet sheets[AuroraSheetCount];
    simd_float3 cool;                       // the cloth has a little light of its own
    simd_float2 wander;                     // how far the two sets of rays have moved along it
    float loop;                             // how many seconds a melody takes
    float open, edge;                       // how far it is drawn aside, and how softly it ends there
    float head;                             // where the light of the agent is

    simd_float3 hums;                       // the three waves in the voice between its halves
    float loud, wide, voice;                // how high they go, how far to each side, and how bright

    simd_float3 ripples;                    // how far the ripples on the water have come
    simd_float4 rings[AuroraRingCount];     // how far out, how strong, and where
    int ringCount, lineCount;
} AuroraUniforms;

#endif
