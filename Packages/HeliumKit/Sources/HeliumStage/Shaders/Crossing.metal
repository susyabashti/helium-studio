// On the way from a look to the timeline, or back.
//
// There are two pictures, the look and the lanes. For every pixel this finds out where in each of them it looks, and how much of each is
// to be seen there. At the one end that is the look and nothing else, and at the other the lanes, both just as they are.

#include "Finish.h"

/// The two pictures.
struct CrossingRoom {
    constant StagePassage &u;
    StageLayer look, lanes;
    texture2d<half> lookPicture, lookBloom, lanesPicture, lanesBloom;
};

/// What there is of each at a point.
struct Crossing { float3 look, lanes; };

static float insideAt(float2 p, float2 size) { return all(p >= 0) && all(p <= size) ? 1 : 0; }

/// The light of the look at a point of its picture.
static float3 lookAt(float2 p, CrossingRoom room) { return lightOf(room.look, room.lookPicture, room.lookBloom, p / room.u.size) * insideAt(p, room.u.size); }

/// The light of the lanes. `step` is how far apart two pixels are there. Seen smaller than they are, thin lines would flicker, so every pixel
/// looks a few times, and the closer to their real size, the closer together.
static float3 lanesAt(float2 p, float2 step, CrossingRoom room) {
    float2 more = max(step - room.u.pixel, 0.0);
    if (max(more.x, more.y) <= 0) return lightOf(room.lanes, room.lanesPicture, room.lanesBloom, p / room.u.size) * insideAt(p, room.u.size);
    float3 light = 0;
    for (int i = 0; i < 4; i++) {
        float2 at = p + more * (float2(i % 2, i / 2) - .5 + (i == 0 || i == 3 ? .125 : -.125) * float2(1, -1)) * .85;
        light += lightOf(room.lanes, room.lanesPicture, room.lanesBloom, at / room.u.size) * insideAt(at, room.u.size);
    }
    return light / 4;
}

// MARK: - Orb

/// The drop is drawn out into a pane of glass that is as large as all the lanes. They are inside it from the start, small and bent by its
/// edge, and grow with it. In the end the glass is gone.
static Crossing orbCrossing(float2 p, CrossingRoom room) {
    constant StagePassage &u = room.u;
    const float2 margin = float2(18, 14);
    float way = u.way, radius = u.reach.y;
    float2 go = float2(smoothstep(0.0, .86, way), smoothstep(.10, 1.0, way)), whole = u.lanesReach + margin;
    float2 middle = mix(u.middle, u.lanesMiddle, go), reach = mix(u.reach, whole, go);
    float round = min(min(reach.x, reach.y), mix(radius, 20, smoothstep(.25, 1.0, way)));
    float2 from = p - middle;
    float away = boxAt(abs(from), reach, round), rim = smoothstep(-.42 * radius, -.05 * radius, away);

    float2 out = from / reach;
    float2 at = mix(out * u.reach, normalize(out + 1e-5) * max(radius + away, 0.0), rim);
    float glass = mix(1 - smoothstep(.02, .42, way), 1 - smoothstep(.50, .98, way), rim);
    float3 look = glass > 0 ? lookAt(u.middle + at, room) * glass : 0;

    float inside = smoothstep(.75, -.75, away / u.pixel), bend = smoothstep(-.40 * min(reach.x, reach.y), 0, away) * (1 - smoothstep(.55, 1.0, way));
    float lit = mix(inside, 1.0, smoothstep(.80, 1.0, way)) * smoothstep(.05, .45, way);
    float2 step = whole / reach * u.pixel;
    float3 lanes = 0;
    // Only where the glass bends them, every colour goes its own way.
    if (lit > 0 && bend > 0) {
        for (int i = 0; i < 3; i++) lanes[i] = lanesAt(u.lanesMiddle + out * (1 + bend * bend * (.26 + .035 * i)) * whole, step, room)[i];
    } else if (lit > 0) {
        lanes = lanesAt(u.lanesMiddle + out * whole, step, room);
    }
    return { look, lanes * lit };
}

// MARK: - Aurora

