// The stage: glass, light and a black mirror.
//
// Every track is a strip of glass that lies along one curve. Bent all the way round, the strips nest
// into a ring, with pitch standing up as height. Straightened out and turned to face you, the same
// strips are the tracks of a timeline. `unroll` moves between the two.
//
// Everything is light, so everything is drawn additively and nothing needs a depth test. Highlights are often
// thinner than a pixel, so glass, notes and lines are shaded for each sample rather than once per pixel.

#include <metal_stdlib>
#include "../../HeliumStageTypes/include/HeliumStageTypes.h"
using namespace metal;

constant float halfPi = M_PI_2_F;
constant float3 white = float3(1, .965, .94);

// MARK: - Geometry

// Local space: x right, y away from you, z up, when the ring lies flat. The needle is at the front.
struct Spot {
    float2 point, normal;   // on the plane
    float3 up, out;         // up the strip, and out of its face
};

static Spot spotAt(float s, float offset, constant StageUniforms &u) {
    float k = max(1 - u.unroll, 1e-4) / STAGE_RADIUS, angle = k * s * u.length, h = sin(angle * .5);
    Spot spot;
    spot.normal = float2(sin(angle), -cos(angle));
    spot.point = float2(sin(angle) / k, 2 * h * h / k - STAGE_RADIUS * (1 - u.unroll)) + spot.normal * offset;
    float tilt = u.unroll * halfPi;
    spot.up = float3(-spot.normal * sin(tilt), cos(tilt));
    spot.out = float3(spot.normal * cos(tilt), sin(tilt));
    return spot;
}

/// How much a length along the curve shrinks or grows on a lane that is `offset` away from it.
static float laneScale(float offset, constant StageUniforms &u) {
    return u.length * mix((STAGE_RADIUS + offset) / STAGE_RADIUS, 1, u.unroll);
}

/// To world space. The reflection is the same thing upside down, disturbed by the ripples.
static float3 place(float3 local, constant StageUniforms &u, thread float &fade) {
    float3 world = u.ring * local + u.lift;
    fade = 1;
    if (u.mirrored > .5) {
        float r = length(world.xz), height = world.y, wave = 0;
        for (int i = 0; i < StageRippleCount; i++) {
            float x = (r - u.ripples[i].x) / u.ripples[i].z;
            wave += u.ripples[i].y * sin(x * 3.2) * exp(-x * x);
        }
        world.y = -height + wave * .045;
        world.xz *= 1 + wave * .012;
        fade = u.wet * exp(-max(height, 0.0) * 1.55);
    }
    fade *= exp(-max(distance(world, u.eye) - u.fog.x, 0.0) * u.fog.y);
    return world;
}

static float3 turn(float3 normal, constant StageUniforms &u) {
    normal = u.ring * normal;
    if (u.mirrored > .5) normal.y = -normal.y;
    return normal;
}

static float facing(float3 normal, float3 world, constant StageUniforms &u) {
    return abs(dot(normalize(normal), normalize(u.eye - world)));
}

// MARK: - Glass

struct GlassVertex {
    float4 position [[position]];
    float3 normal [[sample_perspective]];
    float3 world [[sample_perspective]];
    float s [[sample_perspective]];
    float across [[sample_perspective]];
    float strength;
    float lane [[flat]];
    float low [[flat]];     // 1 on the ring and in a closed lane, and less the taller the glass of an open one is
};

static float squarish(float x) { return sign(x) * pow(abs(x), .42); }

vertex GlassVertex glassVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]],
                               constant StageUniforms &u [[buffer(StageBufferUniforms)]],
                               device const float2 *mesh [[buffer(StageBufferMesh)]],
                               device const StageGlass *strips [[buffer(StageBufferInstances)]]) {
    float2 m = mesh[vertexID];
    StageGlass strip = strips[instance];
    Spot spot = spotAt(m.x, strip.offset, u);
    float c = cos(m.y), s = sin(m.y);
    float3 local = float3(spot.point, strip.height) + spot.up * squarish(s) * strip.halfHeight + spot.out * squarish(c) * u.thickness;
    float3 normal = spot.up * sign(s) * pow(abs(s), 1.6) / strip.halfHeight * u.thickness * 2 + spot.out * sign(c) * pow(abs(c), 1.6);

    GlassVertex v;
    float fade;
    v.world = place(local, u, fade);
    v.position = u.viewProjection * float4(v.world, 1);
    v.normal = turn(normalize(normal), u);
    v.s = m.x;
    v.across = squarish(s);
    v.lane = strip.lane;
    v.low = mix(1.0, min(.085 / strip.halfHeight, 1.0), u.unroll);
    float ends = mix(1.0, smoothstep(.5, .494, abs(m.x)), smoothstep(.5, 1.0, u.unroll));
    v.strength = strip.alpha * ends * fade;
    return v;
}

