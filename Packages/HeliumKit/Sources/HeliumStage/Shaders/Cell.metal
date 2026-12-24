// Cell: the song as a body of glass that divides.
//
// Every chord arrives as one drop and splits into its notes. First comes a flat drawing of the glass: how far every point is from its
// edge. Then every pixel looks along a ray for the glass that stands on that drawing, and through it.

#include "Shared.h"

/// The glass is not quite still: a voice trembles in it, and the bass squeezes it.
static float2 swayed(float2 p, constant CellUniforms &u) {
    float angle = atan2(p.y, p.x), wave = .5 * sin(angle * 3 + u.time) + .3 * sin(angle * 5 - u.time * 1.7) + .2 * sin(angle * 8 + u.time * 2.9);
    return p * u.squash * (1 + u.voice * wave + u.sway * .5 * sin(angle * 2 + u.time * .31));
}

/// The outline of the whole body, without channels, and with its corners rounded off.
static float bodyAt(float2 p, float round, constant CellUniforms &u) {
    float4 edges = 1e3;
    float3 joins = max(u.joins, round);
    p = swayed(p, u);
    for (int i = 0; i < CellCount; i++) if (u.cells[i].radius > 0) edges[i] = length(p - u.cells[i].middle) - u.cells[i].radius;
    return max(joined(joined(edges.x, edges.y, joins.x), joined(edges.z, edges.w, joins.y), joins.z), u.hole - length(p));
}

// MARK: - The drawing

/// The channels through a cell of size 1: two arcs and a line that open from one side, and close behind each other. While they are
/// closed they wait outside. The first number is how far away their middle is. The second is that of the light in them, which stays
/// back a little where they still move.
static float2 channelsAt(float2 p, float from, float to) {
    const float out = .25;
    float x = clamp(p.x, mix(-1 - out, 1 + out, from), mix(-1 - out, 1 + out, to));
    float2 v = float2(p.x, abs(p.y)) - 1;
    float turn = clamp(atan2(-v.y, -v.x), mix(-out, M_PI_2_F + out, from), mix(-out, M_PI_2_F + out, to));
    float line = length(float2(p.x - x, p.y)), arc = length(v + float2(cos(turn), sin(turn)));
    float along = line < arc ? (x + 1 + out) / (2 + 2 * out) : (turn + out) / (M_PI_2_F + 2 * out);
    float lit = smoothstep(0.0, .18, along - from + .18 * (1 - smoothstep(0.0, .06, from))) * smoothstep(0.0, .18, to - along + .18 * smoothstep(.94, 1.0, to));
    return float2(joined(line, arc, .17), min(line, arc) + .07 * (1 - lit));
}

/// How far away the edge of the glass is, how far the middle of a channel, how far the cell has come forward, and how bright it is.
fragment float4 cellDrawingFragment(ScreenVertex v [[stage_in]], constant CellUniforms &u [[buffer(LookBufferUniforms)]]) {
    float2 p = swayed((v.uv * 2 - 1) * u.box, u);
    float4 edges = 1e3;
    float2 raised = 0;
    float wire = 9, all = 1e-9;
    for (int i = 0; i < CellCount; i++) {
        GlassCell cell = u.cells[i];
        if (cell.radius <= 0) continue;
        float edge = length(p - cell.middle) - cell.radius, share = exp(-edge * u.keep);
        float2 way = channelsAt(rotated(p - cell.middle, -cell.angle) / cell.radius, cell.from, cell.to) * cell.radius;
        float wide = mix(-.06, .125, smoothstep(0.0, .06, cell.to - cell.from));            // one that is closed cuts nothing, wherever it is
        edges[i] = -joined(-edge, way.x - wide * cell.radius, .05);
        raised += float2(cell.lift, cell.struck) * share;
        all += share;
        wire = min(wire, length(float2(way.y, max(edge, 0.0))));
    }
    float piece = max(joined(joined(edges.x, edges.y, u.joins.x), joined(edges.z, edges.w, u.joins.y), u.joins.z), u.hole - length(p));
    if (u.drop.z > 1e-4) piece = joined(piece, length(p - u.drop.xy) - u.drop.z, u.drop.z * 1.1);
    return float4(piece, wire, raised / all);
}

// MARK: - Around the glass

