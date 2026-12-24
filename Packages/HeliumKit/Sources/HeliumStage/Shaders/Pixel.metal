// Pixel: the song as a sky in pixel art.
//
// The first step draws a small picture with one texel for every pixel: how bright it is, whether the new light has reached it, and
// how large it is. The second step makes a wall of square lamps out of that. There are seven colours at a time, and everything
// between two of them is dither.

#include "Shared.h"

// MARK: - Chance

static uint mixed(uint v) {
    uint s = v * 747796405u + 2891336453u, w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
    return (w >> 22u) ^ w;
}

/// From 0 to 1, and the same every time for the same place and the same use.
static float chance(int a, int b, int use) {
    return float(mixed(uint(a + 8192) + mixed(uint(b + 8192) + mixed(uint(use))))) / 4294967295.0;
}

/// Soft patches, one unit apart.
static float patches(float2 p, int use) {
    float2 whole = floor(p), f = p - whole;
    f = f * f * (3 - 2 * f);
    int2 at = int2(whole);
    return mix(mix(chance(at.x, at.y, use), chance(at.x + 1, at.y, use), f.x), mix(chance(at.x, at.y + 1, use), chance(at.x + 1, at.y + 1, use), f.x), f.y);
}

// MARK: - Sky

struct Cloud {
    float light;
    bool isThere;
};

/// A bank of clouds: four rows of round heads, one in front of the other, each lit from where the disc stands. There are none
/// closer to the middle than `clear`.
static Cloud cloudAt(float2 p, float slide, float foot, float tall, float size, int use, float2 toDisc, float2 clear) {
    Cloud cloud = { 0, false };
    if (p.y < foot || p.y > foot + tall * 1.5 + size) return cloud;
    for (int row = 0; row < 4; row++) {
        float back = row, width = size * (1.12 - .14 * back), top = -1, side = 0, deep = 0;
        int nearest = int(floor(p.x / width + back * .37));
        for (int i = nearest - 1; i <= nearest + 1; i++) {
            float x = (i + .5 + (chance(i, row, use) - .5) * .6 - back * .37) * width;
            float much = smoothstep(.26, .80, patches(float2(x * 2.3, 1.5), use + 9)) * smoothstep(clear.x, clear.y, abs(x - slide));
            float r = width * mix(.62, .92, chance(i, row, use + 1)) * min(1.0, much * 2.6), away = p.x - x;
            if (abs(away) >= r) continue;
            float bulge = sqrt(r * r - away * away), high = foot + tall * much * (1 - .26 * back) * (.72 + .5 * chance(i, row, use + 2)) - r * .45 + bulge;
            if (high > top) {
                top = high;
                side = away / r;
                deep = (high - bulge - p.y) / r;
            }
        }
        if (p.y >= top) continue;
        float lit = max(dot(float2(side, sqrt(1 - side * side)), toDisc), 0.0), below = top - p.y;
        cloud.light = ((.25 * lit + .95 * lit * lit) * exp(-below / (size * .30)) + .10 * exp(-below / (size * .08))) * (1 - smoothstep(-.2, 1.5, deep));
        cloud.isThere = true;
    }
    return cloud;
}

static float ridge(float x) {
    float height = 0, share = .5;
    for (int i = 0; i < 4; i++) {
        height += share * abs(fract(x + chance(i, 3, 9)) * 2 - 1);
        x = x * 2.13 + 3.7;
        share *= .5;
    }
    return height;
}

/// The moon, or the sun. `q` goes from -1 to 1 across it.
static float discAt(float2 q, PixelAir air, float shadow) {
    if (length(q - float2(-.52, .30) * shadow) < 1) return .075 + .05 * air.disc;
    float crater = max3(1 - smoothstep(.20, .25, distance(q, float2(.52, -.30))), 1 - smoothstep(.13, .17, distance(q, float2(.20, -.66))), 1 - smoothstep(.09, .12, distance(q, float2(.72, .18))));
    float moon = .88 - .24 * crater - .12 * (1 - q.x), sun = mix(.50, 1.0, smoothstep(-1.05, .65, q.y + .12 * q.x));
    return mix(moon, sun, air.sun);
}

