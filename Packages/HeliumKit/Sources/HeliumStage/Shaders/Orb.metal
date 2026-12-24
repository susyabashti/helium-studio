// Orb: the song as one drop of liquid glass in a dark room.
//
// Every part of the song is a lamp somewhere around the drop. The drop has no light of its own. What there is to see is the lamps, bent
// and split into colours by a surface that moves.
//
// The surface and the room are drawn into two cubes first, one picture for every side. After that a pixel only has to look things up,
// which is what lets it follow a dozen rays.

#include "Shared.h"

constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);

/// Which way a point on the side of a cube is, seen from its middle.
static float3 wayOf(float2 uv, int side) {
    float2 p = uv * 2 - 1;
    switch (side) {
        case 0: return normalize(float3(1, -p.y, -p.x));
        case 1: return normalize(float3(-1, -p.y, p.x));
        case 2: return normalize(float3(p.x, 1, p.y));
        case 3: return normalize(float3(p.x, -1, -p.y));
        case 4: return normalize(float3(p.x, -p.y, 1));
        default: return normalize(float3(-p.x, -p.y, -1));
    }
}

// MARK: - The surface

/// Silk: a few slow waves, each bent by the ones before it, and pleats that run along them. The slope comes out exactly, with nothing to
/// compare. It is followed by the height.
static float4 silkAt(float3 p, constant OrbUniforms &u) {
    float3 q = p;
    float3x3 bend = float3x3(float3(1, 0, 0), float3(0, 1, 0), float3(0, 0, 1));
    for (int i = 0; i < OrbFoldCount; i++) {
        constant OrbFold &fold = u.folds[i];
        float3 x = fold.turn * q + fold.shift, slope = cos(x) * fold.strength;
        float3x3 turned = fold.turn * bend;
        for (int column = 0; column < 3; column++) bend[column] += slope * turned[column];
        q += sin(x) * fold.strength;
    }
    const float3 across = normalize(float3(.25, 1, .35)) * 8;
    float3 slope = float3(dot(across, bend[0]), dot(across, bend[1]), dot(across, bend[2]));
    float tight = length(slope - p * dot(p, slope));                                        // where folds crowd together, the finer ones melt away
    float3 depth = float3(1, .45, .30) * (1 - smoothstep(float3(18, 13, 11), float3(46, 34, 28), float3(tight)));
    float3 x = dot(q, across) * float3(1, 2, 3) + u.flow;
    return float4(dot(depth * float3(1, 2, 3), cos(x)) * slope, dot(depth, sin(x)));
}

/// How far a point is from a pole, as an angle, and the way back to it along the surface.
static float4 awayFrom(float3 pole, float3 p, float least) {
    float c = dot(p, pole);
    return float4((p * c - pole) / max(sqrt(max(1 - c * c, 0.0)), least), acos(clamp(c, -.9999, .9999)));
}

/// The slope and the height of the surface, for one side of the cube.
fragment float4 orbSurfaceFragment(ScreenVertex v [[stage_in]], constant OrbUniforms &u [[buffer(LookBufferUniforms)]], constant int &side [[buffer(LookBufferInstances)]]) {
    float3 p = wayOf(v.uv, side);
    // Restless on top and calm below. The front clears to make room for words.
    float front = 1 - smoothstep(.45, .95, p.z) * u.clear;
    float4 silk = silkAt(p, u) * u.folded * front * mix(.12, 1.0, smoothstep(-.45, .55, dot(p, normalize(float3(.12, 1, .1)))));
    float3 slope = silk.xyz;
    float height = silk.w;

    // The beat climbs out from under the drop, one wave for every kick.
    const float waves = 34;
    float4 below = awayFrom(normalize(float3(0, -.93, -.36)), p, .05);
    float2 bent = p.x * float2(2.3, 4.7) + u.wobble;
    float strength = smoothstep(.12, .70, below.w) * (1 - smoothstep(1.15, 1.95, below.w)) * front * (1 - .88 * smoothstep(.42, .90, abs(p.x))) * smoothstep(-.25, .30, p.z) * u.beat;
    float x = (below.w + .030 * sin(bent.x) + .022 * sin(bent.y)) * waves - u.climb;
    height += strength * (cos(x) + .18 * cos(x * 2 + 1));
    slope -= (below.xyz + float3(.069 * cos(bent.x) + .103 * cos(bent.y), 0, 0)) * strength * waves * (sin(x) + .36 * sin(x * 2 + 1));

    // Rings spread from wherever something touched it.
    for (int i = 0; i < u.touchCount; i++) {
        OrbTouch touch = u.touches[i];
        float4 away = awayFrom(touch.from, p, .02);
        float x = (away.w - touch.reach) / touch.width, high = bump(x) * touch.height * front;
        height += high * cos(x * 2.3);
        slope += away.xyz * high * (-2 * x * cos(x * 2.3) - 2.3 * sin(x * 2.3)) / touch.width;
    }

    // A voice shivers outward from the words to the rim.
    float4 middle = awayFrom(float3(0, 0, 1), p, .02);
    float shiver = u.voice * smoothstep(.55, 1.15, middle.w), wave = middle.w * 15 - u.tremor;
    height += shiver * cos(wave);
    slope -= middle.xyz * shiver * 15 * sin(wave);

    // The bass leans the whole drop.
    float toward = dot(p, u.lean.xyz);
    height += u.lean.w * (1.5 * toward * toward - .5);
    slope += u.lean.xyz * 3 * toward * u.lean.w;
    return float4(slope - p * dot(p, slope), height);
}

