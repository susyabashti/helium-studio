// Turns the song and the clock into a frame for the stage.
(function (H) {
  'use strict';
  const { BEATS, LANES } = H.song, R0 = H.stage.R0;
  const mix = (a, b, t) => a + (b - a) * t;
  const wrap = x => x - Math.floor(x + .5);
  const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
  const smooth = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };

  // How each kind of note looks: thickness, how bright it burns at the needle, how white, how hard it flashes when struck.
  const LOOK = {
    kick:   { rad: .0100, cool: 3.4, hot: 2.6, flash: 2.6 },
    clap:   { rad: .0060, cool: 2.4, hot: 1.6, flash: 1.6 },
    hat:    { rad: .0036, cool: 2.0, hot: 1.0, flash: .8 },
    bass:   { rad: .0082, cool: 3.0, hot: 1.9, flash: 1.2 },
    chords: { rad: .0044, cool: 2.2, hot: 1.7, flash: .10 },
    piano:  { rad: .0046, cool: 2.8, hot: 2.0, flash: 1.9 },
    tamb:   { rad: .0042, cool: 2.6, hot: 1.6, flash: 1.4 },
    arp:    { rad: .0058, cool: 3.2, hot: 2.4, flash: 2.0 },
    lead:   { rad: .0070, cool: 0, hot: 0, flash: 0 },
  };

  const MAX = 1200, notes = new Float32Array(MAX * 16), ripples = new Float32Array(20);

  function build(st) {
    const u = st.unroll, aspect = st.cw / st.ch, ins = st.inset;
    const visible = st.visible, px = visible / st.ch;
    const flatW = Math.max(120, st.cw - ins.left - ins.right) * px, laneH = (st.ch - ins.top - ins.bottom) / LANES.length * px;
    const len = mix(Math.PI * 2 * R0, flatW, u), focus = st.beat + st.recenter;
    const loop = BEATS * st.spb, needle = wrap(-st.recenter / BEATS);
    const thump = st.thump || 0;

    const lanes = [], info = {};
    LANES.forEach((L, i) => {
      const tr = st.tracks[L.id], p = tr ? tr.presence : 0, out = tr ? tr.out : 1;
      const yFlat = (st.ch / 2 - ins.bottom) * px - (i + .5) * laneH;     // drums sit at the bottom, the melody on top
      const r = mix(L.r, .80 + (L.r - .49) * .392, st.open || 0);          // the rings draw aside to make room for words
      const d = mix(mix(.42, r, out) - R0, yFlat, u);                      // outward is down the screen once flat
      const z = mix((L.z || 0) - thump * .030 * (1.15 - L.r), 0, u);
      const tall = L.id === 'lead' ? 1 + 1.5 * (st.tall || 0) : 1;          // while you hum, the melody's glass grows so the pitch is easy to see
      const row = mix(L.row * tall, laneH * L.flat, u), half = mix(L.half * tall, laneH * .40, u);
      info[L.id] = { d, z, row, half, i, L, tr, p, k: mix(1, 1.25, u) };
      const since = tr ? (tr.old ? 1e9 : (st.beat - tr.birth) * st.spb) : 0;
      if (p > .003) lanes.push({ d, z, half, alpha: p, rgb: L.rgb, i, since, look: LOOK[L.id] || LOOK.kick });
    });

    let c = 0; const kicks = [];
    for (const id in st.tracks) {
      const o = info[id]; if (!o || id === 'lead' || o.p < .004) continue;
      const tr = o.tr, rgb = o.L.rgb, since = (st.beat - tr.birth) * st.spb, sinceSwap = (st.beat - tr.swap) * st.spb, g = o.p * tr.dim;
      const sets = tr.old ? [[tr.old, 1], [tr.notes, 0]] : [[tr.notes, 0]];
      for (const [list, old] of sets) for (const n of list) {
        if (c > MAX - 2) break;
        const rel = ((st.beat - n.b) % BEATS + BEATS) % BEATS, age = rel * st.spb, k = LOOK[n.k] || LOOK[id], struck = st.beat - rel >= tr.birth - 1e-3 && st.live > .5;
        if (n.k === 'kick' && struck && age < 3.2 && g > .1) kicks.push([age, g]);
        const at = wrap((n.b + n.d / 2 - focus) / BEATS), i = c++ * 16;
        notes[i] = at; notes[i + 1] = n.d / 2 / BEATS; notes[i + 2] = o.d; notes[i + 3] = o.z;
        notes[i + 4] = k.rad * o.k; notes[i + 5] = (n.row !== undefined ? n.row : (n.m - o.L.mid) / o.L.span) * o.row;
        notes[i + 6] = struck && !old ? k.flash * n.v * Math.exp(-age * 7.5) : 0; notes[i + 7] = old ? -Math.max(since, 1e-3) : since;
        notes[i + 8] = rgb[0]; notes[i + 9] = rgb[1]; notes[i + 10] = rgb[2]; notes[i + 11] = tr.voice === 'organ' ? sinceSwap : -1;
        notes[i + 12] = k.cool * (.5 + .5 * n.v); notes[i + 13] = k.hot * n.v; notes[i + 14] = g; notes[i + 15] = o.i;
        if (u > .001 && Math.abs(at) + n.d / 2 / BEATS > .5) { notes.copyWithin(c * 16, i, i + 16); notes[c++ * 16] = at - Math.sign(at); }
      }
    }

    ripples.fill(0); for (let i = 0; i < 5; i++) ripples[i * 4 + 2] = 1;
    kicks.sort((a, b) => a[0] - b[0]).slice(0, 5).forEach(([age, g], i) => {
      ripples[i * 4] = .74 + age * 1.02; ripples[i * 4 + 1] = .26 * g * (st.calm ? .4 : 1) * Math.exp(-age * 1.35) * smooth(0, .06, age); ripples[i * 4 + 2] = .006 + age * .008;
    });

    const ld = info.lead;
    return {
      cw: st.cw, ch: st.ch, visible, zoom: st.zoom || 1, pitch: st.pitch, yaw: st.yaw, stand: st.stand, target: st.target, lift: st.lift, shift: st.shift,
      unroll: u, len, lanes, notes, count: c, ripples, rippleCol: st.rippleCol || [.86, .40, .50], glow: st.glow || [0, 0, 0], wet: st.wet, gloss: st.gloss === undefined ? .3 : st.gloss, fog: st.fog === undefined ? mix(.55, 0, u) : st.fog,
      lead: ld && ld.tr ? { d: ld.d, z: ld.z, rad: LOOK.lead.rad * ld.k, gain: ld.p * ld.tr.dim, rgb: ld.tr.raw ? ld.L.rgb.map((c, i) => mix([.80, .84, .95][i], c, ld.tr.snap)) : ld.L.rgb, lane: ld.i } : null,
      phase: focus / BEATS, needle, loop, live: st.live, rest: st.rest === undefined ? mix(.055, .20, u) : st.rest, voice: st.voiceLine, time: st.time,
      sparks: st.sparks, sparkCount: st.sparkCount, thick: mix(.0042, .0030, u), sheen: st.sheen === undefined ? 1 : st.sheen,
      bloom: st.bloom || .16, spread: st.spread || .80, exposure: st.exposure || 1, feather: st.feather || 0, info, px, laneH, flatW,
    };
  }

  // A melody is one line of light rather than separate notes, because that is how a voice moves.
  // A line is two rows, one value for each point of the loop: pitch, and whether anything is sung there.
  const lines = new WeakMap();
  const blur = (a, r) => {
    const P = a.length;
    for (let k = 0; k < 3; k++) {
      const q = a.slice(); let s = 0;
      for (let j = -r; j <= r; j++) s += q[(j + P) % P];
      for (let x = 0; x < P; x++) { a[x] = s / (2 * r + 1); s += q[(x + r + 1) % P] - q[(x - r + P) % P]; }
    }
    return a;
  };
  function line(notes) {
    if (lines.has(notes)) return lines.get(notes);
    const P = H.stage.PATH, pitch = new Float32Array(P), on = new Float32Array(P);
    for (let x = 0; x < P; x++) {
      const b = x / P * BEATS, n = notes.find(n => b >= n.b - .02 && b < n.b + n.d), last = notes.filter(n => n.b <= b).pop() || notes[notes.length - 1];
      pitch[x] = (n || last || { m: 70 }).m; on[x] = n ? 1 : 0;
    }
    const l = { pitch: blur(pitch, 7), on: blur(on, 2) };
    lines.set(notes, l); return l;
  }

  // Writes the melody into the stage's path. `raw` is the hum as sung; `snap` slides it onto the notes it became.
  function melody(out, f, tr, st) {
    const P = H.stage.PATH, L = f.info.lead.L, row = f.info.lead.row, a = tr.raw, b = tr.notes.length ? line(tr.notes) : null, k = b ? (a ? tr.snap : 1) : 0;
    const since = (st.beat - tr.birth) * st.spb, rest = .8 * f.rest + .025;
    for (let x = 0; x < P; x++) {
      const age = (((st.beat - x / P * BEATS) % BEATS + BEATS) % BEATS) * st.spb, i = x * 4;
      const p = a ? (b ? mix(a.pitch[x], b.pitch[x], k) : a.pitch[x]) : b.pitch[x], on = (a ? (b ? mix(a.on[x], b.on[x], k) : a.on[x]) : b.on[x]) * (age > since ? 0 : 1);
      out[i] = (p - L.mid) / L.span * row; out[i + 1] = on * (rest + 3.2 * (Math.exp(-age * 2.6) + .4 * Math.exp(-age * .6)) * f.live); out[i + 2] = on; out[i + 3] = on * 2.6 * Math.exp(-age * 4.5) * f.live;
    }
  }

  // The voice: a circle of white light that moves as you speak, or a comet on its way round while an agent works.
  function voice(out, v) {
    const P = H.stage.PATH, T = Math.PI * 2;
    for (let x = 0; x < P; x++) {
      const s = x / P, i = (P + x) * 4, tail = ((v.head - s) % 1 + 1) % 1;
      out[i] = v.amp * (.5 * Math.sin(T * 3 * s + v.t * 2.3) + .3 * Math.sin(T * 5 * s - v.t * 3.7) + .2 * Math.sin(T * 9 * s + v.t * 5.9));
      const c = Math.exp(-tail * 7) * smooth(0, .012, tail);
      out[i + 1] = mix(.9 + v.level * 1.3, .07 + 2.4 * c, v.comet); out[i + 2] = mix(.8 + v.level * .5, .15 + c, v.comet); out[i + 3] = mix(.35 + v.level * .8, 1.9 * Math.exp(-tail * 26) * smooth(0, .012, tail), v.comet);
    }
  }

  H.scene = { build, melody, voice, line, blur, mix, wrap, clamp, smooth, LOOK };
})(window.Helium = window.Helium || {});
