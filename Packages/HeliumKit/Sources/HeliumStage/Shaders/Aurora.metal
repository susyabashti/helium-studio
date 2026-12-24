// Aurora: the song as one curtain of light over black water.
//
// The middle of the curtain is now. Light is born there and travels outward to both sides until it reaches the horizon, so what hangs in
// front of you is the last few seconds of music. Height is pitch: the drums burn along the hem, the arpeggio glitters near the top, and
// a melody is one bright line drawn across the cloth.
//
// All heights go up from the water. A picture has its first row on top, so where one is read, that is turned round.

#include "Shared.h"

constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);
constexpr sampler endless(filter::linear, mip_filter::linear, address::repeat);

/// How much higher a melody gets with every row.
constant float auroraRow = .034;

/// Which moment a melody shows, `ago` as a part of the length of the cloth. Both halves of it meet in the middle, where it goes round a
/// small bend instead of a corner.
static float momentAt(float ago, float phase, constant AuroraUniforms &u) {
    const float bend = .009;
    return phase - (sqrt(ago * ago + bend * bend) - bend) * AURORA_REACH / u.loop;
}

// MARK: - The light on the cloth

struct AuroraSpot {
    float4 position [[position]];
    float2 at;                  // how many seconds ago, and how high
    uint index [[flat]];
};

/// One corner of a rectangle on the cloth.
static AuroraSpot spotAt(uint vertexID, float2 from, float2 to, uint index) {
    float2 at = mix(from, to, float2(vertexID % 2, vertexID / 2));
    return { float4(at / float2(AURORA_REACH, AURORA_TALL) * 2 - 1, .5, 1), at, index };
}

vertex AuroraSpot auroraNoteVertex(uint vertexID [[vertex_id]], uint index [[instance_id]], device const AuroraNote *notes [[buffer(LookBufferInstances)]]) {
    AuroraNote note = notes[index];
    return spotAt(vertexID, float2(max(note.age - note.length - note.fall * 4, 0.0), note.height - .02), float2(note.age + .05, note.height + note.tail * 5.2), index);
}

/// A note lights rays that stand on its height. They are brightest where they begin, and cool as they climb.
fragment float4 auroraNoteFragment(AuroraSpot v [[stage_in]], device const AuroraNote *notes [[buffer(LookBufferInstances)]]) {
    AuroraNote note = notes[v.index];
    float since = note.age - v.at.x, held = min(since, note.length), y = v.at.y - note.height, up = max(y, 0.0);
    float light = (1 - exp(-max(since, 0.0) / note.rise)) * mix(1.0, exp(-held * 2.4), note.held) * exp(-max(since - note.length, 0.0) / note.fall);
    float tail = note.tail * (.55 + .45 * exp(-held * 3)), rays = exp(-up / tail) * smoothstep(-.016, .010, y) + .55 * exp(-y * y / 1.6e-4);
    return float4(mix(note.color, note.cooled, smoothstep(0.0, 2.6, up / tail)) * rays * light * (1 + note.flash * exp(-max(since, 0.0) * 8)), 1);
}

vertex AuroraSpot auroraGlowVertex(uint vertexID [[vertex_id]], uint index [[instance_id]]) {
    return spotAt(vertexID, 0, float2(AURORA_REACH, AURORA_TALL), index);
}

/// A melody lights the cloth above it, and a voice does so a little. The line itself is drawn onto the cloth later, so that it stays one
/// clean stroke.
fragment float4 auroraGlowFragment(AuroraSpot v [[stage_in]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]],
                                   device const LookLine *lines [[buffer(LookBufferLines)]], device const StagePathPoint *path [[buffer(LookBufferPath)]]) {
    LookLine line = lines[v.index];
    StagePathPoint point = pathAt(path, momentAt(v.at.x / AURORA_REACH, line.phase, u), line.row);
    float y = v.at.y - line.place - point.height * auroraRow;
    float light = point.light * line.strength * (line.isVoice ? .3 : 1.0);
    return float4(line.color * light * (.20 * exp(-max(y, 0.0) / .24) * smoothstep(-.02, .02, y) + .10 * exp(-y * y / 1.6e-3)), 1);
}

/// Streaks: noise that hardly changes with height, and comes again at the end of the cloth.
static float streaks(float2 at, float3 counts, float3 shares, float number) {
    float y = at.y * 8, row = floor(y), light = 0;
    for (int i = 0; i < 3; i++) {
        float x = at.x * counts[i], cell = floor(x), way = smoothstep(0.0, 1.0, x - cell);
        float4 corners = float4(cell, cell + 1, cell, cell + 1), rows = wrapped(row, 8) + float4(0, 0, 1, 1);
        float4 chance = fract(sin((corners - counts[i] * floor(corners / counts[i])) * 127.1 + (rows - 8 * floor(rows / 8)) * 311.7 + (number + i) * 74.7) * 43758.5453);
        light += shares[i] * mix(mix(chance.x, chance.y, way), mix(chance.z, chance.w, way), y - row);
    }
    return saturate((light - .5) * 2.4 + .5);
}

