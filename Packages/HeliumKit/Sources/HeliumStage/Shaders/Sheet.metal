// The sheet: the whole song from left to right, or a part of it. Each block is a strip of the same glass as on the ring, seen from the front,
// and what is played in it glows inside.
//
// Nothing here changes from one picture to the next except where the needle is. How bright a point is depends only on how long ago the needle
// passed it, so all that the notes need is worked out once and stays in memory.

#include "Shared.h"

constant float3 white = float3(1, .965, .94);
constant float never = 1e4;
/// Light comes through glass from its far side as well.
constant float sides = 2;

// MARK: - Time

/// Seconds since the needle was at a beat. While a part goes round, it was there one round ago.
static float ago(float beat, constant SheetUniforms &u) {
    float away = u.needle - beat;
    if (u.length > 0 && beat >= u.round - .001 && beat < u.round + u.length - .001) away = wrapped(away, u.length);
    return away < 0 || away > u.since + .001 ? never : away * u.seconds;
}

/// How soon it will be there, from 0 to 1.
static float soon(float beat, constant SheetUniforms &u) {
    float away = beat - u.needle;
    if (u.length > 0 && beat >= u.round && beat < u.round + u.length) away = wrapped(away, u.length);
    return away < 0 ? 0 : exp(-away * u.seconds * 3.2) * u.live;
}

static float beatAt(float x, constant SheetUniforms &u) { return u.start + (x - u.left) / u.beat; }
static float placeOf(float beat, constant SheetUniforms &u) { return u.left + (beat - u.start) * u.beat; }

/// Nothing is drawn next to the lanes.
static float inside(float x, constant SheetUniforms &u) { return smoothstep(-.5, .5, x - u.left) * smoothstep(-.5, .5, u.right - x); }

static float4 onScreen(float2 point, constant SheetUniforms &u) { return float4(point.x / u.size.x * 2 - 1, 1 - point.y / u.size.y * 2, 0, 1); }

static float2 corner(uint vertexID) { return float2(vertexID & 1, vertexID >> 1); }

// MARK: - Glass

struct PaneVertex {
    float4 position [[position]];
    float2 point;
    uint instance [[flat]];
};

struct PaneBox { float2 middle, reach; };        // half of its width and height

/// Where a block is. A hair of black stays between two of them.
static PaneBox boxOf(SheetPane pane, SheetLane lane, constant SheetUniforms &u) {
    float from = placeOf(pane.from, u) + .5 * u.scale, to = max(placeOf(pane.to, u) - 2 * u.scale, from + 1.5 * u.scale);
    return { float2((from + to) / 2, lane.middle), float2((to - from) / 2, lane.height * .4) };
}

vertex PaneVertex sheetPaneVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]],
                                  constant SheetUniforms &u [[buffer(SheetBufferUniforms)]],
                                  device const SheetLane *lanes [[buffer(SheetBufferLanes)]],
                                  device const SheetPane *panes [[buffer(SheetBufferInstances)]]) {
    PaneBox box = boxOf(panes[instance], lanes[panes[instance].lane], u);
    PaneVertex v;
    v.point = box.middle + (corner(vertexID) * 2 - 1) * (box.reach + 2 * u.scale);
    v.position = onScreen(v.point, u);
    v.instance = instance;
    return v;
}

/// How much light the notes give to a lane at a beat. Seen from far away, a pixel is many places wide.
static float coverAt(device const float *light, int count, float beat, float width) {
    if (count == 0) return 0;
    float sum = 0;
    for (int i = -2; i <= 2; i++) {
        float x = clamp((beat + width * i * .2) * SheetLightRate - .5, 0.0, count - 1.001);
        int at = int(x);
        sum += mix(light[at], light[min(at + 1, count - 1)], x - at);
    }
    return min(sum / 5, 2.4);
}

