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

  H.ear = { hear, stroke, springs, swell, clamp, mix, smooth };
})(window.Helium = window.Helium || {});