/// The rays that stand in the cloth, broad ones and fine ones. They are drawn once.
fragment float4 auroraRaysFragment(ScreenVertex v [[stage_in]]) {
    return float4(streaks(v.uv, float3(24, 61, 131), float3(.5, .3, .2), 1), streaks(v.uv, float3(97, 211, 467), float3(.25, .4, .35), 5), 0, 1);
}

// MARK: - The cloth

/// Where a place is in the picture. Whoever looks stands low over the water. The lens is shifted up and not tilted, so the curtain
/// hangs straight.
static float4 seenAt(float3 place, constant AuroraUniforms &u) {
    float3 p = place - u.eye;
    float away = -dot(p.xz, u.facing), x = dot(p.xz, float2(u.facing.y, -u.facing.x)) / u.lens.x, y = p.y / u.lens.y - u.raised * away;
    if (u.isBelow > 0) y = y / AURORA_BELOW_TALL + away * ((1 - 2 * AURORA_BELOW_FROM) / AURORA_BELOW_TALL - 1);
    return float4(x, y, away - .05, away);
}

/// Only in the middle of what the cloth really covers of a pixel. A fold seen edge-on would hand over places beyond its ends otherwise.
struct AuroraVertex {
    float4 position [[position]];
    float side [[centroid_perspective]];    // from -1 at one end to 1 at the other
    float height [[centroid_perspective]];
    float3 normal [[centroid_perspective]];
    float3 place [[centroid_perspective]];
    float2 steps;                           // side and height again, in the middle of the whole pixel: these change evenly from one to the next
    int sheet [[flat]];
};

/// The cloth at one of the edges between its strips, `up` from its hem at 0 to its top at 1.
struct AuroraCloth { float3 place, normal; };

static AuroraCloth clothAt(AuroraEdge edge, float up, AuroraSheet sheet, constant AuroraUniforms &u) {
    float3 hangs = mix(edge.foot, edge.top, up * up * (1.4 - .4 * up));
    float2 normal = float2(sin(hangs.z), cos(hangs.z)), at = hangs.xy + normal * sheet.forward - float2(0, sheet.back);
    return { float3(at.x, (up * AURORA_TALL + sheet.up) * (1 - 2 * u.isBelow), at.y), float3(normal.x, 0, normal.y) };
}

/// How squarely the cloth faces whoever looks: 1 or -1 if it does, and 0 where it is seen edge-on.
static float towardAt(float3 place, float3 normal, constant AuroraUniforms &u) { return dot(normalize(normal), normalize(u.eye - place)); }

/// Up to where a layer counts as a fold, and from where on it faces whoever looks.
constant float2 auroraFold = float2(.30, .50);

vertex AuroraVertex auroraVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]],
                                 device const AuroraEdge *edges [[buffer(LookBufferInstances)]]) {
    AuroraVertex v;
    v.sheet = instance / AuroraStripCount;
    AuroraSheet sheet = u.sheets[v.sheet];
    uint strip = instance % AuroraStripCount, index = strip + vertexID % 2;
    float up = powr(float(vertexID / 2) / AuroraRows, 1.25);
    AuroraCloth cloth = clothAt(edges[index], up, sheet, u);
    v.side = edges[index].side;
    v.height = up * AURORA_TALL;
    v.steps = float2(v.side, v.height);
    v.normal = cloth.normal;
    v.place = cloth.place;
    v.position = seenAt(v.place, u);
    // A layer that is dark where it faces whoever looks has no strips there.
    if (sheet.light.y <= 0) {
        float4 toward;
        for (int i = 0; i < 4; i++) {
            AuroraCloth corner = clothAt(edges[strip + i % 2], i / 2, sheet, u);
            toward[i] = towardAt(corner.place, corner.normal, u);
        }
        if (all(toward > auroraFold.y) || all(toward < -auroraFold.y)) v.position = float4(2, 2, 2, 1);
    }
    return v;
}

/// A melody on the cloth, `ago` as a part of its length. How steep it is counts, or it would get thicker where it climbs.
static float3 strokeAt(float ago, float y, float pixel, LookLine line, constant AuroraUniforms &u, device const StagePathPoint *path) {
    const float step = .003;
    float s = momentAt(ago, line.phase, u);
    StagePathPoint point = pathAt(path, s, line.row);
    float rise = (point.height - pathAt(path, s - step, line.row).height) * auroraRow / (step * u.loop) * (AURORA_REACH / AURORA_LONG);
    float away = abs(y - line.place - point.height * auroraRow) / sqrt(1 + rise * rise), width = max(.0038 * line.width, pixel);
    float3 stroke = (line.color * point.light * .8 + float3(1, .95, .98) * point.heat * 1.5) * bump(away / width) * .0038 * line.width / width;
    return (stroke + line.color * point.light * .087 * exp(-away / .018)) * line.strength;
}