fragment half4 sheetPaneFragment(PaneVertex v [[stage_in]],
                                 constant SheetUniforms &u [[buffer(SheetBufferUniforms)]],
                                 device const SheetLane *lanes [[buffer(SheetBufferLanes)]],
                                 device const SheetPane *panes [[buffer(SheetBufferInstances)]],
                                 device const float *light [[buffer(SheetBufferLight)]]) {
    SheetPane pane = panes[v.instance];
    SheetLane lane = lanes[pane.lane];
    PaneBox box = boxOf(pane, lane, u);
    // How far outside of its outline this is, in points.
    float round = min(7.0, min(box.reach.x, box.reach.y) / u.scale), away = boxAt(abs(v.point - box.middle) / u.scale, box.reach / u.scale, round);
    float cover = saturate(.5 - away * u.scale), edge = smoothstep(-4.2, -.7, away), up = 1 - (v.point.y - box.middle.y + box.reach.y) / (2 * box.reach.y);

    float beat = beatAt(v.point.x, u), age = ago(beat, u), lit = pane.glow + lane.glow;
    if (!pane.isDark) lit += coverAt(light, lane.count, beat, 1 / u.beat) * ((lane.cool * (exp(-age * 2.6) + .34 * exp(-age * .62)) + lane.hot * .8 * exp(-age * 5.5)) * u.live + u.rest);
    float3 c = float3(.66, .74, .90) * (edge * .0080 + .0010 * up) + lane.color * (edge * .016 + .0040 * (.4 + up)) + lane.color * lit * (edge * .085 + .0070);
    c += white * pane.edge * (edge * .25 + .003);
    return half4(half3(c * sides * pane.light * lane.light * cover * inside(v.point.x, u)), 0);
}

// MARK: - What is played

struct SheetVertex {
    float4 position [[position]];
    float2 point;
    float2 from [[flat]], to [[flat]];      // the ends of its axis
    float2 radius [[flat]];                 // at each end
    float light [[flat]], burn [[flat]];
    uint instance [[flat]], lane [[flat]];
};

vertex SheetVertex sheetNoteVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]],
                                   constant SheetUniforms &u [[buffer(SheetBufferUniforms)]],
                                   device const SheetLane *lanes [[buffer(SheetBufferLanes)]],
                                   device const SheetNote *notes [[buffer(SheetBufferInstances)]],
                                   constant int &index [[buffer(SheetBufferLight)]]) {
    SheetNote note = notes[instance];
    SheetLane lane = lanes[index];
    SheetVertex v;
    v.instance = instance;
    v.lane = index;
    v.light = note.light;
    v.burn = 1;

    // Things are as thick as in the studio. Where notes follow each other closely they are thinner, or they would run into one bar of light.
    float pixel = u.scale, beat = u.beat / pixel, usual = note.radius * 1.25 * u.size.y / 2 * lane.squeeze / pixel, radius, tail;
    float left = placeOf(note.from, u), right = placeOf(note.to, u), end = placeOf(note.limit, u) - 3 * pixel;
    if (note.kind == SheetNoteBand) {
        // A thick line spreads its light, or a loud file would be a white wall.
        float swell = lane.height * .32;
        radius = max(note.radius * swell, .5 * pixel);
        tail = max(note.tail * swell, .5 * pixel);
        v.burn = sqrt(min(.0070 * 1.6 * 1.25 * u.size.y / 2 * lane.squeeze / swell, 1.0));
        if (left >= end) v.light = 0;
        right = min(right, end);
    } else if (note.kind == SheetNoteLine) {
        float thin = clamp(.30 + beat / 24, .3, 1.0) * 1.25 * u.size.y / 2 * lane.squeeze;
        radius = max(note.radius * thin, .7 * pixel);
        tail = max(note.tail * thin, .7 * pixel);
        v.light *= 1 - .65 * lane.open;
        if (left >= end) v.light = 0;
        right = min(right, end);
    } else {
        float near = max(note.gap * beat * .45, .85), closed = min(usual, max(near, .85 + note.radius * 75));
        float open = clamp(min(usual * 1.25, lane.row / pixel * .44), .8, near);
        radius = tail = mix(closed, open, lane.open) * pixel;
        if (note.kind == SheetNoteHidden) v.light *= lane.open;
        if (radius < 1.2 * pixel) v.light *= .55 + .45 * note.tail;
        if (left > end - radius) v.light = 0;
        right = max(min(right, end), left + 2 * radius);
        left += radius;
        right = max(right - radius, left);
    }
    float2 heights = float2(note.height, note.end) * lane.height, rows = (float2(note.row, note.last) + .5 - lane.center) * lane.row;
    heights = lane.middle - (note.kind == SheetNoteBand ? float2(0) : mix(heights, rows, lane.open));
    v.from = float2(left, heights.x);
    v.to = float2(right, heights.y);
    v.radius = float2(radius, tail);

    float reach = max(radius, tail) + 1.5;
    float2 low = min(v.from, v.to) - reach, high = max(v.from, v.to) + reach;
    if (note.kind == SheetNoteBand) {
        low.x = left - 1;
        high.x = right + 1;
    }
    v.point = v.light > .001 && high.x > u.left && low.x < u.right ? mix(low, high, corner(vertexID)) : float2(-1e4);
    v.position = onScreen(v.point, u);
    return v;
}

