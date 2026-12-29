// Draws the blocks. Each one is a strip of glass in the colour of its track, with its notes glowing inside.
(function (H) {
  'use strict';
  const { TRACKS, phrases } = H.tune, clamp = (x, a, b) => Math.min(b, Math.max(a, x));
  const tint = Object.fromEntries(TRACKS.map(t => [t.id, t.rgb.map(v => Math.round(255 * Math.pow(clamp(v * .86 + .09, 0, 1), 1 / 2.2)))]));
  const css = (id, a = 1, white = 0) => { const [r, g, b] = tint[id].map(v => Math.round(v + (255 - v) * white)); return `rgba(${r},${g},${b},${a})`; };
  const DRUMS = { kick: 0, clap: 1, hat: 2 };

  /** How high the notes of a track reach, so that a higher line also looks higher. */
  function range(song, tr) {
    let lo = 200, hi = 0;
    for (const b of song.blocks) if (b.tr === tr && !DRUMS[b.ph]) for (const n of phrases[b.ph].notes) if (!n.k) { lo = Math.min(lo, n.m); hi = Math.max(hi, n.m); }
    return hi ? [lo - 1, Math.max(hi, lo + 9) + 1] : [0, 1];
  }

  /** Where a note lies in a block that is `h` high: its middle, and how thick it is. */
  function row(n, h, [lo, hi], tr) {
    const pad = Math.min(8, h * .16), room = h - 2 * pad;
    if (n.k) return [pad + room * (1 - (DRUMS[n.k] + .5) / 3), clamp(room / 3 * .56, 2, 13)];
    if (tr === 'tamb') return [h / 2, clamp(h * .36, 3, 20) * (.4 + n.v * .6)];
    return [pad + room * (1 - (n.m - lo) / (hi - lo)), clamp(room / (hi - lo) * .95, 2, 12)];
  }

  const bumps = b => .62 + .38 * Math.sin(b * 9.1) * Math.sin(b * 23.7 + 1) + .2 * Math.sin(b * 61);
  /** A voice is a wave, and not notes. */
  function wave(c, b, x, y, w, h, ppb, dim) {
    const p = phrases[b.ph], step = 2.5; c.fillStyle = `rgba(255,255,255,${.86 * dim})`;
    for (let px = 5; px < w - 4; px += step) {
      const t = ((px / ppb + b.off) % p.len + p.len) % p.len, n = p.notes.find(n => t >= n.b && t < n.b + n.d + .12);
      const a = n ? clamp((t - n.b) * 6, .15, 1) * clamp((n.b + n.d + .12 - t) * 3, .1, 1) * bumps(t) : .03;
      c.fillRect(x + px, y + h / 2 - a * h * .36, 1.4, Math.max(1, a * h * .72));
    }
  }

  function block(c, b, box, { ppb, reach, dim, on, hot, work, time }) {
    const { x, y, w, h } = box, r = Math.min(8, w / 2, h / 2), p = phrases[b.ph];
    c.save(); c.globalAlpha = box.a; c.beginPath(); c.roundRect(x + .5, y, Math.max(w - 1.5, 1), h, r);
    const g = c.createLinearGradient(0, y, 0, y + h); g.addColorStop(0, css(b.tr, (hot || on ? .36 : .25) * dim)); g.addColorStop(1, css(b.tr, (hot || on ? .19 : .11) * dim));
    c.fillStyle = g; c.fill(); c.save(); c.clip();
    c.fillStyle = `rgba(255,255,255,${.22 * dim})`; c.fillRect(x, y, w, 1);
    if (b.ph === 'voice') wave(c, b, x, y, w, h, ppb, dim);
    else {
      const loud = css(b.tr, .95 * dim, .12), soft = css(b.tr, .62 * dim), base = b.at - b.off;
      const from = Math.max(b.at, b.at - x / ppb), to = Math.min(b.at + b.len, b.at + (box.room - x) / ppb);
      for (let k = Math.floor((from - base) / p.len) - 1; base + k * p.len < to; k++) for (const n of p.notes) {
        const t = base + k * p.len + n.b; if (t < b.at - 1e-6 || t >= to || t + n.d < from) continue;
        const [mid, thick] = row(n, h, reach, b.tr), nx = x + (t - b.at) * ppb, nw = Math.max(1, Math.min(n.d * ppb - (ppb > 10 ? 1.5 : 0), x + w - nx));
        c.fillStyle = n.v > .7 ? loud : soft;
        if (nw > 5 && thick > 3) { c.beginPath(); c.roundRect(nx, y + mid - thick / 2, nw, thick, Math.min(3, thick / 2)); c.fill(); } else c.fillRect(nx, y + mid - thick / 2, nw, thick);
      }
      // Where it begins again.
      c.fillStyle = `rgba(0,0,0,${.55})`;
      for (let k = Math.ceil((b.at - base + .01) / p.len); base + k * p.len < b.at + b.len - .01; k++) { const nx = x + (base + k * p.len - b.at) * ppb; c.fillRect(nx - .5, y, 1.2, Math.min(9, h * .2)); c.fillRect(nx - .5, y + h - Math.min(9, h * .2), 1.2, 9); }
    }
    if (work) { const s = x + ((time * .9) % 1.6 - .3) * w, m = Math.max(60, w * .3), l = c.createLinearGradient(s - m, 0, s + m, 0); l.addColorStop(0, 'rgba(255,255,255,0)'); l.addColorStop(.5, 'rgba(255,255,255,.42)'); l.addColorStop(1, 'rgba(255,255,255,0)'); c.fillStyle = l; c.fillRect(x, y, w, h); }
    if (box.new > 0) { c.fillStyle = `rgba(255,255,255,${box.new * .5})`; c.fillRect(x, y, w, h); }
    c.restore(); c.strokeStyle = on ? '#fff' : css(b.tr, .5 * dim); c.lineWidth = on ? 2 : 1; c.stroke(); c.restore();
  }

  /** The notes that sound right now are white hot, and cool down after. */
  function glow(c, b, box, { ppb, reach, pos }) {
    if (b.ph === 'voice') return;
    for (const n of H.tune.heard(b, pos - 4, pos + .001)) {
      const age = pos - n.b, over = age - n.d; if (over > .7) continue;
      const a = over > 0 ? 1 - over / .7 : 1, [mid, thick] = row(n, box.h, reach, b.tr), x = box.x + (n.b - b.at) * ppb, w = clamp(n.d * ppb, 2.5, Math.max(box.x + box.w - x, 2.5));
      c.globalAlpha = a * (.45 + .55 * n.v) * box.a; c.shadowColor = css(b.tr); c.shadowBlur = 16; c.fillStyle = css(b.tr, 1, .8 * a);
      c.beginPath(); c.roundRect(x - .5, box.y + mid - thick / 2 - .5, w + 1, thick + 1, Math.min(3, thick / 2)); c.fill();
    }
    c.globalAlpha = 1; c.shadowBlur = 0;
  }

  H.draw = { css, range, block, glow, clamp };
})(window.Helium = window.Helium || {});
