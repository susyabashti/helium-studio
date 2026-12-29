// Lays the song out as light: a strip of glass for each block, and its notes glowing inside, as they do on the ring.
(function (H) {
  'use strict';
  const { TRACKS, phrases } = H.tune, { LOOK } = H.scene, clamp = (x, a, b) => Math.min(b, Math.max(a, x));
  const tint = Object.fromEntries(TRACKS.map(t => [t.id, t.rgb.map(v => Math.round(255 * Math.pow(clamp(v * .86 + .09, 0, 1), 1 / 2.2)))]));
  const css = (id, a = 1, white = 0) => { const [r, g, b] = tint[id].map(v => Math.round(v + (255 - v) * white)); return `rgba(${r},${g},${b},${a})`; };
  const LANES = Object.fromEntries(H.song.LANES.map(l => [l.id, l])); LANES.own = { flat: .13, mid: 66, span: 5 }; LANES.voice = { flat: .1, mid: 62, span: 1.6 };
  const BURN = { ...LOOK, own: { rad: .0062, cool: 3.0, hot: 2.2, flash: 1.4 }, lead: { rad: .0070, cool: 3.0, hot: 2.4, flash: 0 }, voice: { rad: .005, cool: 2.2, hot: 1.4, flash: 0 } };
  const DRUMS = { kick: 0, clap: 1, hat: 2 }, GLASS = .80;

  /** How far the notes of a track reach, from the lowest to the highest. */
  function range(song, tr) {
    let lo = 200, hi = 0;
    for (const b of song.blocks) if (b.tr === tr) for (const n of phrases[b.ph].notes) if (!n.k) { lo = Math.min(lo, n.m); hi = Math.max(hi, n.m); }
    return hi ? [lo, hi] : [0, 1];
  }
  /** The lane of the ring, moved and squeezed only as far as it takes to keep every note inside the glass. */
  function fit(tr, [lo, hi]) {
    const l = LANES[tr], rows = GLASS / 2 / l.flat * .84; if (hi < 2 || lo >= l.mid - rows * l.span && hi <= l.mid + rows * l.span) return l;
    return { flat: l.flat, mid: (lo + hi) / 2, span: Math.max(l.span, (hi - lo) / 2 / rows) };
  }
  /** Where a note lies in its lane, counted from the middle. In an open lane every tone has a row of its own. */
  function rise(n, lane, l, reach, open) {
    if (open) { if (n.k) return (DRUMS[n.k] - 1) * lane * .24; const [lo, hi] = reach, rows = Math.max(hi - lo, 9) + 2; return (n.m - (lo + hi) / 2) / rows * lane * GLASS; }
    return (n.row !== undefined ? n.row : (n.m - l.mid) / l.span) * lane * l.flat;
  }

  // How close the notes of a phrase follow one another. Seen from far away they have to be smaller, or they would run into one bar of light.
  const gaps = new Map();
  function close(p) { if (!gaps.has(p)) { const last = {}, list = []; for (const n of [...p.notes].sort((a, b) => a.b - b.b)) { const k = n.k || (p.id === 'arp' || p.id === 'chorus-arp' ? 0 : n.m); if (last[k] !== undefined && n.b > last[k]) list.push(n.b - last[k]); last[k] = n.b; } gaps.set(p, list.length ? Math.min(...list) : 4); } return gaps.get(p); }

  // A melody is one line of light rather than separate notes, because that is how a voice moves.
  const STEP = 16, lines = new Map();
  function line(p) {
    if (lines.has(p)) return lines.get(p); const P = p.len * STEP, pitch = new Float32Array(P), on = new Float32Array(P);
    for (let x = 0; x < P; x++) { const b = x / STEP, n = p.notes.find(n => b >= n.b - .02 && b < n.b + n.d), last = p.notes.filter(n => n.b <= b).pop() || p.notes[p.notes.length - 1]; pitch[x] = (n || last || { m: 70 }).m; on[x] = n ? 1 : 0; }
    const soft = (a, w) => { let q = a; for (let i = 0; i < 3; i++) { const o = new Float32Array(P); for (let x = 0; x < P; x++) { let s = 0; for (let j = -w; j <= w; j++) s += q[(x + j + P) % P]; o[x] = s / (2 * w + 1); } q = o; } return q; };
    const l = { pitch: soft(pitch, 2), on }; lines.set(p, l); return l;
  }
  const bumps = b => .62 + .38 * Math.sin(b * 9.1) * Math.sin(b * 23.7 + 1) + .2 * Math.sin(b * 61);

  /**
   * One block. `box` says where it is on the window, and how far it has come in. Whatever lies outside of `view` is left out.
   * `far` is how much smaller things have to be drawn, `lane` the height of its lane.
   */
  function block(light, b, box, o) {
    const { view, ppb, lane, high, index, dim, reach, isOpen, voice } = o, { x, y, w } = box, h = lane * GLASS, mid = y + lane / 2; if (x > view.x + view.w || x + w < view.x) return;
    const t = TRACKS.find(t => t.id === b.tr), rgb = t.rgb, p = phrases[b.ph], a = box.a * dim, l = fit(b.tr, reach), burn = BURN[b.tr], squeeze = clamp(.35 + .65 * lane / 88, .4, 1), flash = box.new * 1.3 + (o.work ? .5 + .5 * Math.sin(o.time * 7 - x * .004) : 0);
    light.pane(x + .5, mid - h / 2, Math.max(w - 2.5, 1.5), h, rgb, a, index, o.on ? 1 : 0, (o.hot ? .5 : 0) + flash * .5);
    const base = b.at - b.off, X = beat => x + (beat - b.at) * ppb, from = Math.max(b.at, b.at + (view.x - x) / ppb - 4), to = Math.min(b.at + b.len, b.at + (view.x + view.w - x) / ppb + .1), right = x + w - 3;
    const share = (x0, x1, v) => light.shed(index, (x0 - view.x) / view.w, (x1 - view.x) / view.w, v * a), size = k => k * 1.25 * high / 2 * squeeze;
    if (o.isSketch) return;

    if (b.ph === 'voice') {                                                           // a line that swells with the voice, and a gap where nobody sings
      const step = Math.max(1.5 / ppb, 1 / 48);
      for (let s = from - from % step; s < to; s += step) {
        const q = ((s - base) % p.len + p.len) % p.len, n = p.notes.find(n => q >= n.b && q < n.b + n.d + .1); if (!n || s < b.at) continue;
        const v = clamp((q - n.b) * 6, .1, 1) * clamp((n.b + n.d + .1 - q) * 3, .08, 1) * bumps(q), nx = X(s); if (nx > right - 2) break; light.note(nx, mid - v * h * .36, nx, mid + v * h * .36, 1.25, [burn.cool * .7, burn.hot * .5, 0], rgb, a * .62, 1e6, 0, flash); if (((s / step) | 0) % 6 === 0) share(nx, nx + step * 6 * ppb, .3);
      }
      return;
    }
    if (b.tr === 'lead' && !isOpen) {
      const { pitch, on } = line(p), step = Math.max(1, Math.round(1.6 / ppb * STEP)), r = Math.max(size(burn.rad) * clamp(.30 + ppb / 24, .3, 1), .85), start = Math.floor((from - base) * STEP / step) * step, stop = (to - base) * STEP;
      const at = i => mid - ((pitch[(i % (p.len * STEP) + p.len * STEP) % (p.len * STEP)] - l.mid) / l.span) * lane * l.flat;
      for (let i = start; i < stop; i += step) { const s = base + i / STEP; if (s < b.at - 1e-6) continue; if (!on[(i % (p.len * STEP) + p.len * STEP) % (p.len * STEP)]) continue; const x0 = X(s), x1 = Math.min(X(s + step / STEP), right); if (x0 >= right) break; light.note(x0, at(i), x1, at(i + step), r, [burn.cool, burn.hot, 0], rgb, a, 1e6, 0, flash); share(x0, x1, .8); }
      return;
    }
    const near = close(p) * ppb * .45, organ = voice === 'organ' ? 1 : 0, rowRoom = isOpen && !b.tr.match(/drums|tamb/) ? lane * GLASS / (Math.max(reach[1] - reach[0], 9) + 2) * .44 : 1e9;
    for (let k = Math.floor((from - base) / p.len) - 1; base + k * p.len < to; k++) for (const n of p.notes) {
      const s = base + k * p.len + n.b; if (s < b.at - 1e-6 || s >= to || s + n.d < from) continue;
      const look = BURN[n.k] || burn, r = isOpen ? clamp(Math.min(size(look.rad) * 1.25, rowRoom), .8, Math.max(near, .85)) : Math.min(size(look.rad), Math.max(near, .85 + look.rad * 75)), x0 = X(s), x1 = Math.max(Math.min(x0 + n.d * ppb, right), x0 + 2 * r), ny = mid - rise(n, lane, l, reach, isOpen); if (x0 > right - r) continue;
      light.note(x0 + r, ny, Math.max(x1 - r, x0 + r), ny, r, [look.cool * (.5 + .5 * n.v), look.hot * n.v, look.flash * n.v], rgb, a * (r < 1.2 ? .55 + .45 * n.v : 1), s, organ, flash); share(x0, x1, .6 / (n.k ? 1 : Math.sqrt(p.notes.length > 60 ? 2 : 1)));
    }
  }

  H.draw = { css, range, block, clamp };
})(window.Helium = window.Helium || {});