fragment float4 auroraFragment(AuroraVertex v [[stage_in]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]],
                               device const LookLine *lines [[buffer(LookBufferLines)]], device const StagePathPoint *path [[buffer(LookBufferPath)]],
                               texture2d<float> notes [[texture(0)]], texture2d<float> rays [[texture(1)]]) {
    AuroraSheet sheet = u.sheets[v.sheet];
    float ago = min(abs(v.side), 1.0), y = clamp(v.height, 0.0, AURORA_TALL), along = v.side * AURORA_LONG;
    float2 pixel = fwidth(v.steps);
    // Where the cloth is seen edge-on, there is more of it. At the very edge of a fold the light runs out, or the edge would be a hard one.
    float toward = abs(towardAt(v.place, v.normal, u)), fold = smoothstep(0.0, .15, toward) / max(toward, .17), front = smoothstep(auroraFold.x, auroraFold.y, toward);
    float bright = mix(sheet.light.x, sheet.light.y, front), melted = mix(sheet.soft.x, sheet.soft.y, front), own = mix(sheet.own.x, sheet.own.y, front);

    // Fine rays stand in the cloth and wander along it, two sets at different speeds.
    float detail = log2(max(pixel.x * AURORA_LONG * .5 * AuroraRaysWidth, 1.0)), lean = y * .022;
    float broad = rays.sample(endless, float2(along * .55 - u.wander.x + lean, .13 + y * .05), level(detail)).r;
    float fine = rays.sample(endless, float2(along * .42 + u.wander.y + lean * 1.3, .61 + y * .04), level(detail)).g;
    float tall = smoothstep(.02, .34, y), rough = smoothstep(0.0, .03, ago);
    float shine = mix(1.0, (.02 + 2.6 * broad * broad * broad + .6 * broad) * (.60 + .80 * fine), .45 + .50 * tall);
    float2 at = float2(ago + sheet.late + ((fine - .5) * .016 + (broad - .5) * .022) * rough, 1 - (y + ((broad - .5) * .10 + (fine - .5) * .02) * tall) / AURORA_TALL);
    float3 light = (notes.sample(soft, at, level(melted)).rgb * .78 + notes.sample(soft, at, level(melted + 3.4)).rgb * .30) * bright * shine;
    light += u.cool * own * exp(-y * 3.4) * (.35 + .9 * broad) * smoothstep(-.005, .012, y);

    if (sheet.lines > 0) for (int i = 0; i < u.lineCount; i++) {
        if (abs(y - lines[i].place) < .36) light += strokeAt(ago, y, pixel.y * .9, lines[i], u, path) * sheet.lines;
    }
    // The agent is a light that runs along the hem, just as bright on every fold.
    float3 agent = float3(1, 1.05, 1.15) * sheet.agent * own * bump((v.side - u.head) * 14) * (2.6 * exp(-y / .040) + .75 * broad * exp(-y / .20)) * (.35 + broad);

    float far = exp(-ago * 1.55) * (1 - smoothstep(.78, 1.0, ago)), top = 1 - smoothstep(.72, 1.0, y / AURORA_TALL);
    float part = smoothstep(u.open, u.open + u.edge, abs(v.place.x));                       // drawn aside to make room for words
    // The last pixel above the hem fades, or the hem would have steps.
    float hem = u.isBelow > 0 ? 1.0 : saturate(v.height / max(pixel.y, 1e-6));
    return float4(min((light * fold + agent) * far * top * part * hem, 24.0), 1);
}

// MARK: - The voice between its halves

struct AuroraVoice {
    float4 position [[position]];
    float2 at;                  // from one end to the other, and across, from -1 to 1
};

static float4 voiceAt(float x, constant AuroraUniforms &u) {
    float3 waves = sin(x * 1.3 * float3(7, 12, 23) + u.hums) * float3(.5, .3, .2);
    float room = 1 - x * x, y = .035 + u.loud * (waves.x + waves.y + waves.z) * room * room;
    return seenAt(float3(x * u.wide, y * (1 - 2 * u.isBelow), .02), u);
}