/// A flock crosses in front of the sun, and beats its wings with the tambourine.
static bool isBird(float2 cell, constant PixelUniforms &u) {
    for (int i = 0; i < 7; i++) {
        float2 place = u.birds + float2(-abs(i - 3) * .030 - chance(i, 1, 4) * .014, (i - 3) * .021 + .010 * sin(u.time * 1.3 + i * 1.7));
        int2 at = int2(cell - floor(place / u.pixel));
        int wing = abs(at.x), high = (int(u.flap) + i) % 2 == 0 ? 1 : 0;
        if ((wing == 0 && at.y == 0) || (wing == 1 && at.y == high) || (wing == 2 && at.y == 2 * high - 1)) return true;
    }
    return false;
}

static float skyAt(float2 cell, float2 p, float r, float grow, float4 disc, PixelAir air, constant PixelUniforms &u) {
    float radius = disc.z, far = max(0.0, r - radius);
    float ring = air.disc * (.58 * exp(-far / .036) + .30 * exp(-far / .15));
    float low = air.horizon * (.62 * exp(-p.y / .050) * (.6 + .4 * exp(-p.x * p.x * 2.2)) + .34 * exp(-p.y / .22) * exp(-p.x * p.x * 1.5));
    float v = max(0.0, 1 - (1 - min(ring, 1.0)) * (1 - min(low, 1.0)) - .035) * .84 + grow * .17 * (1 - smoothstep(.25, 1.0, r));

    // One star for most parts of the sky.
    const int part = 11;
    float2 moved = cell + float2(floor(u.shift * .15 / u.pixel.x), 0), inside = moved - floor(moved / part) * part;
    int2 at = int2(floor(moved / part));
    float kind = chance(at.x, at.y, 1);
    if (kind > .42 && all(int2(inside) == int2(int(chance(at.x, at.y, 2) * part), int(chance(at.x, at.y, 3) * part)))) {
        v = max(v, air.stars * (kind > .93 ? .95 : kind > .75 ? .62 : .38) * (.72 + .28 * sin(u.time * (.6 + kind) + kind * 40)) * smoothstep(.02, .16, p.y));
    }

    if (r < radius) v = discAt((p - disc.xy) / radius, air, disc.w);
    if (air.sun > .5 && isBird(cell, u)) v = 0;

    // A few long thin clouds drift across the sun. Then three banks of high ones stand to the sides, far ones small and slow.
    float veil = patches(float2(p.x * 3.1 + u.time * .022, floor(p.y / u.pixel.y / 2) * .37), 61) * (1 - smoothstep(radius * .6, radius * 1.9, abs(p.x - disc.x)));
    veil *= (1 - smoothstep(0.0, .035, abs(p.y - disc.y + radius * .30) - radius * .22)) * smoothstep(.03, .06, p.y);
    if (veil * air.sun > .56) v = min(v, .47);
    float2 toDisc = normalize(disc.xy - p + 1e-4);
    float flash = 0;
    for (int i = 0; i < u.clapCount; i++) flash += u.claps[i].z * exp(-distance_squared(p, u.claps[i].xy) / .030);
    for (int i = 0; i < 3; i++) {
        float near = i, slide = u.shift * (.25 + .35 * near) + u.time * (.0022 + .0030 * near) + near * 7.3;
        Cloud cloud = cloudAt(float2(p.x + slide, p.y), slide, .004 + .004 * near, u.cover * (.215 - .055 * near), .074 + .026 * near, 20 + i * 9, toDisc, float2(radius * .75 + .07 * near, radius + .24 + .08 * near));
        if (!cloud.isThere) continue;
        v = .045 + .030 * near * air.clouds + cloud.light * air.clouds * (1.04 - .16 * near) * exp(-far * .75) + flash * (.26 + .80 * cloud.light) + low * .16 * (1 - near * .4);
    }
    float hill = (.120 * ridge(p.x * 1.15 + u.shift * .8 + .31) + .012) * smoothstep(.34, .98, abs(p.x));
    if (p.y < hill) v = p.y > hill - u.pixel.y * 1.02 ? .20 * air.disc * exp(-far * 1.2) : 0;
    return v;
}

// MARK: - Sea