/// The light in a lane, `s` turns from the front.
static float3 laneLight(device const float4 *light, float s, float lane) {
    float x = fract(s + .5) * StageLightWidth - .5;
    int row = clamp(int(lane), 0, StageLightRows - 1) * StageLightWidth, i = int(floor(x));
    int a = (i + StageLightWidth) % StageLightWidth, b = (i + 1) % StageLightWidth;
    return mix(light[row + a].rgb, light[row + b].rgb, x - floor(x));
}

fragment half4 glassFragment(GlassVertex v [[stage_in]],
                             constant StageUniforms &u [[buffer(StageBufferUniforms)]],
                             device const float4 *light [[buffer(StageBufferLight)]]) {
    float3 N = normalize(v.normal), V = normalize(u.eye - v.world), R = reflect(-V, N);
    float rim = pow(1 - abs(dot(N, V)), 4);
    float key = pow(saturate(dot(R, normalize(float3(-.35, .88, .30)))), 40);
    float fill = pow(saturate(dot(R, normalize(float3(.85, .35, -.25)))), 24);
    // Light leaves glass through its edges. They stay as thin as they are when a lane opens.
    float edge = smoothstep(1 - .14 * v.low, 1 - .015 * v.low, abs(v.across));

    float3 c = float3(.66, .74, .90) * (rim * .030 + key * .085 + fill * .035 + edge * .0075) * u.sheen;
    c += laneLight(light, v.s, v.lane) * (edge * .085 + rim * .040 + .0035 * v.low);
    c += (laneLight(light, v.s, v.lane - 1) + laneLight(light, v.s, v.lane + 1)) * (edge * .018 + rim * .022);
    return half4(half3(c * v.strength), 0);
}

// MARK: - Notes

// Light starts at the needle and cools as it turns away, so brightness is only a question of how long
// ago this point passed under it. A new track is therefore written, not faded in.
struct NoteVertex {
    float4 position [[position]];
    float3 normal [[sample_perspective]];
    float3 world [[sample_perspective]];
    float s [[sample_perspective]];
    float fade;
    uint instance [[flat]];
};

vertex NoteVertex noteVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]],
                             constant StageUniforms &u [[buffer(StageBufferUniforms)]],
                             device const float2 *mesh [[buffer(StageBufferMesh)]],
                             device const StageNote *notes [[buffer(StageBufferInstances)]]) {
    float2 m = mesh[vertexID];
    device const StageNote &note = notes[instance];
    float scale = laneScale(note.offset, u), body = max(note.halfLength * scale - note.radius, 0.0);
    float along = abs(m.x), side = m.x < 0 ? -1 : 1;
    float cap = saturate((along - .6) / .4) * halfPi;       // the last part of the mesh is the rounded end
    float reach = along < .6 ? body * (along / .6) : body + note.radius * sin(cap);

    NoteVertex v;
    v.s = note.position + side * reach / scale;
    Spot spot = spotAt(v.s, note.offset, u);
    float3 N = spot.up * cos(m.y) + spot.out * sin(m.y), T = float3(-spot.normal.y, spot.normal.x, 0) * side;
    v.world = place(float3(spot.point, note.height) + spot.up * note.row + N * note.radius * cos(cap), u, v.fade);
    v.position = u.viewProjection * float4(v.world, 1);
    v.normal = turn(normalize(N * cos(cap) + T * sin(cap)), u);
    v.instance = instance;
    return v;
}