struct CellRoom {
    constant CellUniforms &u;
    device const LookLine *lines;
    device const StagePathPoint *path;
    texture2d<float> drawing;
    float pixel;
};

/// The colour at a point: every note has its own, and in between they mix.
static float3 colorAt(float2 p, constant CellUniforms &u) {
    float3 color = 0;
    float all = 1e-9;
    for (int i = 0; i < CellCount; i++) {
        float share = u.cells[i].share * powr(distance_squared(p, u.cells[i].lamp) + u.blend.x, -u.blend.y);
        color += u.cells[i].color * share;
        all += share;
    }
    return color / all;
}

/// A melody runs along the wall behind the glass. `pixel` is how much of the wall one pixel sees.
static float3 lineAt(float2 p, int index, float pixel, CellRoom room) {
    const float tall = .30, loop = 12;
    LookLine line = room.lines[index];
    float s = line.phase + (p.x - room.u.head) / loop, ahead = p.x - room.u.head;
    StagePathPoint at = pathAt(room.path, s, line.row);
    float high = p.y - line.place - at.height * tall;
    if (abs(high) > .9) return 0;
    float rise = clamp((pathAt(room.path, s + .0035, line.row).height - pathAt(room.path, s - .0035, line.row).height) * tall / (.007 * loop), -3.5, 3.5);
    float away = abs(high) / sqrt(1 + rise * rise), near = length(float2(max(ahead, 0.0), high / sqrt(1 + min(rise * rise, 1.5)))), width = max(.017 * line.width, pixel);
    float3 light = line.color * at.light * (.35 + 1.5 * (1 - smoothstep(-.05, .25, ahead))) + float3(1, .97, .95) * at.heat * 1.6 * (1 - smoothstep(-.02, .02, ahead));
    light *= bump(away / width) * .017 * line.width / width;
    light += (line.color * .4 + .6) * mix(at.heat, room.u.sung[index].y, smoothstep(-.15, 0.0, ahead)) * .10 * exp(-near / .09);
    light += mix(line.color, float3(1), .7) * room.u.sung[index].x * exp(-(ahead * ahead + high * high) / .0032) * 2.2;
    return light * line.strength * (1 - smoothstep(4.0, 5.8, abs(p.x)));
}

/// What is behind the glass: its glow, outlines that run outward with every kick, and the melody. `p` is where the ray meets the wall,
/// `front` where it came through the glass, and `pixel` how wide it is by then.
static float3 behind(float2 p, float2 front, float pixel, CellRoom room) {
    constant CellUniforms &u = room.u;
    float edge = bodyAt(p, .9, u), nearest = bodyAt(front, 0, u), away = max(nearest, 0.0);
    float3 color = colorAt(p, u), glow = colorAt(front, u), light = glow * (u.halo.x * exp(-away / .13) + u.halo.y * exp(-away / .70));
    light += mix(glow, float3(1), .30) * u.lamp.z * .24 * exp(-distance_squared(front, u.lamp.xy) / .045);
    light *= smoothstep(-.12, .02, nearest);
    if (length(p) >= u.hole) {
        for (int i = 0; i < u.echoCount; i++) {
            float width = max(.013, pixel);
            light += mix(color, float3(.55, .60, .80), .35) * u.echoes[i].y * bump((edge - u.echoes[i].x) / width) * .013 / width;
        }
    }
    for (int i = 0; i < u.lineCount; i++) light += lineAt(p, i, pixel, room);
    return light;
}

/// A soft lamp in the studio, `up` high and `side` wide.
static float softbox(float3 way, float3 at, float3 across, float3 up, float2 size, float2 edge) {
    float z = dot(way, at);
    if (z < .02) return 0;
    float2 out = (abs(float2(dot(way, across), dot(way, up))) / z - size) / edge, light = 1 / (1 + exp(clamp(out, -12.0, 12.0) * 3));
    return light.x * light.y;
}

/// The studio that is mirrored in the glass: one wide soft light overhead, and a narrow one to the side.
static float3 studioAt(float3 way, float fine) {
    float over = softbox(way, float3(0, .848, .530), float3(1, 0, 0), float3(0, -.530, .848), float2(1.7, .09), float2(.5, max(.035, fine)));
    float side = softbox(way, float3(-.891, .12, .438), float3(.441, 0, .897), float3(0, 1, 0), float2(.05, .9), float2(.16, .5));
    return float3(1, 1.02, 1.08) * (7 * over + .16 * smoothstep(-.1, .75, way.y) * (1 - smoothstep(.5, 1.1, way.y))) + float3(.75, .85, 1.1) * 1.3 * side;
}