// MARK: - The room

/// 1 inside and 0 outside, with a soft edge in between.
static float2 inside(float2 out) { return 1 / (1 + exp(clamp(out, -12.0, 12.0) * 3.2)); }

/// All the lamps on black, for one side of the cube.
fragment float4 orbRoomFragment(ScreenVertex v [[stage_in]], constant OrbUniforms &u [[buffer(LookBufferUniforms)]], constant int &side [[buffer(LookBufferInstances)]]) {
    float3 way = wayOf(v.uv, side), light = 0;
    for (int i = 0; i < u.lampCount; i++) {
        constant OrbLamp &lamp = u.lamps[i];
        float ahead = dot(way, lamp.way);
        if (ahead < .05) continue;
        float2 lit = inside((abs(float2(dot(way, lamp.side), dot(way, lamp.up))) / ahead - lamp.size) / lamp.soft);
        light += lamp.color * lit.x * lit.y;
    }
    // The hoops hang behind the drop and light its whole rim.
    float away = acos(clamp(-way.z, -1.0, 1.0)), angle = atan2(way.y, way.x);
    for (int i = 0; i < 2; i++) {
        constant OrbHoop &hoop = u.hoops[i];
        float wave = dot(sin(angle * float3(3, 5, 9) + hoop.waves), float3(.5, .3, .2)) * hoop.tremble;
        light += hoop.color * inside(float2((abs(away - hoop.reach - wave) - hoop.width) / hoop.soft)).x;
    }
    return float4(light, 1);
}

// MARK: - The drop

/// Whoever looks at the drop is this far away from its middle.
constant float orbFar = 7.2;

/// Where a place in the room is in a picture. All sizes there are in pixels.
static float4 seenAt(float3 place, float2 middle, float2 radius, float2 size) {
    float away = orbFar - place.z;
    float2 at = (middle * away + float2(place.x, -place.y) * radius * sqrt(orbFar * orbFar - 1)) / size * 2 - away;
    return float4(at.x, -at.y, .5 * away, away);
}

struct OrbVertex {
    float4 position [[position]];
    float3 way;                 // from the middle of the drop
    float3 place;
};

/// Its rings are drawn from behind the rim to the front, so what is nearer covers the rest.
vertex OrbVertex orbVertex(uint vertexID [[vertex_id]], uint ring [[instance_id]], constant OrbUniforms &u [[buffer(LookBufferUniforms)]], texturecube<float> surface [[texture(0)]]) {
    float out = 1.75 * (1 - float(ring + vertexID % 2) / OrbRings), angle = float(vertexID / 2) / OrbRound * fullTurn;
    OrbVertex v;
    v.way = float3(sin(out) * cos(angle), sin(out) * sin(angle), cos(out));
    v.place = v.way * (1 + surface.sample(smooth, v.way, level(0)).w * .4);
    v.position = seenAt(v.place, u.middle - u.corner, u.radius, u.extent);
    return v;
}

/// Colour along the spectrum, from red at 0 to violet at 1. All of them together are white.
static float3 spectrum(float x) {
    return float3(bump((x - .13) / .20) + .32 * bump((x - 1.02) / .14), bump((x - .46) / .19), bump((x - .80) / .21));
}

/// Where the glass squeezes a wide view into one pixel, a softer copy of the room keeps thin folds clean.
static float softness(float3 way) { return clamp(log2(max(length(fwidth(way)) * OrbRoomSize / M_PI_2_F, 1e-4)), 0.0, 6.0); }