/// The curtain is drawn aside, like in a theatre, and behind it are the lanes.
static Crossing auroraCrossing(float2 p, CrossingRoom room) {
    constant StagePassage &u = room.u;
    float way = u.way, away = abs(p.x - u.size.x / 2) - u.reach.x, near = mix(.94, 1.0, smoothstep(0.0, 1.0, way));
    float2 at = u.lanesMiddle + (p - u.lanesMiddle) / near;
    float open = max(smoothstep(30.0, -90.0, away), smoothstep(.8, 1.0, way)), lit = open * smoothstep(.10, .60, way);
    return { lookAt(p, room) * (1 - smoothstep(.62, .98, way)), lit > 0 ? lanesAt(at, u.pixel / near, room) * lit : 0 };
}

// MARK: - Bloom

/// The points fly from the flower into the lanes, and where they have come together the lanes light up.
static Crossing bloomCrossing(float2 p, CrossingRoom room) {
    constant StagePassage &u = room.u;
    float way = u.way, side = abs(p.x - u.lanesMiddle.x) / u.lanesReach.x;
    float there = smoothstep(0.0, .20, way - .62 - .17 * side);
    return { lookAt(p, room) * (1 - there), lanesAt(p, u.pixel, room) * there };
}

// MARK: - Pixel

/// The picture falls into its pixels, from the moon outward. Large blocks of the lanes take their place, and become finer and finer.
static Crossing pixelCrossing(float2 p, CrossingRoom room) {
    constant StagePassage &u = room.u;
    float2 at = float2(p.x - u.corner.x, u.size.y - p.y) / u.square, cell = floor(at), block = floor(cell / 4);
    float2 middle = float2((block.x * 4 + 2) * u.square.x + u.corner.x, u.size.y - (block.y * 4 + 2) * u.square.y);
    float chance = noise(block * .37 + 3.1), far = length(max(u.middle, u.size - u.middle));
    float age = (u.way - .30 * min(distance(middle, u.middle) / far, 1.0) - .06 * chance) / .64;

    // The pixels of the look go out one after the other.
    float gone = smoothstep(0.0, .34, age), on = smoothstep(-.06, .06, dither(cell) * .94 + .03 - gone * 1.12 + .06);
    float3 look = lookAt(p, room) * on;
    if (age <= .04) return { look, 0 };

    // Light of a whole block, or of a part of it.
    float3 lanes = 0;
    float fine = smoothstep(.82, .98, age), size = age < .44 ? 4 : age < .66 ? 2 : 1;
    if (fine < 1) {
        float2 one = floor(cell / size), corner = one * size;
        for (int i = 0; i < 16; i++) {
            float2 spot = (corner + (float2(i % 4, i / 4) + .5) * size / 4) * u.square;
            lanes += lanesAt(float2(spot.x + u.corner.x, u.size.y - spot.y), u.pixel, room) / 16;
        }
        float edge = squareAt(abs(at / size - one - .5), .46, .10), soft = .5 * u.pixel / (u.square.y * size);
        lanes *= 1.25 * (1 - smoothstep(-soft, soft, edge)) * smoothstep(.04, .26, age - .10 * dither(one));
    }
    if (fine > 0) lanes = mix(lanes, lanesAt(p, u.pixel, room), fine);
    return { look, lanes };
}

// MARK: - Cell

