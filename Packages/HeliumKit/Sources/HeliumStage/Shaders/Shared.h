// What the shaders of all looks share.

#ifndef HELIUM_SHARED_H
#define HELIUM_SHARED_H

#include <metal_stdlib>
#include "../../HeliumStageTypes/include/HeliumStageTypes.h"
using namespace metal;

constant float fullTurn = 2 * M_PI_F;

/// One triangle covers the whole picture. `screenVertex` makes it, and `uv` goes from the top left to the bottom right.
struct ScreenVertex {
    float4 position [[position]];
    float2 uv;
};

constexpr sampler smooth(filter::linear, address::clamp_to_edge);

/// A point of a line, `s` turns from the start of the loop. A ring goes on where it began. The timeline has two ends, and neither of
/// them shows what is at the other one.
static inline StagePathPoint pathAt(device const StagePathPoint *path, float s, float row, bool hasEnds = false) {
    float x = hasEnds ? clamp(s * StagePathLength - .5, 0., StagePathLength - 1.) : fract(s) * StagePathLength - .5, t = x - floor(x);
    int start = int(row) * StagePathLength, i = int(floor(x));
    StagePathPoint a = path[start + (i + StagePathLength) % StagePathLength], b = path[start + (i + 1) % StagePathLength];
    return { mix(a.height, b.height, t), mix(a.light, b.light, t), mix(a.width, b.width, t), mix(a.heat, b.heat, t) };
}

/// From 0 to 1, and different for every point.
static inline float noise(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// Where `x` is in a pattern that comes again after `length`, also below 0.
static inline float wrapped(float x, float length) { return x - length * floor(x / length); }

/// The shortest way from one angle to another, from half a turn back to half a turn on.
static inline float turned(float angle) { return angle - fullTurn * floor(angle / fullTurn + .5); }

/// Two shapes flow into each other where they are closer than `reach`.
static inline float joined(float a, float b, float reach) {
    if (reach < 1e-5) return min(a, b);
    float h = max(reach - abs(a - b), 0.0) / reach;
    return min(a, b) - h * h * reach * .25;
}

static inline float2 rotated(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

/// The way to a channel through a cell: two arcs and a line that open from one side, and close behind each other.
static inline float channelAt(float2 p, float from, float to) {
    float line = length(float2(p.x - clamp(p.x, mix(-1.1, 1.1, from), mix(-1.1, 1.1, to)), p.y));
    float2 v = float2(p.x, abs(p.y)) - 1;
    float turn = clamp(atan2(-v.y, -v.x), mix(-.1, 1.67, from), mix(-.1, 1.67, to));
    return min(line, length(v + float2(cos(turn), sin(turn))));
}

/// Thresholds from 0 to 1 in a regular pattern of eight by eight. Light becomes dots where it is above them.
static inline float dither(float2 cell) {
    float threshold = 0;
    for (float size = 1; size < 8; size *= 2) {
        float2 a = floor(cell / size);
        threshold += fract(a.x * .5 + a.y * a.y * .75) / (size * size);
    }
    return threshold;
}

/// How far away the edge of a square with round corners is, below 0 inside. `away` is how far its middle is to each side.
static inline float squareAt(float2 away, float side, float round) {
    float2 corner = away - side + round;
    return length(max(corner, 0.0)) - round + min(max(corner.x, corner.y), 0.0);
}

/// The same for a box. `side` is half of its width and of its height.
static inline float boxAt(float2 away, float2 side, float round) {
    float2 corner = away - side + round;
    return length(max(corner, 0.0)) - round + min(max(corner.x, corner.y), 0.0);
}

/// A soft bump around 0.
static inline float bump(float x) { return exp(-x * x); }

#endif