/// A melody hangs inside the drop as one thread, pitch for height, and turns past the front as it is sung. `at` is how far around and how
/// high a point is, as angles.
static float3 threadAt(float2 at, float pixel, LookLine line, float sung, device const StagePathPoint *path) {
    const float tall = .092, step = .004, tip = .04;
    float s = line.phase + at.x / fullTurn;
    StagePathPoint point = pathAt(path, s, line.row);
    float fresh = smoothstep(0.0, tip, abs(at.x));                                          // its light comes up softly where it is being sung
    point.light = mix(min(point.light, .052), point.light, fresh);
    point.heat *= fresh;
    float rise = (pathAt(path, s + step, line.row).height - pathAt(path, s - step, line.row).height) * tall / (2 * step * fullTurn);
    float high = at.y - line.place - point.height * tall, away = abs(high) / sqrt(1 + rise * rise), width = max(.0075 * line.width, min(pixel, .05));
    float3 light = (line.color * point.light * 1.5 + float3(1, .97, .95) * point.heat * 1.3) * bump(away / width) * .0095 * line.width / width;
    float2 ahead = float2(at.x * cos(at.y), high);                                          // where the music is now
    float near = dot(ahead, ahead);
    return (light + mix(line.color, float3(1), .6) * sung * (3.2 * exp(-near / 3.4e-4) + .16 * exp(-near / 4.0e-3))) * line.strength;
}

/// Where a ray that starts on the drop comes to its other side, and which way that faces. Its folds count for less there.
static float3 across(float3 from, float3 way) { return normalize(from - way * 2 * dot(from, way)); }
static float3 backAt(float3 p, texturecube<float> surface) { return normalize(p - surface.sample(smooth, p, level(0)).xyz * .5); }

/// How a ray goes on when it leaves the glass. The last number is how much of it does, and 0 if it is too flat to get out.
static float4 leaving(float3 way, float3 normal, float bends) {
    float straight = dot(way, normal), left = 1 - bends * bends * (1 - straight * straight);
    return left > 0 ? float4(bends * way + (sqrt(left) - bends * straight) * normal, smoothstep(0.0, .45, sqrt(left))) : 0;
}

fragment float4 orbFragment(OrbVertex v [[stage_in]], constant OrbUniforms &u [[buffer(LookBufferUniforms)]],
                            device const LookLine *lines [[buffer(LookBufferLines)]], device const StagePathPoint *path [[buffer(LookBufferPath)]],
                            texturecube<float> surface [[texture(0)]], texturecube<float> room [[texture(1)]]) {
    const int rays = 12;
    const float bends = 1.42, split = -.26, film = .12;
    float3 p = normalize(v.way), view = normalize(float3(0, 0, orbFar) - v.place), slope = surface.sample(smooth, p, level(0)).xyz;
    float middle = max(dot(p, view), 0.0);
    slope *= mix(.3, 1.0, smoothstep(0.0, .62, middle));                                    // folds flatten out toward the rim
    float3 normal = normalize(p - slope), ray = -view, mirrored = reflect(ray, normal), outward = normalize(p - view * dot(p, view) + 1e-4);
    float rim = pow(1 - max(dot(normal, view), 1e-3), 5.0);

    // Every colour bends a little differently, so each has a ray that bounces off the front, and one that goes through.
    float3 straight = refract(ray, normal, 1 / bends);
    float sharp = softness(mirrored), dull = softness(straight + (1 - 1 / bends) * backAt(across(p, straight), surface)) + .6;
    float3 bounced = 0, through = 0, all = 0;
    for (int i = 0; i < rays; i++) {
        float x = (i + .5) / rays, bend = bends + split * (x - .5);
        float3 color = spectrum(x), way = refract(ray, normal, 1 / bend), end = across(p, way), back = backAt(end, surface);
        all += color;
        bounced += room.sample(soft, mirrored + outward * (x - .5) * film, level(sharp)).rgb * color;
        float4 out = leaving(way, back, bend);
        if (out.w > 0) through += room.sample(soft, out.xyz, level(dull)).rgb * color * out.w;
        if (out.w < 1) {
            // What can't get out there crosses the drop once more.
            way = reflect(way, back);
            float4 last = leaving(way, across(end, way), bend);
            if (last.w > 0) through += room.sample(soft, last.xyz, level(dull + 1)).rgb * color * (1 - out.w) * .8;
        }
    }
    float3 light = bounced / all * (.6 * smoothstep(.22, .80, middle) + .5 * rim) + through / all * (1 - rim);

    // The threads hang still in there, so only a little of the surface shakes them.
    const float inner = .62;
    float3 inward = refract(ray, normalize(mix(p, normal, .22)), 1 / bends);
    float along = dot(p, inward), deep = along * along - 1 + inner * inner;
    float3 q = p + inward * (-along - sqrt(max(deep, 0.0)));
    float2 at = float2(atan2(q.x, q.z), asin(clamp(q.y / inner, -1.0, 1.0)));
    float pixel = fwidth(at.y) * .8, seen = smoothstep(0.0, .05, deep) * (1 - rim);
    if (seen > 0) for (int i = 0; i < u.lineCount; i++) light += threadAt(at, pixel, lines[i], u.sung[i], path) * seen;
    return float4(light, 1);
}