fragment half4 noteFragment(NoteVertex v [[stage_in]],
                            constant StageUniforms &u [[buffer(StageBufferUniforms)]],
                            device const StageNote *notes [[buffer(StageBufferInstances)]]) {
    if (u.unroll > .002 && abs(v.s) > .5) discard_fragment();       // a note across the seam is drawn at both ends
    device const StageNote &note = notes[v.instance];

    float age = fract(u.needle - v.s) * u.loop;                     // seconds since this point was under the needle
    float written = abs(note.written), seen = 1 - smoothstep(written - .02, written + .02, age);
    if (note.written < 0) seen = 1 - seen;

    float organ = age < note.spin ? 1 : 0;                          // a Leslie you can see turning
    float spin = mix(1, .60 + .40 * sin(v.s * 190 - u.time * 13.2) + .16 * sin(v.s * 41 + u.time * 2.3), organ);
    float cool = note.cool * (exp(-age * 2.6) + .34 * exp(-age * .62)) * u.live;
    float hot = note.hot * exp(-age * 5.5) * u.live + note.flash * 1.1;
    float ahead = exp(-(u.loop - age) * 3.2) * .5 * u.live;         // it warms just before it arrives

    float face = facing(v.normal, v.world, u);
    float3 c = note.color * (cool * spin + u.rest * note.strength * (1 + ahead * 6) + note.flash) * (.24 + .76 * pow(face, 1.3));
    c += white * hot * pow(face, 2.8) * spin;
    return half4(half3(c * seen * v.fade * note.strength), 0);
}

// MARK: - Lines

struct LineVertex {
    float4 position [[position]];
    float3 normal [[sample_perspective]];
    float3 world [[sample_perspective]];
    float light, heat, fade;
    uint instance [[flat]];
};

/// A ring goes on where it began. The timeline has two ends, and neither of them shows what is at the other one.
static StagePathPoint pathAt(device const StagePathPoint *path, float s, float row, bool hasEnds) {
    float x = hasEnds ? clamp(s * StagePathLength - .5, 0., StagePathLength - 1.) : fract(s) * StagePathLength - .5, t = x - floor(x);
    int start = int(row) * StagePathLength, i = int(floor(x));
    StagePathPoint a = path[start + (i + StagePathLength) % StagePathLength], b = path[start + (i + 1) % StagePathLength];
    return { mix(a.height, b.height, t), mix(a.light, b.light, t), mix(a.width, b.width, t), mix(a.heat, b.heat, t) };
}

vertex LineVertex lineVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]],
                             constant StageUniforms &u [[buffer(StageBufferUniforms)]],
                             device const float2 *mesh [[buffer(StageBufferMesh)]],
                             device const StageLine *lines [[buffer(StageBufferInstances)]],
                             device const StagePathPoint *path [[buffer(StageBufferPath)]]) {
    float2 m = mesh[vertexID];
    StageLine line = lines[instance];
    bool hasEnds = u.unroll > .999 && line.sideways == 0;
    auto center = [&](float s) {
        Spot spot = spotAt(s, line.offset, u);
        float3 axis = mix(spot.up, float3(spot.normal, 0), line.sideways);
        return float3(spot.point, line.height) + axis * pathAt(path, s + line.phase, line.row, hasEnds).height;
    };
    const float step = .0014;
    StagePathPoint point = pathAt(path, m.x + line.phase, line.row, hasEnds);
    Spot spot = spotAt(m.x, line.offset, u);
    float3 out = mix(spot.out, spot.up, line.sideways), along = normalize(center(m.x + step) - center(m.x - step));
    float3 normal = normalize(cross(out, along)) * cos(m.y) + out * sin(m.y);

    LineVertex v;
    v.world = place(center(m.x) + normal * line.radius * (.22 + .78 * point.width), u, v.fade);
    v.position = u.viewProjection * float4(v.world, 1);
    v.normal = turn(normal, u);
    v.light = point.light;
    v.heat = point.heat;
    v.instance = instance;
    return v;
}

fragment half4 lineFragment(LineVertex v [[stage_in]],
                            constant StageUniforms &u [[buffer(StageBufferUniforms)]],
                            device const StageLine *lines [[buffer(StageBufferInstances)]]) {
    StageLine line = lines[v.instance];
    float face = facing(v.normal, v.world, u);
    float3 c = line.color * v.light * (.25 + .75 * face) + white * v.heat * pow(face, 2.4);
    return half4(half3(c * line.gain * v.fade), 0);
}