vertex AuroraVoice auroraVoiceVertex(uint vertexID [[vertex_id]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]]) {
    float tall = u.isBelow > 0 ? 1 / AURORA_BELOW_TALL : 1.0;
    AuroraVoice v;
    v.at = float2(vertexID / 2, vertexID % 2) / float2(AuroraVoiceLength, 1) * 2 - 1;
    v.position = voiceAt(v.at.x, u);
    float4 next = voiceAt(v.at.x + .001, u);
    float2 shape = float2(u.lens.x / u.lens.y * tall, 1), way = normalize((next.xy / next.w - v.position.xy / v.position.w) * shape);
    v.position.xy += float2(-way.y, way.x) / shape * v.at.y * .030 * tall * v.position.w;
    return v;
}

fragment float4 auroraVoiceFragment(AuroraVoice v [[stage_in]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]]) {
    float away = abs(v.at.y), ends = powr(max(1 - v.at.x * v.at.x, 0.0), 1.5);
    return float4(float3(.86, .92, 1.05) * (2.2 * exp(-away * away * 160) + .22 * exp(-away * 7)) * ends * u.voice, 1);
}

// MARK: - The water

/// The way of the light through one point of the picture, before the eye turns. The point goes from 0 at the bottom left to 1.
static float2 rayAt(float2 point, constant AuroraUniforms &u) { return (point * 2 - 1 + float2(0, u.raised)) * u.lens; }

/// How far water draws a light out, as a part of the picture below: a hair by the horizon, and more and more toward your feet.
static float drawn(float2 ray) { return (.0030 + .074 * smoothstep(0.0, .44, -ray.y / sqrt(1 + dot(ray, ray)))) / AURORA_BELOW_TALL; }

/// The first of two steps fills in between those of the second, so even a thin bright line melts instead of repeating.
fragment float4 auroraDrawnFragment(ScreenVertex v [[stage_in]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]], texture2d<float> below [[texture(0)]]) {
    float step = .05 * drawn(rayAt(float2(v.uv.x, AURORA_BELOW_FROM + (1 - v.uv.y) * AURORA_BELOW_TALL), u)), detail = log2(max(step * below.get_height(), 1.0));
    float3 light = 0;
    for (int i = -4; i < 5; i++) light += below.sample(soft, v.uv + float2(0, i * step), level(detail)).rgb * (5 - abs(i));
    return float4(light / 25, 1);
}

/// Water only covers the picture up to the horizon.
vertex ScreenVertex auroraWaterVertex(uint vertexID [[vertex_id]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]]) {
    ScreenVertex v;
    v.uv = float2(vertexID % 2, 1 - (vertexID / 2) * (1 - u.raised) * .5);
    v.position = float4(v.uv.x * 2 - 1, 1 - v.uv.y * 2, .5, 1);
    return v;
}

/// Black water: the curtain upside down, broken by slow ripples and by a ring from every kick.
fragment float4 auroraWaterFragment(ScreenVertex v [[stage_in]], constant AuroraUniforms &u [[buffer(LookBufferUniforms)]], texture2d<float> below [[texture(0)]]) {
    float2 point = float2(v.uv.x, 1 - v.uv.y), ray = rayAt(point, u), slope = 0;
    float3 way = normalize(float3(u.facing.y * ray.x - u.facing.x, ray.y, -u.facing.x * ray.x - u.facing.y));
    if (way.y > -.0012) return 0;
    float away = -u.eye.y / way.y, near = 1 / (1 + away * .55);
    float2 place = (u.eye + way * away).xz;
    const float2 one = float2(.55, .83), two = float2(-.70, .71), three = float2(.20, .98);
    slope += one * cos(dot(place, one) * 9 + u.ripples.x) * .0054 + two * cos(dot(place, two) * 15 + u.ripples.y) * .0040 + three * cos(dot(place, three) * 27 + u.ripples.z) * .0029;
    for (int i = 0; i < u.ringCount; i++) {
        float4 ring = u.rings[i];
        float2 out = place - ring.zw;
        float r = length(out) + 1e-4, x = (r - ring.x) / (.06 + ring.x * .05);
        slope += out / r * ring.y * bump(x) * cos(x * 3.4);
    }

    float wide = drawn(ray), detail = log2(2 + .075 * wide * below.get_height()), side = exp2(detail) / below.get_width(), sum = 0;
    float2 at = float2(point.x + slope.x * .9 * near, 1 - (point.y + slope.y * 1.5 * near - AURORA_BELOW_FROM) / AURORA_BELOW_TALL);
    float3 light = 0;
    for (int i = -4; i < 5; i++) {
        float step = i / 4.0, share = exp(-3 * step * step);
        light += below.sample(soft, at + float2((i % 2 == 0 ? -.5 : .5) * side, step * wide), level(detail)).rgb * share;
        sum += share;
    }
    // It gets dark toward your feet, so that nothing bright is cut off there.
    return float4(light / sum * (.03 + .97 * powr(1 - saturate(-way.y), 5.0)) * mix(.12, 1.0, smoothstep(0.0, .20, point.y)), 0);
}