/// Each row is a wave, and rows come closer together toward the horizon.
static float seaAt(float2 p, float r, float4 disc, PixelAir air, constant PixelUniforms &u) {
    float d = -p.y, near = .030 / (d + .018), row = floor(d / u.pixel.y), x = p.x - disc.x * .9;
    float sway = patches(float2(p.x * near * 9 + u.time * .35, row * .9), 41) - .5;
    float chop = patches(float2(p.x * (10 + 46 * near) + row * 3.1, row * .71 + u.time * 1.15), 42);
    float v = air.horizon * (.62 * exp(-d / .030) + .10 * exp(-d / .16)) + u.bass * .16 * exp(-d / .09) * (.4 + .6 * chop);

    // The disc lies on the water as a trail of light, and the piano lights four bands of it.
    float keys = 0;
    for (int i = 0; i < PixelKeyCount; i++) keys += u.keys[i] * bump((d - (.022 + .052 * i)) / .016);
    float trail = bump(x / (disc.z * (.42 + d * 3.6) + .01));
    v += (air.disc * .95 + keys * .8) * trail * (1 - .45 * smoothstep(0.0, .30, d)) * smoothstep(.40, .62, chop + keys * .12);

    // Every bass note sends one wave in from the horizon.
    for (int i = 0; i < u.swellCount; i++) {
        float away = d - u.swells[i].x - sway * .016 * (1 + d * 8);
        v += u.swells[i].y * bump(away / (.0035 + .020 * u.swells[i].x)) * (.35 + .65 * chop) * (.35 + .65 * exp(-x * x * 2.4));
    }
    for (int i = 0; i < u.kickCount; i++) v += u.kicks[i].y * .05 * bump((r - u.kicks[i].x) / .05);
    float foot = -u.middle.y * u.pixel.y;
    return max(0.0, v - .03) * smoothstep(foot - .02, foot + .20, p.y);
}

// MARK: - What is played

/// The arpeggio draws a constellation: dotted lines from note to note.
static float linkAt(float2 cell, constant PixelUniforms &u) {
    float v = 0;
    for (int i = 0; i < u.linkCount; i++) {
        float2 from = u.links[i].xy, way = u.links[i].zw - from, at = cell - from;
        float along = saturate(dot(at, way) / max(dot(way, way), 1e-3));
        if (length(at - way * along) < .62 && int(max(abs(at.x), abs(at.y))) % 2 == 0) v = max(v, u.traces[i] * .56);
    }
    return v;
}

/// Northern lights hang over a voice. They are wider than the line below them, so they don't tear where it takes a breath.
static float curtainAt(float2 p, float above, float s, LookLine line, device const StagePathPoint *path, constant PixelUniforms &u) {
    float light = 0, late = max(p.x - u.head, 0.0);
    for (int i = -3; i <= 3; i++) light += sqrt(saturate(pathAt(path, min(s, line.phase) + i * .011 - .02, line.row).light)) * exp(-i * i * .22) * .268;
    float rays = .10 + .64 * patches(float2(p.x * 26, u.time * .6 + line.row * 7), 71);
    return light * rays * exp(-abs(above) / (above > 0 ? .085 : .008)) * exp(-late / .05) * line.strength;
}

/// A melody is a trail across the sky, thin and fading behind its head.
static float melodyAt(float v, float2 cell, float2 p, LookLine line, device const StagePathPoint *path, constant PixelUniforms &u) {
    const float tall = .030;
    float s = line.phase + (p.x - u.head) / u.loop, old = (u.head - p.x) / (u.head + u.middle.x * u.pixel.x);
    StagePathPoint at = pathAt(path, s, line.row), head = pathAt(path, line.phase - 2.0 / StagePathLength, line.row);
    float up = (pathAt(path, s + .003, line.row).height - pathAt(path, s - .003, line.row).height) * tall / (.006 * u.loop);
    float above = p.y - at.height * tall - line.place, away = abs(above) / u.pixel.y / sqrt(1 + min(up * up, 9.0));
    float ink = line.strength * max(at.light * (1 - .45 * old), at.heat) * (1 - smoothstep(.7, 1.0, old));
    if (line.isVoice) v = max(v, curtainAt(p, above, s, line, path, u) * (1 - smoothstep(.7, 1.0, old)));
    if (old >= 0 && away < (mix(1.05, .58, smoothstep(0.0, .22, old)) + at.heat * .35) * line.width) {
        v = v > .58 ? mix(v, .26, min(1.0, ink * 1.2)) : max(v, ink);                       // dark where it crosses the moon
    }
    float2 dot = abs(cell - floor(float2(u.head, head.height * tall + line.place) / u.pixel));
    return dot.x + dot.y < 2.5 ? max(v, line.strength * min(1.0, head.width * 1.2)) : v;
}