fragment half4 sheetNoteFragment(SheetVertex v [[stage_in]],
                                 constant SheetUniforms &u [[buffer(SheetBufferUniforms)]],
                                 device const SheetLane *lanes [[buffer(SheetBufferLanes)]],
                                 device const SheetNote *notes [[buffer(SheetBufferInstances)]]) {
    device const SheetNote &note = notes[v.instance];
    SheetLane lane = lanes[v.lane];
    float2 way = v.to - v.from;
    float along, away;
    if (note.kind == SheetNoteBand) {
        along = saturate((v.point.x - v.from.x) / max(way.x, 1e-3));
        away = abs(v.point.y - v.from.y);
    } else {
        along = saturate(dot(v.point - v.from, way) / max(dot(way, way), 1e-6));
        away = length(v.point - v.from - way * along);
    }
    float radius = mix(v.radius.x, v.radius.y, along), cover = saturate(radius - away + .5);
    // The brightest wins, so pieces of a band lie over each other a little, or there would be a dark line between them.
    if (note.kind == SheetNoteBand) cover *= saturate(v.point.x - v.from.x + 1) * saturate(v.to.x - v.point.x + 1);
    if (cover <= 0) discard_fragment();

    float face = sqrt(max(1 - away * away / (radius * radius), 0.0)), beat = beatAt(v.point.x, u), age = ago(beat, u), hit = ago(note.strike, u);
    float turning = age < 200 ? lane.turning * smoothstep(8.0, 26.0, u.beat / u.scale) * u.live : 0;           // a Leslie you can see turning
    float spin = mix(1.0, .60 + .40 * sin(beat * 11.9 - u.time * 13.2) + .16 * sin(beat * 2.6 + u.time * 2.3), turning);
    float flash = note.flash * exp(-hit * 7.5) * u.live + lane.glow * .8;
    float cool = note.cool * (exp(-age * 2.6) + .34 * exp(-age * .62)) * u.live * v.burn, hot = note.hot * exp(-age * 5.5) * u.live * v.burn + flash * 1.1;
    // What spreads its light goes on for a moment, or there would be an edge where the needle is.
    float close = note.kind == SheetNoteBand && age < 200 ? exp(-age * 3.2) * u.live : soon(beat, u);
    float3 c = lane.color * (cool * spin + u.rest * (1 + close * 3) + flash) * (.24 + .76 * pow(face, 1.3)) + white * hot * pow(face, 2.8) * spin;
    return half4(half3(c * sides * v.light * lane.light * cover * inside(v.point.x, u)), 0);
}