/// The cells divide once more, into as many as there are lanes, and every one of them is drawn out into a strip.
static Crossing cellCrossing(float2 p, CrossingRoom room) {
    constant StagePassage &u = room.u;
    float way = u.way, soft = 1 - smoothstep(.10, .60, way), width = 3 + 20 * soft, nearest = 1e3, away = 1e3;
    for (int i = 0; i < u.laneCount; i++) {
        float edge = boxAt(abs(p - u.strips[i].xy), u.strips[i].zw, u.lanes[i].w);
        nearest = min(nearest, edge);
        away = joined(away, edge, soft * u.cells[int(u.lanes[i].z)].z * .5);
    }

    // First there is only glass. What is played lights up in it once the strips have parted. Of the wall behind the glass nothing is left soon.
    float rim = smoothstep(-22.0, -2.0, away), inside = smoothstep(.75, -.75, away / u.pixel), wall = mix(1.0, exp(-max(away, 0.0) / 16), smoothstep(0.0, .14, way)) * (1 - smoothstep(.12, .46, way));
    float glass = mix(wall, mix(1 - smoothstep(.36, .74, way), 1 - smoothstep(.60, .98, way), rim), inside);
    float lit = mix(inside, 1.0, smoothstep(.80, 1.0, way)) * smoothstep(.46, .80, way);
    if (max(glass, lit) <= 0) return { 0, 0 };

    // What counts is which strip is the nearest one, however far away that is. The others only matter where they are nearly as close.
    float all = 0;
    float2 back = 0, on = 0;
    for (int i = 0; i < u.laneCount; i++) {
        float4 strip = u.strips[i], lane = u.lanes[i], cell = u.cells[int(lane.z)];
        float2 from = p - strip.xy, reach = strip.zw, out = from / reach;
        float edge = boxAt(abs(from), reach, lane.w), far = (edge - nearest) / width;
        if (far > 12) continue;
        // The edge of a thin strip is as deep for its size as that of the cell.
        float share = exp(-far), depth = edge * cell.z / min(reach.x, reach.y), turn = smoothstep(-.6 * cell.z, -.1 * cell.z, depth);
        back += (cell.xy + mix(out * cell.z, normalize(out + 1e-5) * max(cell.z + depth, 0.0), turn)) * share;
        on += (float2(u.lanesMiddle.x, lane.x) + out * float2(u.lanesReach.x, lane.y * .84)) * share;
        all += share;
    }
    float3 look = glass > 0 ? lookAt(back / all, room) * glass : 0;
    float3 lanes = lit > 0 ? lanesAt(on / all, u.pixel * mix(1.6, 1.0, smoothstep(.60, .98, way)), room) * lit : 0;
    return { look, lanes };
}

// MARK: - Dream

/// The disc opens, and whoever looks flies through it. Behind it are the lanes, small at first.
static Crossing dreamCrossing(float2 p, CrossingRoom room) {
    constant StagePassage &u = room.u;
    float way = u.way, size = mix(.30, 1.0, smoothstep(0.0, 1.0, way));
    float2 square = floor(p / u.square), middle = (square + .5) * u.square;
    float hole = u.reach.y, edge = distance(middle, u.middle) - hole, isIn = step(edge, (dither(square) - 1.0) * min(.22 * hole, 40.0));
    float2 from = mix(u.middle, u.lanesMiddle, smoothstep(0.0, 1.0, way));
    float lit = max(isIn, smoothstep(.9, 1.0, way)) * smoothstep(.04, .40, way);
    return { lookAt(p, room) * (1 - smoothstep(.80, 1.0, way)), lit > 0 ? lanesAt(u.lanesMiddle + (p - from) / size, u.pixel / size, room) * lit : 0 };
}

// MARK: - All of them

fragment float4 crossingFragment(ScreenVertex v [[stage_in]], constant StageCrossing &all [[buffer(StageBufferPost)]],
                                 texture2d<half> picture [[texture(0)]], texture2d<half> bloom [[texture(1)]], texture2d<half> haze [[texture(2)]],
                                 texture2d<half> otherPicture [[texture(3)]], texture2d<half> otherBloom [[texture(4)]], texture2d<half> otherHaze [[texture(5)]]) {
    constant StagePost &post = all.post;
    StageLayer first = post.layers[0], second = post.layers[1];
    CrossingRoom room = { all.passage, first, second, picture, bloom, otherPicture, otherBloom };
    HungPoint at = hungAt(v.uv, post);
    float2 p = at.uv * all.passage.size;
    Crossing c = { 0, 0 };
    switch (all.passage.look) {
        case PassageOrb: c = orbCrossing(p, room); break;
        case PassageAurora: c = auroraCrossing(p, room); break;
        case PassageBloom: c = bloomCrossing(p, room); break;
        case PassagePixel: c = pixelCrossing(p, room); break;
        case PassageCell: c = cellCrossing(p, room); break;
        case PassageDream: c = dreamCrossing(p, room); break;
    }
    float3 light = (c.look + c.lanes) * at.share;
    if (post.room > 0) light += roomAt(v.uv, post, mix(glowOf(haze) * first.exposure * first.share, glowOf(otherHaze) * second.exposure, all.passage.way)) * post.room;

    // Each keeps its own way to turn hot light white.
    float share = dot(c.lanes, float3(1)) / max(dot(c.look + c.lanes, float3(1)), 1e-6);
    return shown(light, mix(first.bleach * first.share, second.bleach, share), v.position.xy, post);
}
