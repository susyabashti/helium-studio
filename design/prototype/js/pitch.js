// From a hum to notes. YIN finds the pitch, then the pitch is laid on the grid and into the key.
(function (H) {
  'use strict';
  const { BEATS, chordAt } = H.song;
  const LOW = 75, HIGH = 1050;              // Hz: a low hum to a high whistle-ish hum
  const SCALE = [2, 4, 5, 7, 9, 10, 0];     // D minor
  const TONES = { Dm7: [2, 5, 9, 0], Fmaj7: [5, 9, 0, 4], G: [7, 11, 2] };

  // One pitch reading from a window of sound. Returns null when there is no clear note.
  function detect(buf, rate) {
    const step = Math.max(1, Math.round(rate / 16000)), sr = rate / step, n = Math.floor(buf.length / step), x = new Float32Array(n);
    let e = 0;
    for (let i = 0; i < n; i++) { let s = 0; for (let k = 0; k < step; k++) s += buf[i * step + k]; x[i] = s / step; e += x[i] * x[i]; }
    const level = Math.sqrt(e / n);
    if (level < .006) return { level, midi: null, sure: 0 };
    const min = Math.floor(sr / HIGH), max = Math.min(Math.floor(sr / LOW), n >> 1), w = n - max, d = new Float32Array(max + 1);
    let sum = 0, best = -1;
    d[0] = 1;
    for (let lag = 1; lag <= max; lag++) {
      let v = 0; for (let i = 0; i < w; i++) { const q = x[i] - x[i + lag]; v += q * q; }
      sum += v; d[lag] = sum ? v * lag / sum : 1;
    }
    for (let lag = min; lag < max; lag++) if (d[lag] < .16) { while (lag + 1 < max && d[lag + 1] < d[lag]) lag++; best = lag; break; }
    if (best < 0) return { level, midi: null, sure: 0 };
    const a = d[best - 1], b = d[best], c = d[best + 1], fine = best + (a - c) / (2 * (a - 2 * b + c) || 1);
    return { level, midi: 69 + 12 * Math.log2(sr / fine / 440), sure: 1 - b };
  }

  const median = a => { const s = a.slice().sort((x, y) => x - y); return s[s.length >> 1]; };

  // Readings are { b, midi, sure }, with b in beats from the start of the loop.
  function write(readings) {
    const good = readings.filter(r => r.midi !== null && r.b >= 0 && r.b < BEATS);
    if (good.length < 12) return [];
    const shift = Math.round((70 - median(good.map(r => r.midi))) / 12) * 12, cells = [];
    for (let i = 0; i < BEATS * 4; i++) {
      const all = readings.filter(r => r.b >= i / 4 && r.b < (i + 1) / 4), voiced = all.filter(r => r.midi !== null);
      if (voiced.length < Math.max(1, all.length * .45)) { cells.push(null); continue; }
      const m = median(voiced.map(r => r.midi)) + shift, tones = TONES[chordAt(i / 4).name] || [], prev = cells[i - 1];
      let pick = null, cost = 1e9;
      for (let k = Math.floor(m) - 2; k <= m + 3; k++) {
        const pc = ((k % 12) + 12) % 12, home = tones.includes(pc);
        if (!home && !SCALE.includes(pc)) continue;
        const c = Math.abs(k - m) - (home ? .22 : 0) - (k === prev ? .30 : 0);
        if (c < cost) { cost = c; pick = k; }
      }
      cells.push(pick);
    }
    for (let i = 1; i < cells.length - 1; i++) if (cells[i] !== cells[i - 1] && cells[i] !== cells[i + 1] && cells[i - 1] !== null) cells[i] = cells[i - 1];   // a slide between two notes is not a note
    const notes = [];
    cells.forEach((m, i) => { const last = notes[notes.length - 1]; if (m === null) return; if (last && last.m === m && Math.abs(last.b + last.d - i / 4) < 1e-6) last.d += .25; else notes.push({ b: i / 4, d: .25, m, v: 1 }); });
    // People reach a note late, never early, so a change just after an eighth belongs on it.
    notes.forEach((n, i) => { const last = notes[i - 1]; if (n.b * 2 % 1 && (!last || Math.abs(last.b + last.d - n.b) < 1e-6)) { n.b -= .25; n.d += .25; if (last) last.d -= .25; } });
    return notes.filter(n => n.d > .25);
  }

  // A stand-in for a person humming: late on the note, scooping up to it, never quite steady.
  function pretend(melody, b) {
    const n = melody.find(n => b >= n.b + .03 && b < n.b + n.d - .06);
    if (!n) return { midi: null, level: 0, sure: 0 };
    const t = b - n.b, prev = melody[melody.indexOf(n) - 1], from = prev && n.b - prev.b - prev.d < .1 ? prev.m : n.m - 1.6;
    const m = n.m + (from - n.m) * Math.exp(-t * 9) + Math.sin(b * 16.5) * .22 * Math.min(1, t * 1.6) + Math.sin(b * 5.1 + 1) * .16 + .10 * Math.sin(b * 37);
    return { midi: m, level: .16 * Math.min(1, t * 9, (n.b + n.d - .06 - b) * 9), sure: .95 };
  }

  H.pitch = { detect, write, pretend };
})(window.Helium = window.Helium || {});
