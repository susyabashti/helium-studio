// Bloom: the song as a flower woven from points of light.
//
// Sound opens at the heart and travels out through the petals, so the flower is always the last few seconds of the song.
// Every point has a number, and where it is follows from that. `u` goes from the heart, 0, to the tips, 1.

#include "Shared.h"

struct BloomPoint {
    float4 position [[position]];
    float size [[point_size]];
    float width [[flat]];
    float3 color [[flat]];
};

/// One layer of the weave: a wave round the flower that winds as it goes out, and a finer one that winds against it.
static float2 petal(BloomShape shape, float u, float angle, float side) {
    float wave = shape.petals * angle + side * shape.twist * u + shape.turn;
    float fine = shape.weave * angle - side * shape.twist * .7 * u - shape.turn * 1.3;
    return (float2(cos(wave), sin(wave)) + float2(cos(fine), sin(fine)) * .22) * shape.width;
}

struct BloomSpot {
    float3 place;
    float hit, stab;        // how hard a kick and a piano chord pass through it right now
    float grown;            // 1 where the new shape has replaced the old one
};

/// The flower sinks while its petals stand up, so they stay in the picture.
constant float sinking = .22;

static BloomSpot spotAt(float u, float angle, float side, constant BloomUniforms &b) {
    BloomSpot spot = { 0, 0, 0, smoothstep(0.0, 1.0, (b.front - u) / .34) };
    for (int i = 0; i < b.kickCount; i++) spot.hit += b.kicks[i].y * bump((u - b.kicks[i].x) / .055);
    for (int i = 0; i < b.stabCount; i++) spot.stab += b.stabs[i].y * bump((u - b.stabs[i].x) / .085);

    float reach = smoothstep(0.0, .42, u) * mix(.55, 1.0, u) * (1 - b.open * .93), away = smoothstep(0.0, .16, u);
    float2 wave = mix(petal(b.old, u, angle, side), petal(b.shape, u, angle, side), spot.grown) * reach;
    float r = mix(b.heart, b.tips * (1 - .26 * b.fold), pow(u, 1.38)) + wave.x * (1 + .35 * spot.stab) * (1 - .35 * max(b.fold, 0.0)) + spot.hit * .018 * away;
    r += b.voice * (1 - u) * (.55 * sin(angle * 5 + b.time * 3.1) + .30 * sin(angle * 9 - b.time * 4.7) + .15 * sin(angle * 17 + b.time * 6.3));
    float height = side * .10 * sin(M_PI_F * pow(u, .7)) * (1 - .8 * b.open) + wave.y * .62 + (.16 + .44 * b.fold) * u * u - sinking * b.fold;
    height += (spot.hit * .075 + spot.stab * .05 * side) * away * (1 - b.open);
    spot.place = float3(cos(angle) * r, sin(angle) * r, height);
    return spot;
}

/// A point that is smaller than a pixel is drawn as large as one, and darker instead.
static BloomPoint point(float4 position, float size, float least, float blur, float3 color) {
    BloomPoint v;
    v.position = position;
    v.width = max(least, size) + blur + 1;
    v.size = v.width;
    float share = size / (v.width - 1);
    v.color = color * share * share;
    return v;
}

/// Where a point goes when the flower becomes the timeline. `u` goes from the top to the bottom, and the angle from the left to the right,
/// with a cut at the back of the flower.
struct BloomFlight { float2 place; float3 light; float way; };

static BloomFlight flightOf(float u, float angle, float side, constant BloomUniforms &b) {
    float along = turned(angle + b.turn + M_PI_2_F) / M_PI_F, row = saturate(u + .25 * side / BloomRings) * b.laneCount;
    int index = min(int(row), b.laneCount - 1);
    BloomLane lane = b.lanes[index];
    float down = row - index, late = .30 * abs(along) + .16 * u;
    BloomFlight flight;
    flight.place = float2(b.along.x + along * b.along.y, lane.middle + (1 - 2 * down) * lane.reach);
    flight.way = smoothstep(0.0, 1.0, saturate((b.way - late * .62) / .56));
    float ends = smoothstep(1.0, .97, abs(along)) * smoothstep(0.0, .08, down) * smoothstep(1.0, .92, down);
    flight.light = lane.color * ends * .24;
    return flight;
}

