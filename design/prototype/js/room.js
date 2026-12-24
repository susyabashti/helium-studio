// The projector view: a dark room, and the stage pinned to its wall by four corners.
// The stage is black where nothing is lit, and black is what a projector does not throw,
// so the ring hangs on the wall with no rectangle around it.
(function (H) {
  'use strict';
  const VW = 1600, VH = 900, WALL = [[416, 104], [1184, 104], [1184, 536], [416, 536]];

  const leaf = (x, y, len, turn, fat) => `<path transform="translate(${x} ${y}) rotate(${turn})" d="M0 0C${fat} ${-len * .28} ${fat * .9} ${-len * .72} 0 ${-len}C${-fat * .9} ${-len * .72} ${-fat} ${-len * .28} 0 0"/>`;
  const speaker = x => `<g><rect x="${x}" y="532" width="74" height="196" rx="5" fill="#060507"/><rect x="${x}" y="532" width="74" height="196" rx="5" fill="url(#lit)" opacity=".5"/><circle cx="${x + 37}" cy="668" r="25" fill="#030303" stroke="#1b181d" stroke-width="2"/><circle cx="${x + 37}" cy="668" r="8" fill="#0b0a0c"/><circle cx="${x + 37}" cy="612" r="14" fill="#030303" stroke="#1b181d" stroke-width="2"/><circle cx="${x + 37}" cy="574" r="6" fill="#030303" stroke="#1b181d" stroke-width="1.5"/></g>`;

  const BACK = `<svg viewBox="0 0 ${VW} ${VH}" preserveAspectRatio="xMidYMid slice"><defs>
<linearGradient id="wallpaint" x2="0" y2="1"><stop stop-color="#121015"/><stop offset="1" stop-color="#18151b"/></linearGradient>
<linearGradient id="boards" x2="0" y2="1"><stop stop-color="#171213"/><stop offset="1" stop-color="#070505"/></linearGradient></defs>
<rect width="${VW}" height="730" fill="url(#wallpaint)"/><rect y="716" width="${VW}" height="14" fill="#141116"/><rect y="716" width="${VW}" height="1" fill="#fff" opacity=".05"/>
<rect y="730" width="${VW}" height="170" fill="url(#boards)"/>${[752, 782, 824, 878].map(y => `<rect y="${y}" width="${VW}" height="1" fill="#000" opacity=".5"/>`).join('')}</svg>`;

  const FRONT = `<svg viewBox="0 0 ${VW} ${VH}" preserveAspectRatio="xMidYMid slice"><defs>
<linearGradient id="lit" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".16"/><stop offset=".12" stop-color="#fff" stop-opacity="0"/></linearGradient>
<linearGradient id="rim"><stop stop-color="#ff5a7c" stop-opacity="0"/><stop offset=".3" stop-color="#ff7a5c" stop-opacity=".55"/><stop offset=".55" stop-color="#ffd08a" stop-opacity=".5"/><stop offset=".8" stop-color="#7d6bff" stop-opacity=".45"/><stop offset="1" stop-color="#7d6bff" stop-opacity="0"/></linearGradient>
<linearGradient id="shine" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".09"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient></defs>
<ellipse cx="800" cy="742" rx="470" ry="12" fill="#000" opacity=".6"/>
<path d="M520 728v14M1080 728v14" stroke="#050405" stroke-width="7"/>
<rect x="488" y="640" width="624" height="90" rx="7" fill="#080709"/><rect x="488" y="640" width="624" height="90" rx="7" fill="url(#shine)"/><path d="M492 641H1108" stroke="url(#rim)" stroke-width="2"/><path d="M696 652v66M904 652v66" stroke="#000" stroke-width="2"/>
<g><rect x="716" y="620" width="168" height="20" rx="4" fill="#060506"/><ellipse cx="784" cy="618" rx="56" ry="6" fill="#0b0a0c"/><ellipse cx="784" cy="616.5" rx="56" ry="5" fill="none" stroke="#fff" stroke-opacity=".16"/><path d="M864 604v14M864 606 822 615" stroke="#201c22" stroke-width="3" stroke-linecap="round"/></g>
<g fill="#070608"><rect x="934" y="566" width="17" height="74"/><rect x="953" y="558" width="13" height="82"/><rect x="968" y="572" width="20" height="68"/><rect x="990" y="562" width="12" height="78"/><path d="m1006 640 20-72 13 4-20 68z"/></g>
<g fill="#060507"><path d="M540 640c-9-24-7-40 0-52h36c7 12 9 28 0 52z"/>${[[-46, 78, 11], [-24, 104, 12], [-4, 122, 12], [18, 106, 12], [42, 80, 11]].map(([t, l, f]) => leaf(558, 592, l, t, f)).join('')}</g>
${speaker(372)}${speaker(1154)}
<g fill="#030203"><path d="M168 900 182 780h92l14 120z"/>${[[-78, 250, 40], [-58, 320, 46], [-36, 400, 50], [-14, 440, 48], [8, 420, 48], [30, 372, 46], [54, 296, 42], [76, 214, 36]].map(([t, l, f]) => leaf(228, 800, l, t, f)).join('')}</g>
<g><path d="M1466 900V392" stroke="#040304" stroke-width="7"/><path d="M1398 404 1428 300h76l30 104z" fill="#050405"/><path d="M1398 404h136" stroke="url(#rim)" stroke-width="1.5" opacity=".5"/></g>
<g><path d="M302 900v-58c0-24 16-38 40-38h34c10-9 24-13 44-13h350c16 0 25 5 30 13 5-8 14-13 30-13h350c20 0 34 4 44 13h34c24 0 40 14 40 38v58z" fill="#020202"/>
<path d="M306 838c2-20 16-33 38-33h34c10-9 24-13 44-13h348c16 0 25 5 30 13 5-8 14-13 30-13h348c20 0 34 4 44 13h34c22 0 36 13 38 33" fill="none" stroke="url(#rim)" stroke-width="2.4"/></g></svg>`;

  // The matrix that lands a w by h box on four points.
  function pin(w, h, [a, b, c, d]) {
    const x1 = b[0] - c[0], x2 = d[0] - c[0], x3 = a[0] - b[0] + c[0] - d[0], y1 = b[1] - c[1], y2 = d[1] - c[1], y3 = a[1] - b[1] + c[1] - d[1];
    const det = x1 * y2 - x2 * y1 || 1e-6, g = (x3 * y2 - x2 * y3) / det, k = (x1 * y3 - x3 * y1) / det;
    const m = [(b[0] - a[0] + g * b[0]) / w, (b[1] - a[1] + g * b[1]) / w, 0, g / w, (d[0] - a[0] + k * d[0]) / h, (d[1] - a[1] + k * d[1]) / h, 0, k / h, 0, 0, 1, 0, a[0], a[1], 0, 1];
    return `matrix3d(${m.map(v => +v.toFixed(9)).join()})`;
  }

  function create(room, screen, corners, moved) {
    room.innerHTML = `${BACK}<div id="spill"></div>`;
    const front = document.createElement('div'); front.id = 'front'; front.setAttribute('aria-hidden', 'true'); front.innerHTML = FRONT; screen.after(front);
    corners.innerHTML = '<svg aria-hidden="true"><polygon points=""/></svg>' + ['Top left', 'Top right', 'Bottom right', 'Bottom left'].map(n => `<button type="button" aria-label="${n} corner"></button>`).join('');
    const spill = room.querySelector('#spill'), poly = corners.querySelector('polygon'), knobs = [...corners.querySelectorAll('button')];
    let w = 1, h = 1, mine = null;                       // `mine`: corners someone has moved, as fractions of the window

    const home = () => {
      const s = Math.max(w / VW, h / VH);
      if (w < h * 1.1) { const k = Math.min(w * .94, h * .74), t = Math.max(72, h * .5 + (520 - VH / 2) * s - k * 9 / 16) * .9, x = (w - k) / 2; return [[x, t], [w - x, t], [w - x, t + k * 9 / 16], [x, t + k * 9 / 16]]; }
      const ox = (w - VW * s) / 2, oy = (h - VH * s) / 2;
      return WALL.map(([x, y]) => [ox + x * s, oy + y * s]);
    };
    const quad = () => mine ? mine.map(([x, y]) => [x * w, y * h]) : home();
    function place() {
      const q = quad(); q.forEach(([x, y], i) => { knobs[i].style.translate = `${x}px ${y}px`; });
      poly.setAttribute('points', q.map(p => p.map(v => v.toFixed(1)).join()).join(' '));
      const cx = q.reduce((a, p) => a + p[0], 0) / 4, cy = q.reduce((a, p) => a + p[1], 0) / 4;
      spill.style.setProperty('--at', `${(cx / w * 100).toFixed(1)}% ${(cy / h * 100).toFixed(1)}%`); moved();
    }
    const to = (i, x, y) => { mine = quad().map(([a, b]) => [a / w, b / h]); mine[i] = [Math.min(1, Math.max(0, x / w)), Math.min(1, Math.max(0, y / h))]; place(); };
    knobs.forEach((k, i) => {
      k.addEventListener('pointerdown', e => { k.setPointerCapture(e.pointerId); corners.classList.add('held'); });
      k.addEventListener('pointermove', e => { if (k.hasPointerCapture(e.pointerId)) { const r = corners.parentNode.getBoundingClientRect(); to(i, e.clientX - r.left, e.clientY - r.top); } });
      for (const t of ['pointerup', 'pointercancel']) k.addEventListener(t, () => corners.classList.remove('held'));
      k.addEventListener('keydown', e => { const d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key]; if (!d) return; e.preventDefault(); e.stopPropagation(); const n = e.shiftKey ? 20 : 4, p = quad()[i]; to(i, p[0] + d[0] * n, p[1] + d[1] * n); });
    });

    return {
      layout(a, b) { w = a; h = b; place(); },
      reset() { mine = null; place(); },
      // From a window filled by the stage (t = 0) to a picture on the wall (t = 1).
      matrix(t, cw, ch, tall) {
        const hh = tall, ww = hh * cw / ch, x = (w - ww) / 2, y = (h - hh) / 2, full = [[x, y], [x + ww, y], [x + ww, y + hh], [x, y + hh]];
        return pin(cw, ch, quad().map((p, i) => [full[i][0] + (p[0] - full[i][0]) * t, full[i][1] + (p[1] - full[i][1]) * t]));
      },
      glow(v) { spill.style.opacity = v.toFixed(3); },
      photo(url) { room.classList.toggle('photo', !!url); front.classList.toggle('photo', !!url); room.style.backgroundImage = url ? `url("${url}")` : ''; },
    };
  }

  H.room = { create, pin };
})(window.Helium = window.Helium || {});
