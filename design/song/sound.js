// Sounds from a recipe. A few words or six dials change the recipe, and the page works out the sound from it in an instant.
(function (H) {
  'use strict';
  const hz = m => 440 * Math.pow(2, (m - 69) / 12), clamp = (x, a, b) => Math.min(b, Math.max(a, x)), mix = (a, b, t) => a + (b - a) * t;
  const DIALS = [['bright', 'Darker', 'Brighter'], ['size', 'Smaller', 'Bigger'], ['hard', 'Soft start', 'Hard start'], ['rough', 'Clean', 'Rough'], ['long', 'Short', 'Long'], ['far', 'Close', 'Far away']];
  const RATE = 44100;

  // The same dice every time, so that a sound stays the same sound.
  const dice = seed => () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  const noise = (() => { const r = dice(77), d = new Float32Array(RATE * 3); for (let i = 0; i < d.length; i++) d[i] = r() * 2 - 1; return d; })();
  const hall = (() => { const n = RATE * 2.6 | 0, r = dice(5), out = [new Float32Array(n), new Float32Array(n)]; for (const d of out) { let lp = 0; for (let i = 0; i < n; i++) { const t = i / n; lp += ((r() * 2 - 1) - lp) * (.5 - .4 * t); d[i] = lp * Math.pow(1 - t, 3) * Math.min(1, i / 700); } } return out; })();

  const seconds = (r, gate) => { const tail = .12 * Math.pow(2, r.long * 4.4); return Math.min(6, (r.kind === 'hit' ? .25 : gate) + tail * 1.6 + .15 + r.far * 1.1); };

  /** Works out one note of a sound. */
  async function render(r, midi, gate) {
    const len = seconds(r, gate), c = new OfflineAudioContext(2, Math.ceil(len * RATE), RATE), f0 = hz(midi), luck = dice(1234 + midi);
    const node = (v, to) => { const g = c.createGain(); g.gain.value = v; if (to) g.connect(to); return g; };
    const out = node(1, c.destination), tail = .12 * Math.pow(2, r.long * 4.4), attack = .003 + Math.pow(1 - r.hard, 2) * .55, off = r.kind === 'hit' ? .02 : Math.max(gate, attack);
    const top = Math.min(18000, 260 * Math.pow(2, r.bright * 6.2)), air = c.createBiquadFilter(); air.type = 'lowpass'; air.frequency.value = Math.min(19000, 19000 * Math.pow(1 - r.far * .82, 1.6)); air.Q.value = .3;
    const room = c.createConvolver(), ir = c.createBuffer(2, hall[0].length, RATE); ir.copyToChannel(hall[0], 0); ir.copyToChannel(hall[1], 1); room.normalize = true; room.buffer = ir;
    air.connect(node(1 - r.far * .8, out)); air.connect(room); room.connect(node(.12 + r.far * 1.5, out));
    const drive = c.createWaveShaper(), k = 1 + r.rough * r.rough * 34, curve = new Float32Array(2049); for (let i = 0; i < 2049; i++) curve[i] = Math.tanh((i / 1024 - 1) * k) / Math.tanh(Math.max(k * .55, .8)) * .8; drive.curve = curve; drive.oversample = '2x'; drive.connect(air);
    const amp = node(0, drive), g = amp.gain, peak = .34;
    g.setValueAtTime(0, 0); g.linearRampToValueAtTime(peak, attack); if (r.kind !== 'hit') g.setTargetAtTime(peak * (r.wave === 'glass' ? .0 : .74), attack, r.wave === 'glass' ? tail * .5 : .22); g.setTargetAtTime(0, off + (r.kind === 'hit' ? attack : 0), tail / 2.4);
    const tone = c.createBiquadFilter(); tone.type = 'lowpass'; tone.Q.value = r.wave === 'brass' ? 1.1 : .5; tone.connect(amp);
    const q = tone.frequency; q.setValueAtTime(Math.max(180, top * .22), 0); q.linearRampToValueAtTime(top, attack + .05); q.setTargetAtTime(top * (r.kind === 'hit' ? .15 : .55), attack + .06, r.kind === 'hit' ? tail * .4 : .3);
    const osc = (type, f, cents, v, pan, to, start = 0) => { const o = c.createOscillator(), p = c.createStereoPanner(); o.type = type; o.frequency.value = f; o.detune.value = cents; p.pan.value = pan; o.connect(p); p.connect(node(v, to)); o.start(start); o.stop(len); return o; };
    const hiss = (type, f, qq, v, dur, to) => { const s = c.createBufferSource(), b = c.createBuffer(1, noise.length, RATE), x = c.createBiquadFilter(), e = node(0, to); b.copyToChannel(noise, 0); s.buffer = b; x.type = type; x.frequency.value = f; x.Q.value = qq; s.connect(x); x.connect(e); e.gain.setValueAtTime(v, 0); e.gain.setTargetAtTime(0, .005, dur); s.start(0, luck()); return { x, e }; };
    const n = 1 + Math.round(r.size * 7), wide = 3 + r.size * 13;

    if (r.wave === 'brass' || r.wave === 'choir') {
      // Several players: none of them starts or tunes exactly like the next one.
      for (let i = 0; i < n; i++) {
        const side = n === 1 ? 0 : i / (n - 1) * 2 - 1, o = osc('sawtooth', f0, 0, .55 / Math.sqrt(n), side * r.size * .85, tone, luck() * .022 * r.size), at = side * wide + (luck() - .5) * 5;
        o.detune.setValueAtTime(at - (r.wave === 'brass' ? 55 : 15), 0); o.detune.linearRampToValueAtTime(at, attack * .6 + .045);
        const v = c.createOscillator(), d = node(0, o.detune); v.frequency.value = 4.6 + luck() * 1.2; d.gain.setValueAtTime(0, 0); d.gain.linearRampToValueAtTime(r.wave === 'choir' ? 14 : 6, .7); v.connect(d); v.start();
      }
      if (r.size > .45) { osc('sawtooth', f0 / 2, 4, (r.size - .4) * .62, -.2, tone); osc('sawtooth', f0 / 2, -5, (r.size - .4) * .62, .2, tone); }
      if (r.wave === 'brass') hiss('bandpass', 1900, .7, .08 * r.hard, .03, tone); else hiss('bandpass', 3200, .8, .035, 1, amp);
    } else if (r.wave === 'glass') {
      for (const [h, v] of [[1, 1], [2.76, .5], [5.4, .3], [8.93, .16]]) for (let i = 0; i < Math.min(n, 3); i++) osc('sine', f0 * h, (i - 1) * wide * .4, v * .55 / Math.min(n, 3), (i - 1) * r.size * .7, tone);
      hiss('highpass', 5200, .4, .10 * r.hard, .012, amp);
    } else {
      // Something heavy hits something large.
      const o = osc('sine', f0 / 2, 0, 1.5, 0, amp); o.frequency.setValueAtTime(f0 * (1.4 + r.hard * 1.6), 0); o.frequency.exponentialRampToValueAtTime(f0 / 3.2, .09 + r.size * .16);
      for (let i = 0; i < n; i++) { const h = [1, 1.41, 2.09, 2.56, 3.39, 4.08, 5.2, 6.1][i], s = i % 2 ? .5 : -.5; osc('triangle', f0 / 2 * h, luck() * 30, .42 / (1 + i * .6), s * r.size, tone); }
      hiss('lowpass', 600 * Math.pow(2, r.bright * 4), .5, .9 * (.4 + r.hard * .6), .05 + r.size * .18, tone);
    }
    const b = await c.startRendering(); let top2 = 0;                       // every sound is about as loud as the next one
    for (let k2 = 0; k2 < 2; k2++) { const d = b.getChannelData(k2); for (let i = 0; i < d.length; i += 3) top2 = Math.max(top2, Math.abs(d[i])); }
    const fix = .72 / Math.max(top2, .01), end = Math.min(2000, b.length); for (let k2 = 0; k2 < 2; k2++) { const d = b.getChannelData(k2); for (let i = 0; i < d.length; i++) d[i] *= fix * Math.min(1, (d.length - i) / end); }
    return b;
  }

  /** How loud a sound is over time, and how bright, both from 0 to 1. */
  function shape(b, columns = 150) {
    const d = b.getChannelData(0), e = b.getChannelData(1), size = Math.floor(d.length / columns), out = [];
    for (let i = 0; i < columns; i++) {
      let sum = 1e-9, diff = 1e-9, was = 0;
      for (let k = i * size; k < (i + 1) * size; k++) { const x = (d[k] + e[k]) / 2; sum += x * x; if (k > i * size) diff += (x - was) * (x - was); was = x; }
      const f = Math.sqrt(diff / sum) * RATE / (2 * Math.PI); out.push([Math.sqrt(sum / size), clamp(Math.log2(f / 110) / 5.2, 0, 1)]);
    }
    const top = Math.max(...out.map(o => o[0]), .001); return out.map(([a, b2]) => [Math.pow(a / top, .62), b2]);
  }

  const LINES = [[0, [255, 62, 70]], [.22, [255, 120, 60]], [.42, [255, 196, 96]], [.6, [96, 255, 190]], [.78, [84, 160, 255]], [1, [178, 120, 255]]];
  function colour(b) { let i = 0; while (i < LINES.length - 2 && LINES[i + 1][0] < b) i++; const [p, x] = LINES[i], [q, y] = LINES[i + 1], t = clamp((b - p) / (q - p), 0, 1); return x.map((v, k) => Math.round(mix(v, y[k], t))); }

  /** A sound as a bundle of light. Loud is high, bright is violet, and a big sound has more strands. */
  function paint(c, w, h, r, form, { quiet = false } = {}) {
    if (!form) return; const n = form.length, mid = h / 2, strands = quiet ? 5 : 4 + Math.round(r.size * 12), luck = dice(99), step = Math.max(1, Math.round(n / (quiet ? 40 : 150)));
    const ink = c.createLinearGradient(0, 0, w, 0); for (let i = 0; i < n; i += 10) ink.addColorStop(i / (n - 1), `rgb(${colour(form[i][1])})`);
    c.save(); c.globalCompositeOperation = 'lighter'; c.lineJoin = 'round'; c.fillStyle = ink;
    for (const [k, a] of quiet ? [[1, .28]] : [[1, .05], [.62, .07], [.32, .10]]) {
      c.globalAlpha = a * (1 - r.far * .35); c.beginPath(); for (let i = 0; i < n; i += step) c.lineTo(i / (n - 1) * w, mid - form[i][0] * h * .46 * k); for (let i = n - 1; i >= 0; i -= step) c.lineTo(i / (n - 1) * w, mid + form[i][0] * h * .46 * k); c.fill();
    }
    if (quiet) { c.shadowBlur = 7; c.shadowColor = `rgb(${colour(form[Math.floor(n * .2)][1])})`; } else { c.restore(); return; }                      // the large one gets its strands from the light
    c.strokeStyle = ink;
    for (let s = 0; s < strands; s++) {
      const p = luck() * 6.28, q = 5 + luck() * 16, reach = quiet ? .8 : .35 + .65 * luck(), jag = r.rough * r.rough * .5;
      c.globalAlpha = (quiet ? .8 : .62) * (1 - r.far * .45); c.lineWidth = quiet ? 1.2 : 1.1 + (s % 3) * .5; c.beginPath();
      for (let i = 0; i < n; i += step) { const x = i / (n - 1), buzz = jag ? jag * (noise[(i * 37 + s * 911) % 9000]) : 0; c.lineTo(x * w, mid + form[i][0] * h * .44 * reach * clamp(Math.sin(p + x * q) + buzz, -1, 1)); }
      c.stroke();
    }
    c.restore();
  }

  /** The strands of the large picture, as light: they are lit where the sound is right now, like notes under the needle. */
  const linear = b => colour(b).map(v => Math.pow(v / 255, 2.2));
  function strands(light, { x, y, w, h }, r, form, time) {
    const n = form.length, mid = y + h / 2, luck = dice(99), step = 1, ink = form.map(f => linear(f[1])), count = 4 + Math.round(r.size * 12), a = 1 - r.far * .4; light.begin();
    for (let s = 0; s < count; s++) {
      const p = luck() * 6.28, q = 5 + luck() * 16, v = .5 + luck() * 1.1, reach = .35 + .65 * luck(), jag = r.rough * r.rough * .5, thick = 1.0 + (s % 3) * .45; let was = null;
      for (let i = 0; i < n; i += step) { const u = i / (n - 1), buzz = jag ? jag * noise[(i * 37 + s * 911) % 9000] : 0, now = [x + u * w, mid + form[i][0] * h * .44 * reach * clamp(Math.sin(p + u * q + time * v) + buzz, -1, 1)]; if (was) light.note(was[0], was[1], now[0], now[1], thick, [2.6, 1.5, 0], ink[i], a * (.35 + .65 * form[i][0]), 1e6); was = now; }
    }
    light.end();
  }

  /* ---- Playing them ---- */
  const kept = new Map(), queue = []; let busy = 0;
  // Two at a time, so that the picture never stands still. What is wanted right now goes before what will be needed later.
  function next() { while (busy < 2 && queue.length) { const job = queue.shift(); busy++; render(...job.what).then(job.done, job.fail).finally(() => { busy--; setTimeout(next, 0); }); } }
  const later = (what, ahead) => new Promise((done, fail) => { queue[ahead ? 'push' : 'unshift']({ what, done, fail }); next(); });
  const key = (r, midi, gate) => [r.wave, r.kind, ...DIALS.map(d => r[d[0]].toFixed(3)), midi, gate.toFixed(2)].join();
  function get(r, midi, gate, ahead) { const k = key(r, midi, gate); if (!kept.has(k)) { if (kept.size > 260) kept.delete(kept.keys().next().value); const p = later([r, midi, gate], ahead); p.then(b => { p.ready = b; }); kept.set(k, p); } return kept.get(k); }

  H.sound = { DIALS, render, get, shape, paint, strands, colour, clamp };
})(window.Helium = window.Helium || {});
