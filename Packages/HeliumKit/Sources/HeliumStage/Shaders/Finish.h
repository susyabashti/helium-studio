// The last step of every picture: light becomes what the display can show.

#ifndef HELIUM_FINISH_H
#define HELIUM_FINISH_H

#include "Shared.h"

/// How much of a pixel the needle covers.
static inline float cover(StageNeedle needle, float2 pixel) {
    float along = (pixel.y - needle.top) / (needle.bottom - needle.top);
    float line = saturate(needle.width * .5 + .5 - abs(pixel.x - needle.x)) * smoothstep(0.0, .02, along) * smoothstep(1.0, .92, along);
    float head = saturate(needle.width * 3 + .5 - distance(pixel, float2(needle.x, needle.top)));
    return max(line * .85, head) * needle.light;
}

/// The light of a whole picture. That of its nearest edge would throw streaks into the room.
static inline float3 glowOf(texture2d<half> haze) {
    float3 light = 0;
    for (int i = 0; i < 4; i++) light += float3(haze.sample(smooth, float2(i & 1 ? .7 : .3, i & 2 ? .7 : .3)).rgb) / 4;
    return light;
}

/// A dark wall, lit by the picture that hangs on it. `at` is a point of the view, because the wall is straight even if the picture isn't.
static inline float3 roomAt(float2 at, constant StagePost &post, float3 light) {
    float3 paint = mix(float3(.0061, .0050, .0075), float3(.0092, .0075, .0111), saturate(at.y / .8));      // down to the floor
    float2 away = (at - post.middle) * float2(post.aspect * .9, 1) / post.height;
    return paint + light * .22 * exp(-dot(away, away) * 1.1);
}

/// The light of one look: its picture, and the glow around it.
static inline float3 lightOf(StageLayer layer, texture2d<half> picture, texture2d<half> bloom, float2 at) {
    return float3(picture.sample(smooth, at).rgb + bloom.sample(smooth, at).rgb * half(layer.bloom)) * layer.exposure * layer.share;
}

/// A point of the picture, and how much of the picture there is to see there.
struct HungPoint {
    float2 uv;
    float share;
};

/// On a wall the picture hangs by its corners, and has no edge.
static inline HungPoint hungAt(float2 view, constant StagePost &post) {
    float3 at = post.toPicture * float3(view, 1);
    bool isInFront = at.z > 1e-3;
    float2 uv = at.xy / max(at.z, 1e-3), edge = smoothstep(0, post.feather + 1e-5, uv) * smoothstep(0, post.feather + 1e-5, 1 - uv);
    return { uv, isInFront ? edge.x * edge.y : 0 };
}

/// What the display shows for this much light.
static inline float4 shown(float3 c, float bleach, float2 pixel, constant StagePost &post) {
    float peak = max3(c.r, c.g, c.b);
    c = mix(c, float3(peak), smoothstep(1.4, 10.0, peak) * bleach);     // very hot light goes toward white, as it does on film
    c = post.headroom * (1 - exp(-c / post.headroom));                  // rolls off at the brightest the display can show

    c = mix(c, float3(1, .965, .94), cover(post.needle, pixel));

    // Dither, so that black rolls off without bands.
    float grain = noise(pixel + post.seed) + noise(pixel * 1.31 + post.seed * 1.7) - 1;
    float3 even = sqrt(max(c, 0.0)) + grain / 255 * .6;
    return float4(sign(even) * even * even, 1);
}

#endif