// MARK: - Glass

static float4 drawingAt(float2 p, CellRoom room) { return room.drawing.sample(smooth, p / room.u.box * .5 + .5, level(0)); }

/// How far away the glass is: the drawing, as deep as it is, with round edges.
static float solidAt(float3 p, CellRoom room) {
    float round = room.u.deep * .86;
    float4 at = drawingAt(p.xy, room);
    float2 w = float2(at.x, abs(p.z - at.z) - room.u.deep) + round;
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - round;
}

/// Which way the glass faces: `side` is how far out on the round edge it is, and `up` how far up.
static float3 normalAt(float side, float up, float2 slope, float2 dome, float z) {
    return normalize(float3(slope * side * side * (2 - side) + dome, (z < 0 ? -1 : 1) * up + 1e-3));
}

/// The light that comes from a point of the glass.
static float3 glassAt(float3 p, float3 ray, CellRoom room) {
    constant CellUniforms &u = room.u;
    const float round = u.deep * .86, wall = .62;
    float4 at = drawingAt(p.xy, room);
    float2 step = 2.6 / float2(CellDrawingWidth, CellDrawingHeight) * u.box;
    float2 slope = float2(drawingAt(p.xy + float2(step.x, 0), room).x - drawingAt(p.xy - float2(step.x, 0), room).x,
                          drawingAt(p.xy + float2(0, step.y), room).x - drawingAt(p.xy - float2(0, step.y), room).x) / (2 * step);
    slope /= max(length(slope), .4);

    // Its faces are a little round over every cell, and flow into its edges.
    float z = p.z - at.z, all = 1e-9;
    float2 w = saturate(float2(at.x, abs(z) - u.deep) / round + 1), dome = 0;
    for (int i = 0; i < CellCount; i++) {
        if (u.cells[i].radius <= 0) continue;
        float2 from = p.xy - u.cells[i].middle;
        float share = powr(dot(from, from) + u.blend.x, -u.blend.y);
        dome += from / u.cells[i].radius * share;
        all += share;
    }
    dome *= .13 * u.dome / all;
    float3 normal = normalAt(w.x, w.y, slope, dome, z), color = colorAt(p.xy, u), light = 0;
    float mirrored = .04 + .96 * pow(1 - max(-dot(normal, ray), 0.0), 5.0);

    // The lamps of the studio are thin lines in the round edges, so each pixel looks four times.
    for (int i = 0; i < 4; i++) {
        float x = saturate(w.x + (i * .25 - .375) * 1.3 * room.pixel / round);
        float3 way = normalAt(x, sqrt(1 - x * x), slope, dome, z);
        light += studioAt(u.pose * reflect(ray, way), .4 * room.pixel / round) * min(.6, .06 + 1.44 * pow(1 - max(-dot(way, ray), 0.0), 5.0)) * .25;
    }
    light *= mix(.25, 1.0, smoothstep(.12, .45, at.y));                                     // but not in the walls of the channels

    // Inside, every note burns as a small lamp, and the glass around it glows with its colour.
    float3 through = refract(ray, normal, 1 / 1.44), from = float3(p.xy, z);
    float run = through.z < -.05 ? min((-u.deep - z) / through.z, 1.6) : 1.6;
    float3 inside = colorAt((from + through * run * .6).xy, u) * u.glow * (1 - exp(-run * 4));
    for (int i = 0; i < CellCount; i++) {
        float3 way = float3(u.cells[i].lamp, 0) - from;
        way -= through * clamp(dot(way, through), 0.0, run);
        float away = dot(way, way) / u.cells[i].spread;
        inside += u.cells[i].share * u.cells[i].light * (u.cells[i].color * exp(-away) + mix(u.cells[i].color, float3(1), .55) * .24 * exp(-away * 5));
    }
    inside = inside * (1 + at.w * 1.1) + u.wire * exp(-max(at.y, 0.0) / .10) * .55;
    for (int i = 0; i < u.beadCount; i++) {
        float away = distance_squared(float3(u.beads[i].xy, .05), p);
        inside += mix(color, float3(1), .45) * u.beads[i].z * .030 / (away + .012) * exp(-away * 5);
    }
    float away = distance_squared(float3(u.lamp.xy, .1), p);
    inside += float3(1, 1.02, 1.1) * u.lamp.z * .10 / (away + .03) * exp(-away * 3.2);

    // Light that can't leave through the faces leaves at the edges.
    light += mix(color, float3(1), .12) * exp(min(at.x, 0.0) / .045) * u.rim + mix(color, float3(1), .3) * at.w * .10;

    // What is behind shows through, bent by the edges, each colour a little differently.
    float3 seen = 0;
    for (int i = 0; i < 3; i++) {
        float3 bent = refract(ray, normal, 1 / (1.36 + .07 * i));
        if (bent.z > -.08) continue;
        float3 back = from + bent * min((-u.deep - z) / bent.z, 1.6), on = normalize(mix(bent, ray, .45));
        seen[i] = behind(back.xy - on.xy / on.z * (wall - u.deep), p.xy, room.pixel * (1 + 4 * w.x), room)[i];
    }
    return light + (1 - mirrored) * (inside + seen * mix(float3(1), color, .35) * .85);
}

