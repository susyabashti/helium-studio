// What a look can hear: every note that has been struck lately, and how hard each track is playing right now.
// Everything here is worked out from the clock, so a frame looks the same however you arrived at it.
(function (H) {
  'use strict';
  const { BEATS, LANES } = H.song;
  const clamp = (x, a, b) => Math.min(b, Math.max(a, x)), mix = (a, b, t) => a + (b - a) * t;
  const smooth = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };

  // Struck, held, let go. Slow enough that sixteenth notes shimmer instead of flicker.
  const swell = (age, len, rise = .022, fall = 3.2) => (1 - Math.exp(-age / rise)) * (age < len ? .45 + .55 * Math.exp(-age * 2.2) : (.45 + .55 * Math.exp(-len * 2.2)) * Math.exp(-(age - len) * fall));

  // For each track: `on` how present it is, `env` how loud it sounds, `hits` the notes still ringing, newest first.
  function hear(st, reach = 6) {
    const out = {};
    for (const { id } of LANES) out[id] = { on: 0, env: 0, hits: [], since: 0, pitch: null };
    for (const id in st.tracks) {
      const tr = st.tracks[id], o = out[id]; if (!o) continue;
      o.on = tr.presence * tr.dim; o.since = Math.max(0, (st.beat - tr.birth) * st.spb);
      for (const [list, old] of tr.old ? [[tr.old, 1], [tr.notes, 0]] : [[tr.notes, 0]]) for (const n of list) {
        const rel = ((st.beat - n.b) % BEATS + BEATS) % BEATS, age = rel * st.spb, struck = st.beat - rel >= tr.birth - 1e-3;
        if (age > reach || struck === !!old) continue;
        const e = swell(age, n.d * st.spb) * n.v; o.env += e; o.hits.push({ age, len: n.d * st.spb, v: n.v, m: n.m, k: n.k, b: n.b, row: n.row });
      }
      o.hits.sort((a, b) => a.age - b.age); if (o.hits[0]) o.pitch = o.hits[0].m;
      o.env *= st.live;
    }
    return out;
  }

  // The chords of the song, in order, each with what gives it its character. Read from the notes, so any chord will do.
  const read = new WeakMap();
  function chords(notes) {
    if (read.has(notes)) return read.get(notes);
    const all = [...new Set(notes.map(n => n.b))].sort((a, b) => a - b).map(b => {
      const pitch = notes.filter(n => n.b === b).map(n => n.m).sort((a, b) => a - b), root = pitch[0], over = new Set(pitch.map(m => (m - root) % 12));
      return { b, pitch, root: root % 12, third: over.has(3) ? 3 : over.has(4) ? 4 : 5, seventh: over.has(10) ? 10 : over.has(11) ? 11 : 0, voices: over.size };
    });
    all.forEach((c, i) => { const next = all[(i + 1) % all.length]; c.i = i; c.d = (next.b - c.b + BEATS - .001) % BEATS + .001; });
    read.set(notes, all); return all;
  }
  // The chord under the music now, the one that sounded before it (nothing, if this is the first), the next one, and how many beats ago it came and is still to go.
  function harmony(st) {
    const tr = st.tracks.chords; if (!tr || !tr.notes.length) return null;
    const at = (all, b) => { let i = all.length - 1; while (i > 0 && all[i].b > b) i--; return all[i].b > b ? all.length - 1 : i; };
    const all = chords(tr.notes), b = ((st.beat % BEATS) + BEATS) % BEATS, i = at(all, b), now = all[i], age = (b - now.b + BEATS) % BEATS;
    const older = tr.old && tr.old.length ? chords(tr.old) : null, was = st.beat - age > tr.birth + .1 ? all[(i + all.length - 1) % all.length] : older ? older[at(older, (now.b - .01 + BEATS) % BEATS)] : null;
    return { now, was, next: all[(i + 1) % all.length], age, left: now.d - age };
  }
  // From 0 to 1 the way a thing with weight arrives: quick, a little too far, and back. Worked out from the clock, so it always lands on the beat.
  const land = (x, speed = 8, damp = .6) => { if (x <= 0) return 0; const w = speed * Math.sqrt(1 - damp * damp), k = damp * speed; return 1 - Math.exp(-k * x) * (Math.cos(w * x) + k / w * Math.sin(w * x)); };

  // A colour for every note. They go round the circle of fifths, so notes that belong together sit next to each other.
  const FIFTHS = [[1, .13, .09], [1, .05, .36], [.46, .06, 1], [.045, .15, 1], [.0, .42, 1], [.0, .72, .56], [.05, .80, .20], [.40, .80, .04], [.88, .70, .02], [1, .62, .03], [1, .50, .04], [1, .40, .045]];
  const hue = m => FIFTHS[(m * 7) % 12];

  // A blow and its ring. The light is up within a few frames, never in one, because light that jumps looks like a fault.
  const blow = (age, fall, rise = .06) => smooth(0, rise, age) * Math.exp(-Math.max(0, age - rise) * fall);

  // Springs for everything that should move like a thing with weight.
  function springs(still) {
    const all = {};
    return (name, goal, speed, dt, damp = 1) => {
      const s = all[name] || (all[name] = { x: goal, v: 0 }); if (still()) { s.x = goal; s.v = 0; return goal; }
      const n = Math.max(1, Math.ceil(dt / .008)), h = dt / n;
      for (let i = 0; i < n; i++) { s.v += (speed * speed * (goal - s.x) - 2 * damp * speed * s.v) * h; s.x += s.v * h; }
      return s.x;
    };
  }

  // The melody as a drawn line: its steps rounded off, its ends tapered.
  const P = H.stage.PATH, line = new Float32Array(P * 8), rise = new Float32Array(P), lit = new Float32Array(P);
  function stroke(path) {
    line.set(path); for (let x = 0; x < P; x++) { rise[x] = path[x * 4]; lit[x] = Math.min(1, path[x * 4 + 2]); }
    H.scene.blur(rise, 15); H.scene.blur(lit, 9);
    for (let x = 0; x < P; x++) { line[x * 4] = rise[x]; line[x * 4 + 1] *= lit[x]; line[x * 4 + 2] = lit[x]; line[x * 4 + 3] *= lit[x]; }
    return line;
  }

  H.ear = { hear, harmony, chords, land, blow, hue, stroke, springs, swell, clamp, mix, smooth };
})(window.Helium = window.Helium || {});