// MARK: - Sparks

struct SparkVertex {
    float4 position [[position]];
    float size [[point_size]];
    float3 color [[flat]];
};

vertex SparkVertex sparkVertex(uint vertexID [[vertex_id]],
                               constant StageUniforms &u [[buffer(StageBufferUniforms)]],
                               device const StageSpark *sparks [[buffer(StageBufferInstances)]]) {
    StageSpark spark = sparks[vertexID];
    float3 world = spark.position;
    float fade = 1;
    if (u.mirrored > .5) {
        fade = u.wet * exp(-world.y * 1.55);
        world.y = -world.y;
    }
    SparkVertex v;
    v.position = u.viewProjection * float4(world, 1);
    v.size = clamp(spark.size * u.pointScale * (6 / v.position.w), 1.0, 14.0 * max(u.pointScale, 1.0));
    v.color = spark.color * fade;
    return v;
}

fragment half4 sparkFragment(SparkVertex v [[stage_in]], float2 point [[point_coord]]) {
    float2 q = point * 2 - 1;
    float light = saturate(1 - dot(q, q));
    return half4(half3(v.color * light * light), 0);
}

// MARK: - The floor

// Black water. Each kick sends one ripple across it.
struct PoolVertex {
    float4 position [[position]];
    float2 floor;
};

vertex PoolVertex poolVertex(uint vertexID [[vertex_id]], constant StageUniforms &u [[buffer(StageBufferUniforms)]]) {
    PoolVertex v;
    v.floor = float2(vertexID & 1 ? 7 : -7, vertexID & 2 ? 7 : -7);
    v.position = u.viewProjection * float4(v.floor.x, 0, v.floor.y, 1);
    return v;
}

fragment half4 poolFragment(PoolVertex v [[stage_in]], constant StageUniforms &u [[buffer(StageBufferUniforms)]]) {
    float r = length(v.floor), light = 0;
    float3 V = u.eye - float3(v.floor.x, 0, v.floor.y);
    float grazing = length(V.xz) / max(length(V), 1e-3);                                // brighter at a grazing angle
    float front = dot(v.floor / max(r, 1e-4), normalize(u.eye.xz + float2(0, 1e-4)));   // 1 under the needle, -1 behind
    float lit = (.16 + .84 * exp((front - 1) * 1.5)) * exp(-max(r - 1, 0.0) * .42);
    for (int i = 0; i < StageRippleCount; i++) {
        float4 ripple = u.ripples[i];
        if (ripple.y < .001) continue;
        float x = (r - ripple.x) / ripple.z, trail = (x + 2.4) * 1.1;
        light += ripple.y * lit * (exp(-x * x * 3) + .16 * exp(-trail * trail));
    }
    return half4(half3(u.rippleColor * light * grazing * u.wet), 0);
}

// MARK: - The whole picture

struct ScreenVertex {
    float4 position [[position]];
    float2 uv;
};

vertex ScreenVertex screenVertex(uint vertexID [[vertex_id]]) {
    float2 corner = float2(vertexID & 1 ? 3 : -1, vertexID & 2 ? 3 : -1);               // one triangle that covers the screen
    return { float4(corner, 0, 1), float2(corner.x * .5 + .5, .5 - corner.y * .5) };
}

constexpr sampler smooth(filter::linear, address::clamp_to_edge);

fragment half4 halveFragment(ScreenVertex v [[stage_in]], constant StagePost &post [[buffer(StageBufferPost)]], texture2d<half> source [[texture(0)]]) {
    auto at = [&](float x, float y) { return min(source.sample(smooth, v.uv + float2(x, y) * post.texel).rgb, 40.0h); };
    half3 corners = at(-2, 2) + at(2, 2) + at(-2, -2) + at(2, -2);
    half3 sides = at(0, 2) + at(-2, 0) + at(2, 0) + at(0, -2);
    half3 inner = at(-1, 1) + at(1, 1) + at(-1, -1) + at(1, -1);
    return half4(at(0, 0) * .125h + corners * .03125h + sides * .0625h + inner * .125h, 1);
}