/// In the open: light in the channels, beads that run along it, and dots in the gaps between the cells.
static float3 openAt(float2 p, CellRoom room) {
    constant CellUniforms &u = room.u;
    float3 color = colorAt(p, u);
    float width = max(.013, room.pixel), wire = drawingAt(clamp(p, -u.box, u.box), room).y;
    float3 light = u.wire * (bump(wire / width) * .013 / width * 1.5 + .16 * exp(-wire / .05));
    for (int i = 0; i < u.beadCount; i++) {
        float away = distance_squared(p, u.beads[i].xy);
        light += (mix(color, float3(1), .75) * exp(-away / .0019) * 3.2 + color * exp(-away / .014) * .45) * u.beads[i].z;
    }
    for (int i = 0; i < u.dotCount; i++) {
        float edge = length(p - u.dots[i].xy) - u.dots[i].z, soft = room.pixel * .7;
        light += mix(color, float3(.9, .95, 1.1), .6) * (1 - smoothstep(-soft, soft, edge) + .10 * exp(-max(edge, 0.0) / .08)) * u.dots[i].w;
    }
    return light;
}

fragment float4 cellFragment(ScreenVertex v [[stage_in]], constant CellUniforms &u [[buffer(LookBufferUniforms)]],
                             device const LookLine *lines [[buffer(LookBufferLines)]], device const StagePathPoint *path [[buffer(LookBufferPath)]],
                             texture2d<float> drawing [[texture(0)]]) {
    const float wall = .62;
    CellRoom room = { u, lines, path, drawing, 1 / u.unit.y };
    float3 ray = normalize(float3((v.position.xy - u.middle) / u.unit * float2(1, -1), -u.far)) * u.pose, eye = u.eye;
    float along = (u.top - eye.z) / ray.z, end = (-u.deep - eye.z) / ray.z;
    float2 middle = (eye + ray * (-eye.z / ray.z)).xy;

    // The ray goes from the front of the glass to its back. One that only just misses an edge remembers it, to draw that edge softly.
    float last = 1e3, before = along, edge = 0, edgeAlong = 0;
    bool isGlass = false;
    if (all(min(abs((eye + ray * along).xy), abs((eye + ray * end).xy)) < u.box)) {
        for (int i = 0; i < 44 && along <= end; i++) {
            float away = solidAt(eye + ray * along, room);
            if (away < .0009) {
                isGlass = true;
                break;
            }
            float near = 1 - last / (1.25 * room.pixel);
            if (away > last && near > edge) {
                edge = near;
                edgeAlong = before;
            }
            last = away;
            before = along;
            along += max(away * .9, .0015);
        }
        float near = 1 - last / (1.25 * room.pixel);
        if (!isGlass && near > edge) {
            edge = near;
            edgeAlong = before;
        }
    }
    float3 place = eye + ray * along;
    float3 light = isGlass ? glassAt(place, ray, room) : behind((eye + ray * (-wall - eye.z) / ray.z).xy, middle, room.pixel, room);
    if (!isGlass || place.z < 0) light += openAt(middle, room);
    if (edge > 0) light = mix(light, glassAt(eye + ray * edgeAlong, ray, room), smoothstep(0.0, 1.0, edge));
    return float4(light * u.light, 1);
}
