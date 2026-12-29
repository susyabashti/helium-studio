// Dream: one drop divides, and its cells divide, and theirs, for as long as the song goes on.
//
// The picture is a disc with room for everything inside it: each step outward is half as large as the one before, so nothing ever
// reaches the rim. Near the middle there are cells of glass, further out a weave of dots, and at the rim they fall apart into pixels.
// Time runs outward. Every ring keeps the chord it was born with, and the melody bends its arms, so the disc remembers the last bars.

#include "Shared.h"

/// From 0 to 1, and different for every point.
static float chance(float3 p) {
    p = fract(p * float3(.1031, .1030, .0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

/// Another point of the disc comes to its middle. Things grow on the way there and shrink as they leave it, and circles stay circles.
/// The third number is how much larger they are.
static float3 drifted(float2 p, float2 drift) {
    float2 n = p - drift, d = float2(1 - dot(drift, p), drift.y * p.x - drift.x * p.y);
    float m = dot(d, d);
    return float3(dot(n, d), n.y * d.x - n.x * d.y, 1 - dot(drift, drift)) / m;
}

/// Its two colours take turns round the ring.
static float3 colorOf(DreamRing ring, float angle) {
    float quarter = fract(angle / fullTurn) * 4, way = smoothstep(.1, .9, fract(quarter));
    return mix(ring.one, ring.other, int(quarter) % 2 == 0 ? way : 1 - way);
}

// MARK: - Cells

struct Cell {
    float edge;                 // how far away its edge is, below 0 inside
    float next;                 // the same for its neighbour in the ring
    float size;
    float life, halfway;        // how often it has divided, and how far it is on the way to the next time
    float angle, twin, share;   // where it is, where its twin is, and how much of this point belongs to that one
    float parted;               // how far the two are apart, from 0 to 1
    float reach;                // half of its part of the ring, as an angle
    float2 place, twinPlace;    // this point as the two see it, from -1 to 1
};

/// A point as a cell sees it that lies in the middle of its ring, `angle` away: how much further out it is, and how far along the ring.
/// Cells are straight, but in an open disc they bend with it.
static float2 seenFrom(float r, float angle, float middle, float bent) {
    return mix(float2(r * cos(angle) - middle, r * sin(angle)), float2(r - middle, middle * angle), bent);
}

/// The cell of a ring that is closest to a point.
static Cell cellAt(float r, float angle, DreamRing ring, float life, float open) {
    float left = exp2(-(life + open)), middle = 1 - left, opened = min(open, 1.0);              // what is left up to the rim
    float times = floor(life), halfway = life - times, spread = fullTurn / (ring.cells * exp2(times));
    float apart = times < 1 ? smoothstep(.50, .98, halfway) : smoothstep(.02, .50, halfway);

    Cell cell;
    cell.life = life;
    cell.halfway = halfway;
    float size = .325 * left * smoothstep(-.02, .45, life) * mix(1.28, 1.0, times < 1 ? 0 : apart * (1 - smoothstep(.5, 1.0, halfway)));
    float room = middle * spread * mix(.5, .25, apart) * .95;
    size = mix(size, min(size, room), smoothstep(.30, .80, life) * (1 - opened)) * mix(1.0, .74, smoothstep(1.6, 3.4, life));
    if (times < 1) size = mix(max(size, (1 - exp2(-life)) * 1.1), size, max(smoothstep(.15, .5, life), opened));  // a new drop has no hole
    cell.size = size;

    // It divides along the ring, and the two halves stay where they came apart.
    float first = ring.angle + .5 * fullTurn / ring.cells * (1 - exp2(-times)), number = floor((angle - first) / spread + .5);
    float from = angle - first - number * spread, side = from < 0 ? -1 : 1, off = spread * .25 * apart;
    float wide = mix(1.0, clamp(.44 * spread * middle / size * mix(1.0, .5, apart), 1.0, 3.2), opened), v = abs(from);
    float bent = smoothstep(.3, 1.0, opened);
    float2 along = float2(1, 1 / wide), at = seenFrom(r, v - off, middle, bent) * along, twin = seenFrom(r, v + off, middle, bent) * along;
    float edge = length(at) - size, twinEdge = length(twin) - size, neck = size * 1.3 * powr(saturate(4 * apart * (1 - apart)), .6);
    float nextEdge = length(seenFrom(r, v + off - spread, middle, bent) * along) - size;
    cell.next = min(twinEdge, nextEdge);
    cell.share = neck > 1e-5 ? saturate(.5 - .5 * (twinEdge - edge) / neck) : 0;
    cell.parted = smoothstep(.1, .7, 2 * off * middle / size);
    cell.edge = joined(edge, twinEdge, neck);
    float reach = size * 1.1 * (1 - smoothstep(.45, .80, life)) * mix(1.0, smoothstep(0.0, .36, life), opened);
    if (life < .80) {
        // In an open disc a new one doesn't reach any further at first, but it is round all the same.
        reach = max(reach, 1e-4);
        // The first cells are one drop to begin with. It opens in the middle, and the ring that is left breaks apart into them. Close to
        // the middle all of them are equally far away, so there it is round.
        cell.edge = mix(middle - r * .9 - size, cell.edge, max(smoothstep(.1, .8, r / max(middle, 1e-3)), smoothstep(.55, .80, life)));
        float2 sides = float2(nextEdge, length(seenFrom(r, v - off + spread, middle, bent) * along) - size), near = max(1 - (sides - cell.edge) / reach, 0.0);
        cell.edge -= dot(near, near) / (1 + near.x * near.y) * reach * .25;
        float2 band = float2(middle - r, r - middle) - size * mix(float2(1.25, .7), float2(-.6), smoothstep(.40, .85, life));
        cell.edge = joined(cell.edge, max(band.x, band.y), size * .6);
    }
    cell.angle = first + number * spread + side * off;
    cell.twin = cell.angle - 2 * side * off;
    cell.reach = spread * mix(.5, .25, apart);
    cell.place = float2(at.x, at.y * side) / size;
    cell.twinPlace = float2(twin.x, twin.y * side) / size;
    return cell;
}

/// Glass near the middle, and plain light further out. `behind` is the light of everything else, and `whole` how far away the edge
/// would be if no other cell pressed against it. `shine` is how close the light of an agent is.
static float3 lit(float3 behind, float shine, Cell cell, float whole, DreamRing ring, int number, float r, float angle, float pixel, constant DreamUniforms &u) {
    // The first drop is one colour that flows round. Every cell gets its own.
    float own = angle + turned(mix(cell.angle, cell.twin, cell.share) - angle) * smoothstep(.70, .96, cell.life);
    float3 color = mix((ring.one + ring.other) * .5, colorOf(ring, own), smoothstep(0.0, .16, r)), pale = mix(color, float3(1), .42);
    float grown = smoothstep(.62, .95, cell.life), spark = 0;
    for (int i = 0; i < u.sparkCount; i++) {
        if (int(u.sparks[i].x) != number) continue;
        float2 away = float2(turned(cell.angle - u.sparks[i].y), turned(cell.twin - u.sparks[i].y)), near = 1 - smoothstep(.86, 1.06, abs(away) / cell.reach);
        spark += u.sparks[i].z * mix(near.x, near.y, cell.share);
    }
    // Until cells have come apart, light has no edge between them.
    spark *= mix(1 - smoothstep(.35, 1.0, abs(turned(angle - mix(cell.angle, cell.twin, cell.share))) / cell.reach), 1.0, grown);
    float ahead = turned(angle - u.lamp), lamp = u.think * (1 - smoothstep(.8, 3.4, cell.life)) * exp(-ahead * ahead * (ahead > 0 ? 1.8 : 8));
    float cover = (1 - smoothstep(-pixel * .75, pixel * .75, cell.edge)) * smoothstep(-.02, .12, cell.life), out = saturate(1 + whole / cell.size);
    float far = smoothstep(1.4, 2.7, cell.life), glow = .55 + .75 * ring.light, rim = exp(min(cell.edge, 0.0) / (.006 + cell.size * .055)), outside = max(cell.edge, 0.0);

    // Its surface curves away at the edge, and a window shines on it from above. A ring is as round as a tube.
    float opened = min(u.open, 1.0), drop = r / (1 - exp2(-(cell.life + u.open)) + cell.size), tube = clamp(cell.place.x * 2, -1.0, 1.0) * out;
    float2 face = mix(float2(cos(angle), sin(angle)) * mix(drop, tube, opened), mix(rotated(cell.place, cell.angle), rotated(cell.twinPlace, cell.twin), cell.share), grown);
    float round = length(face);
    float2 normal = face / max(round, 1e-3) * smoothstep(.45, 1.0, mix(round, out, .5 * max(grown, 1 - opened))) * .95 + face * .10;
    float window = smoothstep(.52, .60, normal.y - abs(normal.x) * .22) * (1 - smoothstep(.76, .86, normal.y)) * .85 + smoothstep(.30, .9, normal.y) * .05;
    float3 body = (color * (.10 + .85 * exp(-out * out * 3.4) + 1.10 * rim) + mix(color, float3(1), .35) * .20 * exp(-out * out * 11)) * glow;
    // While a drop turns into cells, or a cell into two, there is no surface that could show a whole window. On a thin ring it would flicker.
    window *= pow(abs(1 - 2 * grown), 4.0) * (1 - smoothstep(0.0, .45, cell.share) * cell.parted) * smoothstep(4.0, 12.0, cell.size / pixel);
    body += float3(1, 1.03, 1.1) * window * .42 * (1 - far);

    // Channels open once a cell has come apart, and heal before it divides again.
    float to = smoothstep(.40, .70, cell.halfway), from = smoothstep(.76, .98, cell.halfway), shown = smoothstep(.95, 1.2, cell.life) * (1 - smoothstep(2.6, 3.2, cell.life));
    if (shown > 0 && to - from > .01) {
        float way = channelAt(rotated(cell.place, -ring.turn), from, to), soft = pixel / cell.size;
        float edge = exp(-max(way - .13, 0.0) / .07) * shown;
        body = body * (1 + .5 * edge) + u.wire * edge * .35;
        body = mix(body, u.wire * (exp(-way * way / (.0009 + soft * soft * .5)) * 1.5 + .16 * exp(-way / .05)), (1 - smoothstep(.13 - soft, .13 + soft, way)) * shown * smoothstep(0.0, .3, to - from));
    }
    float3 bead = color * (.75 + 1.5 * exp(-out * out * 3)) * glow;
    float3 light = (mix(body, bead, far) + pale * spark * (.16 + 1.45 * exp(-out * out * 4.2))) * cover + behind * (1 - cover);
    light += color * .50 * spark * exp(-outside / (cell.size * .085 + .002));
    light += float3(.90, .95, 1.1) * (lamp * (.16 + 1.1 * exp(-out * out * 3.4) + 1.2 * rim) + shine * .10) * cover;
    return light;
}

// MARK: - The disc

/// A melody runs from the heart to the rim, three times over. What was sung last is in the middle.
static float3 armsAt(float r, float angle, float depth, float pixel, LookLine line, device const StagePathPoint *path, constant DreamUniforms &u) {
    const float beats = 2.0 / 16, tall = .085, step = .05, third = fullTurn / 3;
    float from = angle - u.arms - line.place + depth * .30;
    if ((abs(wrapped(from + third * .5, third) - third * .5) - .35) * r > .12) return 0;            // too far away to be seen
    StagePathPoint at = pathAt(path, line.phase - depth * beats, line.row), next = pathAt(path, line.phase - (depth + step) * beats, line.row);
    float left = exp2(-(depth + u.open)), bank = r * ((next.height - at.height) * tall / step - .30) / max(.6931 * left, 1e-3);
    float away = abs(wrapped(from - at.height * tall + third * .5, third) - third * .5) * r / sqrt(1 + bank * bank);
    // Around somebody's words, the arms begin as fine points.
    float begun = smoothstep(-.1, mix(.25, 1.6, min(u.open, 1.0)), depth);
    float thin = .0045 * (.35 + left * 1.6) * line.width * mix(1.0, begun, saturate(u.open * 4)), width = max(thin, pixel * .8);
    float3 light = line.color * at.light * (.55 + 1.2 * exp(-depth * 1.6)) + float3(1, .97, .95) * at.heat * 1.2;
    return light * (bump(away / width) + .05 * exp(-away / (.03 * left + .004))) * line.strength * min(1.0, thin / width * 1.4) * begun * (1 - smoothstep(4.0, 6.0, depth));
}

static float3 discAt(float2 p, float pixel, constant DreamUniforms &u, device const LookLine *lines, device const StagePathPoint *path) {
    float3 seen = drifted(p, u.drift);
    float r = length(seen.xy), angle = atan2(seen.y, seen.x);
    if (r > .9985) return 0;
    pixel *= seen.z;
    r += u.voice * (.6 * sin(angle * 7 + u.time * 5.1) + .4 * sin(angle * 13 - u.time * 7.3)) * bump((r - .70) / .16);
    float depth = -log2(1 - r) - u.open;

    // Three rings are close enough to be seen here. Their light falls on the dark between them.
    int middle = int(floor(depth - u.age + .5)), nearest = -1;
    float3 light = 0;
    float pressed = 1e3, second = 1e3, halo = 0;
    Cell best;
    best.edge = 1e3;
    for (int i = max(middle - 1, 0); i <= min(middle + 1, DreamRingCount - 1); i++) {
        Cell cell = cellAt(r, angle, u.rings[i], u.age + i, u.open);
        float outside = max(cell.edge, 0.0), glow = (.16 * exp(-outside / (cell.size * .30 + .002)) + .035 * exp(-outside / (cell.size * .9 + .004))) * (1 - smoothstep(.8, 1.5, abs(depth - cell.life)));
        light += mix((u.rings[i].one + u.rings[i].other) * .5, colorOf(u.rings[i], angle), smoothstep(0.0, .4, r)) * glow * (.55 + .75 * u.rings[i].light) * smoothstep(0.0, .35, cell.life);
        halo = max(halo, exp(-outside / (cell.size * .5 + .004)));
        // Two neighbours press like one, so whatever lies between them gets no sharp corner.
        float press = joined(cell.edge, cell.next, cell.size);
        second = min(second, cell.edge < best.edge ? pressed : press);
        if (cell.edge < best.edge) {
            best = cell;
            pressed = press;
            nearest = i;
        }
    }
    // Where an agent's light passes, the dark between the rings glows with them.
    float ahead = turned(angle - u.lamp), shine = u.think * (1 - smoothstep(.8, 3.4, depth)) * exp(-ahead * ahead * 1.8) * smoothstep(0.0, .7, r);
    light = light * (1 + shine * 2) + float3(.90, .95, 1.1) * shine * .10 * halo;
    if (nearest >= 0) {
        // Cells that press against each other leave a thin gap.
        float whole = best.edge;
        best.edge = -joined(-best.edge, (second - best.edge) * .5 - min(best.size * .06, .007), best.size * .25);
        light = lit(light, shine, best, whole, u.rings[nearest], nearest, r, angle, pixel, u);
    }
    if (depth > -.2) for (int i = 0; i < u.lineCount; i++) light += armsAt(r, angle, depth, pixel, lines[i], path, u);
    return light * (1 - smoothstep(3.4, 6.6, depth));
}

fragment float4 dreamFragment(ScreenVertex v [[stage_in]], constant DreamUniforms &u [[buffer(LookBufferUniforms)]],
                              device const LookLine *lines [[buffer(LookBufferLines)]], device const StagePathPoint *path [[buffer(LookBufferPath)]]) {
    float2 up = float2(1, -1), square = floor(v.position.xy / u.square), middle = ((square + .5) * u.square - u.middle) / u.radius * up;
    float pixel = 1 / u.radius.y, r = length(drifted(middle, u.drift).xy), depth = r < .9985 ? -log2(1 - r) - u.open : 20, threshold = dither(square);
    if (depth < u.rim + (threshold - .5) * 1.5) return float4(discAt((v.position.xy - u.middle) / u.radius * up, pixel, u, lines, path) * u.light, 1);

    // At the rim the disc is only looked at once for every square, and each square is on or off.
    float3 light = 0;
    if (depth < 20) {
        light = discAt(middle, u.square.y * pixel * .42, u, lines, path);
        float most = max3(light.x, light.y, light.z), isOn = most * (1 - smoothstep(u.rim + .4, u.rim + 3.4, depth)) * 1.35;
        light = isOn > threshold * .92 + .05 ? light / max(most, .001) * (.45 + .75 * min(most, 1.6)) : 0;
    } else {
        // Hats and the tambourine throw some of them out into the dark.
        float out = exp(-(length(middle) - 1) / .055) * .17, way = atan2(middle.y, middle.x);
        float3 color = mix(colorOf(u.rings[2], way - u.rings[2].angle), colorOf(u.rings[1], way - u.rings[1].angle), smoothstep(0.0, 1.0, u.age));
        for (int i = 0; i < u.sprayCount && out > .001; i++) {
            if (chance(float3(square, u.sprays[i].y)) < u.sprays[i].x * out) {
                light = max(light, color * (.5 + .9 * chance(float3(square.yx, u.sprays[i].y + 3))));
            }
        }
    }
    // The first ones among the cells have no dark frame.
    float soft = .5 / u.square.y, frame = smoothstep(-soft, soft, squareAt(abs(v.position.xy / u.square - square - .5), .42, .13));
    return float4(light * u.light * (1 - frame * smoothstep(u.rim - .7, u.rim + .5, depth)), 1);
}

/// The lens. It draws every colour out a little toward the rim, more when a clap or a new chord shakes it.
fragment float4 dreamLensFragment(ScreenVertex v [[stage_in]], constant DreamUniforms &u [[buffer(LookBufferUniforms)]], texture2d<float> picture [[texture(0)]]) {
    float2 middle = u.middle / float2(picture.get_width(), picture.get_height()), away = v.uv - middle;
    float3 light = 0, all = 0;
    float start = fract(sin(dot(v.position.xy, float2(12.9898, 78.233))) * 43758.5453);
    for (int i = 0; i < 12; i++) {
        float x = (i + start) / 12;
        float3 share = float3(bump((x - .15) / .24) + .25 * bump((x - 1) / .15), bump((x - .48) / .22), bump((x - .82) / .24));
        light += min(picture.sample(smooth, middle + away * (1 + u.pull * (x - .48)), level(0)).rgb, 40.0) * share;
        all += share;
    }
    return float4(light / all, 1);
}