// MARK: - The lens

/// Only the part of the picture where the drop is.
vertex ScreenVertex orbLensVertex(uint vertexID [[vertex_id]], constant OrbUniforms &u [[buffer(LookBufferUniforms)]]) {
    ScreenVertex v;
    v.uv = float2(vertexID % 2, vertexID / 2);
    float2 at = (u.corner + v.uv * u.extent) / u.size * 2 - 1;
    v.position = float4(at.x, -at.y, .5, 1);
    return v;
}

/// The lens is sharp at the front of the drop. The further the drop curves away, the softer it gets.
fragment float4 orbLensFragment(ScreenVertex v [[stage_in]], constant OrbUniforms &u [[buffer(LookBufferUniforms)]], texture2d<float> drop [[texture(0)]]) {
    const int samples = 28;
    float out = length((u.corner + v.uv * u.extent - u.middle) / u.radius), left = 1 - out * out;
    float deep = 1 - sqrt(.5 * (left + sqrt(left * left + .01)));                           // without an edge, as `sqrt(max(left, 0))` would have
    float blur = .060 * powr(max(deep, 1e-6), 1.25), pixels = blur * u.radius.y;
    if (pixels < .6) return float4(drop.sample(soft, v.uv, level(0)).rgb, 1);
    float3 light = 0;
    for (int i = 0; i < samples; i++) {
        float angle = i * 2.39996, away = sqrt((i + .5) / samples) * blur;
        light += drop.sample(soft, v.uv + float2(cos(angle), sin(angle)) * away * u.radius / u.extent, level(max(log2(pixels * .42), 0.0))).rgb;
    }
    return float4(light / samples, 1);
}

// MARK: - Dust

struct OrbDust {
    float4 position [[position]];
    float size [[point_size]];
    float3 color [[flat]];
    float round [[flat]];       // 0 for a point of light, and 1 for a disc that is out of focus
};

/// A slow way to and fro that never repeats.
static float wander(float x) { return sin(x) + .5 * sin(x * 2.3 + 1.7) + .25 * sin(x * 4.1 + .6); }

/// Fine dust along the rim, gold on one side and rose on the other. Most of it only drifts. The rest is let go a little by the arpeggio.
vertex OrbDust orbDustVertex(uint vertexID [[vertex_id]], constant OrbUniforms &u [[buffer(LookBufferUniforms)]], device const OrbGrain *grains [[buffer(LookBufferInstances)]]) {
    OrbGrain grain = grains[vertexID];
    float angle = grain.angle + .035 * wander(u.time * .11 + grain.chance.x * 40) + .012 * wander(u.time * .29 + grain.chance.y * 70);
    float r = 1 + grain.away + .010 * wander(u.time * .19 + grain.chance.z * 60), light = u.dust;
    if (grain.puff < OrbPuffCount) {
        float2 puff = u.puffs[grain.puff];
        if (grain.away > 0) r += .10 * grain.chance.x * grain.chance.x * puff.x;
        light = u.dust * .45 + puff.y;
    }
    float twinkle = .5 + .5 * sin(u.time * (.9 + 2.6 * grain.chance.y) + grain.chance.z * 50);
    float size = max(grain.size * .0036, 1.05 / u.radius.y);                                // one that is smaller than a pixel gets darker instead
    float3 gold = mix(float3(1, .50, .16), float3(1, .74, .40), grain.chance.z), rose = mix(float3(1, .48, .40), float3(1, .70, .74), grain.chance.z);

    OrbDust v;
    v.position = seenAt(float3(cos(angle) * r, sin(angle) * r, grain.depth), u.middle, u.radius, u.size);
    v.size = min(size * u.radius.y * 2, 64.0);
    v.round = smoothstep(1.6, 3.2, grain.size);
    v.color = mix(gold, rose, smoothstep(-.4, .4, cos(grain.angle))) * light * (.35 + 1.3 * twinkle * twinkle * twinkle) * (.4 + u.shine);
    v.color *= powr(grain.size * .0036 / size, 1.4) * mix(1.5, .42, v.round);
    return v;
}

fragment half4 orbDustFragment(OrbDust v [[stage_in]], float2 at [[point_coord]]) {
    float away = min(length(at * 2 - 1), 1.0), point = exp(-away * away * 3.5) * (1 - away * away) * 1.7, disc = (1 - smoothstep(.78, 1.0, away)) * (.72 + .28 * away);
    return half4(half3(v.color * mix(point, disc, v.round)), 0);
}