/// Sparks are plus signs, larger the harder the note.
static float starAt(float2 cell, constant PixelUniforms &u) {
    float v = 0;
    for (int i = 0; i < u.starCount; i++) {
        float2 away = abs(cell - u.stars[i].xy);
        float reach = u.stars[i].z * 4.2, most = max(away.x, away.y);
        if (min(away.x, away.y) < .5 && most <= reach) v = max(v, min(1.0, u.stars[i].z * 1.5) * (1 - most / (reach + 1)));
    }
    return v;
}

/// A voice stands on the horizon as columns of light, newest in the middle. The agent runs along it.
static float voiceAt(float v, float2 cell, float2 p, constant PixelUniforms &u) {
    v *= mix(1.0, .22, u.listen);
    int place = int(floor(abs(cell.x + .5))), bar = place / 4;
    if (place % 4 != 3 && bar < PixelBarCount) {
        float tall = u.bars[bar], y = p.y > 0 ? p.y : -p.y * 1.25, up = y / max(tall, .001);
        float light = p.y > 0 ? mix(1.0, .55, up) : .34 * (1 - up);
        v = max(v, u.listen * step(y, tall) * light * (1 - smoothstep(8.0, float(PixelBarCount), float(bar))));
    }
    float away = abs(p.x - u.spot), tail = exp(-away / (p.x < u.spot ? .34 : .012));
    return v + u.think * (tail * exp(-abs(p.y) / (.004 + .012 * tail)) * 1.1 + .30 * exp(-away / .10) * exp(-abs(p.y) / .06) + .22 * exp(-abs(p.y) / .004));
}

fragment float4 pixelFragment(ScreenVertex v [[stage_in]], constant PixelUniforms &u [[buffer(LookBufferUniforms)]],
                              device const LookLine *lines [[buffer(LookBufferLines)]], device const StagePathPoint *path [[buffer(LookBufferPath)]]) {
    int2 id = int2(v.position.xy);
    float2 cell = float2(id) - u.middle, p = (cell + .5) * u.pixel;
    float away = distance(p, u.disc[1].xy) * u.runs - u.front, grow = 0;
    int isNew = away < (.5 - chance(id.x, id.y, 5)) * u.scatter;
    float4 disc = u.disc[isNew];
    PixelAir air = u.air[isNew];
    float r = distance(p, disc.xy);
    for (int i = 0; i < u.kickCount; i++) grow += u.kicks[i].y * bump((r - u.kicks[i].x) / .030);

    float light = cell.y >= 0 ? skyAt(cell, p, r, grow, disc, air, u) : seaAt(p, r, disc, air, u);
    light = max(light, linkAt(cell, u));
    for (int i = 0; i < u.lineCount; i++) light = melodyAt(light, cell, p, lines[i], path, u);
    light = max(light, starAt(cell, u));
    if (u.listen > .004 || u.think > .004) light = voiceAt(light, cell, p, u);

    // Pixels grow where a kick passes, and make themselves small where the new light does.
    return float4(light, isNew, 1 + .26 * grow - .72 * u.runs * bump(away / .045), 1);
}

// MARK: - Wall

/// Every pixel is a small square lamp with a dark gap around it.
fragment float4 pixelWallFragment(ScreenVertex v [[stage_in]], constant PixelUniforms &u [[buffer(LookBufferUniforms)]], texture2d<float> drawing [[texture(0)]]) {
    float2 at = float2(v.position.x - u.corner, u.height - v.position.y) / u.cell, cell = floor(at), away = abs(at - cell - .5);
    float4 pixel = drawing.read(uint2(cell));
    int shade = int(clamp(floor(saturate(pixel.x) * (PixelShadeCount - 1) + dither(cell) * .985), 0.0, float(PixelShadeCount - 1)));
    if (shade == 0) return float4(0, 0, 0, 1);

    float side = .5 * clamp(mix(.74, .90, shade / 6.0) * pixel.z, .12, 1.0), soft = .5 / u.cell.y;
    float outside = squareAt(away, side, min(.16, side));
    float3 color = u.shades[(pixel.y > .5 ? PixelShadeCount : 0) + shade];
    return float4(color * (1 - smoothstep(-soft, soft, outside)) * (1.10 - 1.4 * dot(away, away)), 1);
}