static half3 soften(texture2d<half> source, float2 uv, float2 texel) {
    const float weights[3] = { 1, 2, 1 };
    half3 sum = 0;
    for (int y = 0; y < 3; y++)
        for (int x = 0; x < 3; x++)
            sum += source.sample(smooth, uv + float2(x - 1, y - 1) * texel).rgb * half(weights[x] * weights[y]);
    return sum / 16;
}

fragment half4 growFragment(ScreenVertex v [[stage_in]], constant StagePost &post [[buffer(StageBufferPost)]], texture2d<half> source [[texture(0)]]) {
    return half4(soften(source, v.uv, post.texel) * half(post.weights.x), 1);
}

// Water is never a perfect mirror: a little of the sharp reflection, and a lot of the soft one.
fragment half4 reflectionFragment(ScreenVertex v [[stage_in]], constant StagePost &post [[buffer(StageBufferPost)]],
                                  texture2d<half> sharp [[texture(0)]], texture2d<half> soft [[texture(1)]]) {
    return half4(sharp.sample(smooth, v.uv).rgb * half(post.weights.x) + soften(soft, v.uv, post.texel) * half(post.weights.y), 0);
}

/// How much of a pixel the needle covers.
static float cover(StageNeedle needle, float2 pixel) {
    float along = (pixel.y - needle.top) / (needle.bottom - needle.top);
    float line = saturate(needle.width * .5 + .5 - abs(pixel.x - needle.x)) * smoothstep(0.0, .02, along) * smoothstep(1.0, .92, along);
    float head = saturate(needle.width * 3 + .5 - distance(pixel, float2(needle.x, needle.top)));
    return max(line * .85, head) * needle.light;
}

static float noise(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// A dark wall, lit by the picture that hangs on it. `at` is a point of the view, because the wall is straight even if the picture isn't.
static float3 room(float2 at, constant StagePost &post, texture2d<half> haze) {
    float3 paint = mix(float3(.0061, .0050, .0075), float3(.0092, .0075, .0111), saturate(at.y / .8));      // down to the floor
    // It is the light of the whole picture. That of its nearest edge would throw streaks.
    float3 light = 0;
    for (int i = 0; i < 4; i++) light += float3(haze.sample(smooth, float2(i & 1 ? .7 : .3, i & 2 ? .7 : .3)).rgb) / 4;
    float2 away = (at - post.middle) * float2(post.aspect * .9, 1) / post.height;
    return paint + light * post.exposure * .22 * exp(-dot(away, away) * 1.1);
}

fragment float4 finishFragment(ScreenVertex v [[stage_in]], constant StagePost &post [[buffer(StageBufferPost)]],
                               texture2d<half> picture [[texture(0)]], texture2d<half> bloom [[texture(1)]], texture2d<half> haze [[texture(2)]]) {
    // On a wall the picture hangs by its corners, and has no edge.
    float3 at = post.toPicture * float3(v.uv, 1);
    bool isInFront = at.z > 1e-3;
    float2 uv = at.xy / max(at.z, 1e-3), edge = smoothstep(0, post.feather + 1e-5, uv) * smoothstep(0, post.feather + 1e-5, 1 - uv);
    float3 c = float3(picture.sample(smooth, uv).rgb + bloom.sample(smooth, uv).rgb * half(post.weights.x)) * post.exposure * (isInFront ? edge.x * edge.y : 0);
    if (post.room > 0) c += room(v.uv, post, haze) * post.room;
    float peak = max3(c.r, c.g, c.b);
    c = mix(c, float3(peak), smoothstep(1.4, 10.0, peak) * .6);     // very hot light bleaches toward white, as film does
    c = post.headroom * (1 - exp(-c / post.headroom));              // rolls off at the brightest the display can show

    c = mix(c, white, cover(post.needle, v.position.xy));

    // Dither, so that black rolls off without bands.
    float grain = noise(v.position.xy + post.seed) + noise(v.position.xy * 1.31 + post.seed * 1.7) - 1;
    float3 even = sqrt(max(c, 0.0)) + grain / 255 * .6;
    return float4(sign(even) * even * even, 1);
}