vertex BloomPoint bloomPetalVertex(uint vertexID [[vertex_id]], constant BloomUniforms &b [[buffer(LookBufferUniforms)]]) {
    int layer = vertexID / (BloomRings * BloomRound), index = vertexID % (BloomRings * BloomRound), column = index % BloomRound;
    float side = layer == 0 ? 1 : -1;
    // Points drift out slowly, and the music moves through them faster.
    float place = float(index / BloomRound), ring = place - floor(b.roll), u = (place + fract(b.roll)) / BloomRings;
    float angle = (column + .5 * wrapped(ring, 2)) / BloomRound * fullTurn;
    BloomSpot spot = spotAt(u, angle, side, b);
    float4 position = b.viewProjection * float4(spot.place, 1);

    float edge = smoothstep(0.0, .022, u) * (1 - smoothstep(.62, 1.0, u)), core = exp(-u * 7.5);
    float3 color = mix(side > 0 ? b.color[2] : b.color[3], side > 0 ? b.color[0] : b.color[1], spot.grown);
    float seam = spot.grown * (1 - spot.grown) * 4 * step(b.front, 1.4);                    // the edge of a new shape is lit as it passes
    float3 light = color * (b.light + .95 * core * b.core + seam * .8);
    light += mix(color, float3(.62, .72, 1), .45) * (core * .10 * b.core + spot.hit * (.22 + .5 * exp(-u * 1.6)) * smoothstep(0.0, .10, u));
    light += mix(color, float3(.55, .95, 1), .6) * spot.stab * 1.5;

    // Hats and tambourines glitter at the tips.
    float2 seed = fract(float2(ring * 7 + side, column) * float2(.1031, .1130));
    seed += dot(seed, seed.yx + 33.33);
    float glitter = smoothstep(1 - b.glint, 1.0, fract(fract((seed.x + seed.y) * seed.x) * 7.13 + b.glintTime)) * smoothstep(.25, .85, u);
    light += float3(.75, .88, 1) * glitter * b.glintLight;

    // The arpeggio climbs a spiral.
    float size = mix(.0036, .0148, pow(u, .75)) * (1 + .30 * spot.hit - .12 * glitter);
    for (int i = 0; i < b.sparkCount; i++) {
        float4 spark = b.sparks[i];
        float2 away = float2(turned(angle - spark.y) * mix(.35, 1.0, u), (u - spark.x) * 1.15);
        float near = exp(-dot(away, away) / .0011) * spark.z * (side > 0 ? 1 : .15);
        light += float3(.72, .90, 1) * near * 3.4;
        size *= 1 + .75 * min(1.0, near);
    }
    float behind = turned(angle - b.head);
    light += float3(1, 1.04, 1.12) * b.think * exp(-behind * behind * (behind > 0 ? 70 : 2.2)) * exp(-u * 8);

    float kept = wrapped(ring, 4) < .5 && column % 2 == 0 ? 1 : 1 - b.thin, pixels = size * b.lens / position.w, blur = abs(position.w - b.focus) * b.blur * b.lens / position.w;
    light *= edge * (side > 0 ? 1 : .72) * kept;
    if (b.way > 0) {
        BloomFlight flight = flightOf(u, angle, side, b);
        // It flies in a small arc, not all of them to the same side.
        float2 from = position.xy / position.w, way = flight.place - from, arc = float2(-way.y, way.x) * .22 * side * sin(M_PI_F * flight.way);
        position.xy = (mix(from, flight.place, flight.way) + arc) * position.w;
        pixels = mix(pixels, b.grain, flight.way);
        blur *= 1 - flight.way;
        light = mix(light, flight.light, flight.way);
    }
    return point(position, pixels, 1.4, blur, light);
}

/// Beyond the petals the same points go on, faint and wide, and every kick runs out through them.
vertex BloomPoint bloomFieldVertex(uint vertexID [[vertex_id]], constant BloomUniforms &b [[buffer(LookBufferUniforms)]]) {
    float place = float(vertexID / BloomFieldRound), ring = place - floor(b.fieldRoll), v = (place + fract(b.fieldRoll)) / BloomFieldRings;
    float angle = (vertexID % BloomFieldRound + .5 * wrapped(ring, 2)) / BloomFieldRound * fullTurn, wave = 0;
    for (int i = 0; i < b.kickCount; i++) wave += b.kicks[i].z * bump((v * 2.2 + .75 - b.kicks[i].x * 1.25) / .12);
    float r = 1.02 + 3.9 * v * v + .9 * v;
    float4 position = b.viewProjection * float4(cos(angle) * r, sin(angle) * r, -.10 - .35 * v + wave * .10, 1);
    float3 light = float3(.30, .38, .85) * (.10 + .9 * wave) * b.fieldLight * smoothstep(.4, 0.0, b.way) * smoothstep(0.0, .12, v) * (1 - smoothstep(.45, 1.0, v));
    return point(position, .0085 * b.lens / position.w, 1.5, 0, light);
}

/// A melody is one thread, laid over the flower. Pitch is how far out it runs.
vertex BloomPoint bloomThreadVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]],
                                    constant BloomUniforms &b [[buffer(LookBufferUniforms)]],
                                    device const LookLine *lines [[buffer(LookBufferLines)]],
                                    device const StagePathPoint *path [[buffer(LookBufferPath)]]) {
    LookLine line = lines[instance];
    float along = float(vertexID) / BloomThreadLength, angle = along * fullTurn - M_PI_2_F;
    StagePathPoint at = pathAt(path, line.phase - along, line.row);
    float r = line.place + at.height * .055;
    BloomPoint v;
    v.position = b.viewProjection * float4(cos(angle) * r, sin(angle) * r, .17 + .05 * sin(angle * 3 + line.phase * fullTurn) - sinking * b.fold, 1);
    v.width = max(1.6, .0125 * line.width * b.lens / v.position.w) + 1;
    v.size = v.width;
    v.color = (line.color * at.light * .85 + float3(1, .95, 1) * at.heat * 1.1) * line.strength;
    return v;
}

fragment half4 bloomFragment(BloomPoint v [[stage_in]], float2 at [[point_coord]]) {
    float away = distance(at, float2(.5)) * v.width;
    return half4(half3(v.color * (1 - smoothstep(v.width * .5 - 1.3, v.width * .5, away))), 0);
}
