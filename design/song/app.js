// One song, seen from near (Studio), from afar (Song) and as light (Stage), with a history that never forgets.
(function (H) {
  'use strict';
  const T = H.tune, D = H.draw, { BAR, TRACKS, steps, end } = T, { clamp } = D;
  const $ = id => document.getElementById(id), app = $('app'), calm = matchMedia('(prefers-reduced-motion: reduce)');
  const make = (tag, text, cls) => { const e = document.createElement(tag); if (text) e.textContent = text; if (cls) e.className = cls; if (tag === 'button') e.type = 'button'; return e; };
  const PLUS = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>', track = id => TRACKS.find(t => t.id === id);

  /* ---- How it came to be: steps, and versions that branch off ---- */
  const first = H.song.STEPS.map(st => ({
    id: st.id, on: true, did: st.did, said: { chords: 'Some disco chords, in D minor', organ: 'More like an organ, with a Leslie', bass: 'Let’s bring in a bass line', alive: 'Make the bass line more alive', piano: 'How about a housey piano?', arp: 'Something sparkling on top', tamb: 'Bring in a tambourine', lead: 'I’ll hum you a lead line' }[st.id],
    run: s => Object.keys(st.put).reduce((s, tr) => { const n = T.add(tr, st.id === 'bass' ? 'bass-plain' : tr)(s); return { ...n, tracks: { ...n.tracks, [tr]: [st.put[tr].inst, st.put[tr].voice] } }; }, s),
  }));
  const all = [{ id: 'v1', name: 'First version', steps: first, at: first.length, from: null }];
  const S = { view: 'song', pos: 0, playing: false, loop: false, loopPart: 'loop', sel: null, peek: null, chosen: null, phase: 'rest', news: null, zoom: null, sx: 0, mix: {}, open: null, v: 0, drag: null };
  TRACKS.forEach(t => { S.mix[t.id] = { level: 1, mute: false, solo: false }; });
  const cur = () => all[S.v], fold = (v, n) => v.steps.slice(0, n).reduce((s, d) => d.on ? d.run(s) : s, T.empty), now = v => S.peek === null || v !== cur() ? v.at : S.peek;
  let song = fold(cur(), cur().at), shown = song;

  function branch(name, n) {
    const v = cur(), next = { id: T.fresh(), name: name || `Version ${all.length + 1}`, steps: v.steps.slice(0, n), at: n, from: { id: v.id, after: v.steps[n - 1] && v.steps[n - 1].id } };
    all.push(next); S.v = all.length - 1; S.peek = null; S.chosen = null; return next;
  }
  /** One more step. Whoever changes something in the past starts a new version, and the other one stays as it is. */
  function commit(said, did, run) {
    if (S.peek !== null) { const old = cur().name; branch(null, S.peek); did += `. “${old}” is still there`; }
    const v = cur(); v.steps = [...v.steps.slice(0, v.at), { id: T.fresh(), said, did, run, on: true }]; v.at = v.steps.length; S.chosen = null;
    S.news = { text: did, undo: true }; refresh();
  }
  function undo() { const v = cur(); if (S.peek !== null) { latest(); return; } if (v.at > 1) { v.at--; S.chosen = null; S.news = { text: `Undone: ${v.steps[v.at].did}`, redo: true }; refresh(); } }
  function redo() { const v = cur(); if (S.peek === null && v.at < v.steps.length) { v.at++; S.news = { text: v.steps[v.at - 1].did, undo: true }; refresh(); } }
  function latest() { S.peek = null; S.chosen = null; S.news = null; refresh(); }
  function go(i) { S.v = i; S.peek = null; S.chosen = null; S.sel = null; S.news = { text: cur().name, more: 'is what you hear now' }; refresh(); }

  /* ---- The clock. The sound counts beats on and on, and the song finds its place in them. ---- */
  let audio = null, a0 = 0, s0 = 0, free = 0, late = 0;                    // `late`: starts that the sound hasn't followed yet
  const spb = () => 60 / song.bpm, isLoop = () => song.parts.length === 1, total = () => T.total(song);
  const region = () => { if (!S.loop && !isLoop()) return null; const p = song.parts.find(p => p.id === S.loopPart) || T.partAt(song, S.pos), a = T.startOf(song, p.id); return [a, a + p.len]; };
  let ring = region();
  const place = a => { const p = s0 + a - a0; return ring && s0 < ring[1] && p >= ring[1] ? ring[0] + (p - ring[0]) % (ring[1] - ring[0]) : p; };
  const beat = () => audio && audio.on && !late ? audio.beat : free, rebase = p => { a0 = beat(); s0 = p; };
  const gain = id => { const m = S.mix[id], solo = Object.keys(song.tracks).some(t => S.mix[t].solo); return m.mute || solo && !m.solo ? 0 : m.level; };
  const levels = () => { if (audio) H.song.LANES.forEach(l => audio.level(l.id, gain(l.id))); };

  function upcoming() {
    const from = beat() - .5, to = from + 2.2, sets = {}; let a = from, n = 0;
    while (a < to && n++ < 6) {
      const p = place(a), stop = ring && s0 < ring[1] ? ring[1] : total(), len = Math.min(to - a, Math.max(stop - p, .001));
      for (const b of song.blocks) { if (b.at >= p + len || end(b) <= p) continue; const voice = song.tracks[b.tr] && song.tracks[b.tr][1]; if (!voice || voice === 'hum') continue; const set = sets[b.tr] = sets[b.tr] || { id: b.tr, voice, notes: [], from: -Infinity, to: Infinity }; for (const x of T.heard(b, p, p + len)) set.notes.push({ ...x, b: a + x.b - p }); }
      if (p >= stop - .001 && !ring) break; a += len;
    }
    const list = Object.values(sets), own = list.filter(s => s.voice.startsWith('own:')); if (own.length) mine(own); else ownTo = 0;
    return list.filter(s => !s.voice.startsWith('own:'));
  }
  // Sounds of your own are worked out first and then played on time.
  let ownTo = 0;
  function mine(sets) {
    const c = audio.ctx, wait = c.outputLatency || c.baseLatency || 0, here = audio.beat + wait / spb(), to = here + .3 / spb(); ownTo = Math.max(ownTo, here - .02); if (ownTo > to + 1) ownTo = here;
    for (const s of sets) for (const n of s.notes) if (n.b >= ownTo && n.b < to && gain(s.id)) H.lab.play(s.voice.slice(4), n.m, Math.min(n.d * spb(), 3), c.currentTime + (n.b - here) * spb(), gain(s.id) * n.v * .34);
    ownTo = to;
  }
  function sound() { if (audio === null) { audio = H.audio.create() || false; if (audio) { audio.parts(upcoming); audio.volume(.86); levels(); } } return audio; }
  function play(from) {
    if (from !== undefined) S.pos = clamp(from, 0, Math.max(total() - .01, 0)); else if (S.pos >= total() - .01) S.pos = 0;
    S.playing = true; free = S.pos; a0 = s0 = S.pos; ownTo = 0; if (sound()) { audio.tempo(song.bpm); late++; audio.play(S.pos).finally(() => { late--; }); } dock();
  }
  function pause() { rebase(S.pos); free = S.pos; S.playing = false; if (audio) { audio.pause(); audio.hum(0, 0); } dock(); }
  const toggle = () => { S.news = S.news && S.news.end ? null : S.news; S.playing ? pause() : play(); };
  const seek = p => { S.pos = clamp(p, 0, total() - .01); if (ring && (S.pos < ring[0] || S.pos >= ring[1])) { S.loopPart = T.partAt(song, S.pos).id; ring = region(); } if (S.playing) play(S.pos); };
  function setLoop(on) { S.loop = on; S.loopPart = S.sel && S.sel.kind === 'part' ? S.sel.id : T.partAt(song, S.pos).id; rebase(S.pos); ring = region(); if (S.playing && ring && (S.pos < ring[0] || S.pos >= ring[1])) play(ring[0]); $('loop').setAttribute('aria-pressed', !!ring); dirty = true; layout(); }

  /* ---- Where everything lies ---- */
  const TOP = 80, view = { ppb: 10, sx: 0 }, goal = { ppb: 10, sx: 0 }, boxes = new Map(); let W = 1, Ht = 1, dpr = 1, ox = 0, oy = 0, lane = 5, rows = {}, rowList = [], dirty = true, ghost = null, gone = [], ranges = {}, hot = null;
  const heads = {}, still = { c: $('blocks').getContext('2d') }, light = { c: $('light').getContext('2d') }, rule = { c: $('ruler').getContext('2d') };
  const glow = H.light.create($('glow')); let live = 0, up = 0, boxy = 1; if (!glow) app.classList.add('dull');
  function measure() {
    W = $('view').clientWidth; Ht = $('view').clientHeight; dpr = Math.min(devicePixelRatio || 1, 2);
    for (const [e, w, h, y] of [[$('blocks'), W, Ht - TOP, TOP], [$('light'), W, Ht, 0], [$('ruler'), W, 30, 42]]) { e.width = Math.round(w * dpr); e.height = Math.round(h * dpr); e.style.width = w + 'px'; e.style.height = h + 'px'; e.style.top = y + 'px'; }
    const at = $('view').getBoundingClientRect(), all = app.getBoundingClientRect(); ox = at.left - all.left; oy = at.top - all.top;
    if (light3d) light3d.resize(app.clientWidth, app.clientHeight); if (glow) glow.resize(app.clientWidth, app.clientHeight);
  }
  function layout(isNow) {
    const have = TRACKS.filter(t => shown.tracks[t.id]).reverse(), room = Ht - TOP - 2, gap = lane = room / Math.max(have.length, 1) > 34 ? 5 : 3, big = S.open && have.some(t => t.id === S.open.tr) ? S.open.tr : null;
    const small = big ? Math.min(34, room * .5 / have.length) : room / Math.max(have.length, 1); let y = 1; rows = {}; rowList = [];
    for (const t of have) { const h = t.id === big ? room - small * (have.length - 1) : small; rows[t.id] = { id: t.id, y, h: h - gap }; rowList.push(rows[t.id]); y += h; }
    ghost = S.view === 'song' && shown.parts.length === 1 && shown.blocks.length ? steps.arrange(shown) : null;
    const parts = T.total(shown), extent = ghost ? T.total(ghost) : parts;
    if (!S.drag) {
      if (S.view === 'studio') { const p = T.partAt(shown, S.pos), a = T.startOf(shown, p.id); goal.ppb = W / p.len; goal.sx = a * goal.ppb; }
      else if (S.open) { const b = T.find(shown, S.open.id); if (b) { goal.ppb = W / Math.min(b.len, 32); goal.sx = b.at * goal.ppb; } }
      else { const fit = (W - (ghost ? 0 : 42)) / extent; goal.ppb = S.zoom ? Math.max(S.zoom, fit) : fit; if (goal.ppb <= fit * 1.001) S.zoom = null; S.sx = clamp(S.sx, 0, Math.max(0, extent * goal.ppb + 42 - W)); goal.sx = S.zoom ? S.sx : 0; }
    }
    TRACKS.forEach(t => { const h = heads[t.id], r = rows[t.id]; h.box.style.opacity = r ? 1 : 0; h.box.inert = !r; if (!r) return; h.box.style.top = TOP + r.y + 'px'; h.box.style.height = r.h + 'px'; h.box.classList.toggle('low', r.h < 52); h.slider.hidden = r.h < 62; h.inst.hidden = r.h < 38; h.inst.textContent = t.id === 'own' ? 'My sounds' : shown.tracks[t.id][0]; h.name.textContent = app.clientWidth <= 660 && t.id !== 'own' ? t.short : called(t.id); });
    if (isNow || calm.matches) Object.assign(view, goal);
    for (const t of have) ranges[t.id] = D.range(shown, t.id);
    spots(); strip(); tools(); dirty = true;
  }
  /** Tells every block where to go. New ones come in one after another, from the left. */
  function settle(isQuick) {
    const seen = new Set();
    for (const b of shown.blocks) {
      seen.add(b.id); const r = rows[b.tr]; if (!r) continue; let x = boxes.get(b.id);
      if (!x) boxes.set(b.id, x = { at: b.at, len: b.len, y: r.y, h: r.h, a: 0, new: isQuick ? 0 : 1, wait: isQuick || calm.matches ? 0 : b.at / Math.max(T.total(shown), 1) * .75 });
      else if (x.b && (x.b.ph !== b.ph) && !isQuick) x.new = 1;
      x.b = b;
    }
    for (const [id, x] of boxes) if (!seen.has(id)) { boxes.delete(id); if (!isQuick) gone.push(x); }
    dirty = true;
  }
  function ease(dt) {
    const k = calm.matches ? 1 : 1 - Math.exp(-dt * 9), near = (o, key, to, by = k, eps = .02) => { const d = to - o[key]; if (Math.abs(d) < eps) { o[key] = to; return 0; } o[key] += d * by; return 1; };
    let moving = near(view, 'ppb', goal.ppb, k, .0005) + near(view, 'sx', goal.sx, k, .1);
    for (const [, x] of boxes) {
      const r = rows[x.b.tr]; if (!r) continue; if (x.wait > 0) { x.wait -= dt; x.at = x.b.at; x.len = x.b.len; moving++; continue; }
      const f = S.drag && S.drag.ids && S.drag.ids.includes(x.b.id) ? 1 - Math.exp(-dt * 30) : k;
      moving += near(x, 'at', x.b.at, f) + near(x, 'len', x.b.len, f) + near(x, 'y', r.y, k, .1) + near(x, 'h', r.h, k, .1) + near(x, 'a', 1, 1 - Math.exp(-dt * 7)) + near(x, 'new', 0, 1 - Math.exp(-dt * 2.6), .01);
    }
    gone = gone.filter(x => { x.a -= dt * 4; return x.a > 0; }); return moving + gone.length > 0;
  }

  const spot = x => ({ x: x.at * view.ppb - view.sx + ox, y: oy + TOP + x.y - lane / 2, a: Math.max(0, x.a), new: x.new });
  /** Lays everything out anew as light. Between two of these only the needle moves. */
  function paint(time) {
    const c = still.c, sel = S.sel && S.sel.kind === 'blocks' ? S.sel.ids : [], work = S.phase === 'think' ? target : [], h = Ht - TOP; c.setTransform(dpr, 0, 0, dpr, 0, 0); c.clearRect(0, 0, W, Ht);
    for (const p of (ghost || shown).parts) { const x = Math.round(T.startOf(ghost || shown, p.id) * view.ppb - view.sx); if (x > 1 && x < W) bar(c, x, h); }
    if (view.ppb > 12) for (let b = Math.floor(view.sx / view.ppb / BAR) * BAR; b * view.ppb < view.sx + W; b += BAR) bar(c, Math.round(b * view.ppb - view.sx), h);
    if (S.phase === 'think' && S.sel && S.sel.kind === 'gap' && rows[S.sel.tr]) { const g = S.sel, r = rows[g.tr], x = g.at * view.ppb - view.sx, w = g.len * view.ppb; c.fillStyle = `rgba(255,255,255,${.12 + .1 * Math.sin(time * 7)})`; c.beginPath(); c.roundRect(x, r.y + r.h * .08, w, r.h * .84, 8); c.fill(); }
    if (glow) {
      const o = { view: { x: ox, w: W }, ppb: view.ppb, high: app.clientHeight, time }; glow.begin();
      // The rest of the song is there already, as glass that nobody has lit yet.
      if (ghost) for (const b of ghost.blocks) if (b.at >= 16 && rows[b.tr]) { const r = rows[b.tr]; D.block(glow, b, { x: b.at * view.ppb - view.sx + ox, y: oy + TOP + r.y - lane / 2, w: b.len * view.ppb, a: 1, new: 0 }, { ...o, lane: r.h + lane, index: TRACKS.findIndex(t => t.id === b.tr), reach: ranges[b.tr] || [0, 1], dim: .8, isSketch: true }); }
      for (const x of [...gone, ...boxes.values()]) { if (x.wait > 0) continue; const tr = x.b.tr; D.block(glow, { ...x.b, at: x.at, len: x.len }, { ...spot(x), w: x.len * view.ppb }, { ...o, lane: x.h + lane, index: TRACKS.findIndex(t => t.id === tr), reach: ranges[tr] || [0, 1], isOpen: !!S.open && S.open.tr === tr, voice: shown.tracks[tr] ? shown.tracks[tr][1] : '', dim: gain(tr) ? S.open && S.open.tr !== tr ? .5 : 1 : .10, on: sel.includes(x.b.id), hot: hot === x.b.id, work: work.includes(x.b.id) }); }
      glow.end();
    }
    // The ruler
    const k = rule.c; k.setTransform(dpr, 0, 0, dpr, 0, 0); k.clearRect(0, 0, W, 30); const step = [1, 2, 4, 8, 16, 32].find(n => n * BAR * view.ppb > 46) || 64; k.font = '13px -apple-system, "SF Pro Text", Inter, system-ui, sans-serif'; k.textBaseline = 'top';
    if (ring && !(isLoop() && S.view === 'studio')) { k.fillStyle = 'rgba(255,255,255,.9)'; k.beginPath(); k.roundRect(ring[0] * view.ppb - view.sx + 1, 1, (ring[1] - ring[0]) * view.ppb - 3, 3, 1.5); k.fill(); }
    for (let n = Math.floor(view.sx / view.ppb / BAR / step) * step; n * BAR * view.ppb < view.sx + W; n += step) { const x = n * BAR * view.ppb - view.sx; k.fillStyle = 'rgba(235,235,245,.5)'; k.fillText(n + 1, x + 5, 9); const t = chord(n * BAR); if (t && view.ppb > 14) { k.fillStyle = '#f5f5f7'; k.font = k.font.replace('13px', '600 13px'); k.fillText(t, x + 26, 9); k.font = k.font.replace('600 ', ''); } }
  }
  const bar = (c, x, h) => { const g = c.createLinearGradient(0, 0, 0, h); g.addColorStop(0, 'rgba(255,255,255,.13)'); g.addColorStop(1, 'rgba(255,255,255,.04)'); c.fillStyle = g; c.fillRect(x - 1, 0, 1, h); };
  const chord = b => { const x = T.at(shown, 'chords', b), list = x && T.CHORDS[x.ph]; if (!list) return ''; const t = (b - x.at + x.off) % T.phrases[x.ph].len, i = list.findLastIndex(c => c[0] <= t); return list[i] && list[i][0] === t ? list[i][1] : ''; };
  function shine() {
    const c = light.c; c.setTransform(dpr, 0, 0, dpr, 0, 0); c.clearRect(0, 0, W, Ht); const x = S.pos * view.ppb - view.sx;
    if (x >= -1 && x <= W) { const g = c.createLinearGradient(0, 62, 0, Ht); g.addColorStop(0, '#fff'); g.addColorStop(.9, 'rgba(255,255,255,.85)'); g.addColorStop(1, 'rgba(255,255,255,0)'); c.fillStyle = g; c.fillRect(clamp(x, .75, W - .75) - .75, 66, 1.5, Ht - 66); c.beginPath(); c.arc(clamp(x, 4.5, W - 4.5), 67, 4.5, 0, 7); c.fillStyle = '#fff'; c.fill(); }
  }

  /* ---- What a hand can touch ---- */
  function spots() {
    const hits = $('hits'), old = new Map([...hits.querySelectorAll('.blk')].map(e => [e.dataset.id, e])), sel = S.sel; hits.style.cssText = `top:${TOP}px;height:${Ht - TOP}px`;
    for (const b of shown.blocks) {
      const r = rows[b.tr]; if (!r) continue; let e = old.get(b.id); old.delete(b.id);
      if (!e) { e = make('button', '', 'blk'); e.dataset.id = b.id; e.append(make('i'), make('i')); hits.append(e); }
      const on = sel && sel.kind === 'blocks' && sel.ids.includes(b.id), w = b.len * goal.ppb; e.classList.toggle('on', !!on); e.setAttribute('aria-pressed', !!on); e.setAttribute('aria-label', `${track(b.tr).name}, ${T.phrases[b.ph].name}, bars ${b.at / BAR + 1} to ${end(b) / BAR}`);
      Object.assign(e.style, { left: b.at * goal.ppb - goal.sx + 'px', width: Math.max(w - 1, 4) + 'px', top: r.y + 'px', height: r.h + 'px', color: '#fff' }); for (const i of e.children) i.hidden = w < 26;
    }
    old.forEach(e => e.remove()); hits.querySelectorAll('.gap').forEach(e => e.remove());
    if (sel && sel.kind === 'gap' && rows[sel.tr]) { const e = make('div', '', 'gap'), r = rows[sel.tr]; Object.assign(e.style, { left: sel.at * goal.ppb - goal.sx + 'px', width: sel.len * goal.ppb - 2 + 'px', top: r.y + r.h * .08 + 'px', height: r.h * .84 + 'px' }); hits.append(e); }
  }
  /** A thin line of light for every track that is heard in a part, as in the app today. */
  function heardIn(p) { const a = T.startOf(shown, p.id), box = make('span', '', 'lines'); for (const t of [...TRACKS].reverse()) if (shown.blocks.some(b => b.tr === t.id && b.at < a + p.len && end(b) > a)) { const l = make('u'); l.style.background = D.css(t.id, .85); box.append(l); } return box; }
  function strip() {
    // In the studio the strip shows the whole song, as it does today. In Song it lies right above the blocks.
    const all = ghost || shown, room = S.view === 'studio' ? W - 42 : 0, k = room ? room / T.total(all) : goal.ppb, sx = room ? 0 : goal.sx, here = T.partAt(shown, S.pos).id, box = $('parts'); let at = 0;
    const list = all.parts.map((p, i) => {
      const x = at * k - sx, w = p.len * k; at += p.len; if (x + w < 0) return null; if (ghost && i === 0) { const e = make('button', '', 'part here'); e.dataset.id = shown.parts[0].id; Object.assign(e.style, { left: '0px', width: 16 * k - 3 + 'px', padding: 0 }); e.setAttribute('aria-label', 'Loop, 4 bars'); return e; } if (ghost) return null;
      const on = S.sel && S.sel.kind === 'part' && S.sel.id === p.id, e = make('button', '', `part${here === p.id ? ' here' : ''}${on ? ' on' : ''}${S.drag && S.drag.part === p.id ? ' held' : ''}`); e.dataset.id = p.id;
      Object.assign(e.style, { left: x + 'px', width: w - 3 + 'px', padding: w < 44 ? '0 5px' : x < 0 && x + w > 70 ? `0 9px 0 ${9 - x}px` : '' }); e.append(p.name); if (w > 116) e.append(make('em', T.bars(p.len / BAR))); if (room) e.append(heardIn(p)); if (w > 24) e.append(make('i')); e.setAttribute('aria-label', `${p.name}, ${T.bars(p.len / BAR)}`); return e;
    }).filter(Boolean);
    if (!ghost) { const e = make('button'); e.id = 'more'; e.innerHTML = PLUS; e.title = 'Add a part'; e.setAttribute('aria-label', 'Add a part'); e.style.left = Math.min(at * k - sx + 2, room ? W - 38 : 1e9) + 'px'; list.push(e); }
    box.replaceChildren(...list); $('make').classList.toggle('gone', !ghost || S.phase !== 'rest'); $('make').inert = !ghost; strip.here = here;
  }
  const called = id => id === 'own' && shown.tracks.own ? shown.tracks.own[0] : track(id).name, name = b => called(b.tr), does = (n, one, many) => `${n} ${/^(Drums|Chords|Vocals)$/.test(n) ? many : one}`, alike = b => song.blocks.filter(x => x.tr === b.tr && x.ph === b.ph);
  function tools() {
    const box = $('tools'), s = S.sel; box.replaceChildren(); box.hidden = !s || S.phase !== 'rest' || !!S.drag || S.view === 'stage'; if (box.hidden) return;
    const add = (text, fn, tip) => { const b = make('button', text); if (tip) b.title = tip; b.addEventListener('click', fn); box.append(b); return b; }, title = (a, b) => { const e = make('span', a); e.append(make('em', b)); box.append(e); };
    let x = 0, w = 0, y = 0, h = 0;
    if (s.kind === 'blocks') {
      const bs = s.ids.map(id => T.find(song, id)).filter(Boolean); if (!bs.length) { box.hidden = true; return; } const b = bs[0], r = rows[b.tr], same = alike(b), id = T.fresh();
      title(bs.length > 1 ? `${bs.length} blocks` : T.phrases[b.ph].name, bs.length > 1 ? '' : `  ${T.bars(b.len / BAR)}`);
      if (S.open) add('Done', () => { S.open = null; refresh(); }); else if (bs.length === 1 && b.ph !== 'voice') add('Notes', () => { S.open = { id: b.id, tr: b.tr }; refresh(); }, 'See the notes');
      add('Copy', () => { const last = Math.max(...bs.map(end)) - b.at; commit(null, `Copied ${name(b)}`, steps.move(s.ids, last, null, id)); S.sel = { kind: 'blocks', ids: s.ids.map(i => `${i}~${id}`) }; refresh(); }, 'Again right behind it, ⌘D');
      if (bs.some(b => b.at < S.pos && end(b) > S.pos)) add('Cut here', () => { const at = Math.round(S.pos); commit(null, `Cut ${name(b)} at bar ${Math.floor(at / BAR) + 1}`, steps.split(s.ids, at, id)); }, 'Cut at the needle, S');
      if (same.length > bs.length) add(`All ${same.length} like this`, () => { S.sel = { kind: 'blocks', ids: same.map(b => b.id) }; refresh(); }, 'Select every place where the same is played');
      add('Delete', erase, 'Delete');
      x = b.at * goal.ppb - goal.sx; w = b.len * goal.ppb; y = TOP + r.y; h = r.h;
    } else if (s.kind === 'part') {
      const p = song.parts.find(p => p.id === s.id); if (!p) { box.hidden = true; return; } const id = T.fresh(), n = p.len / BAR, long = by => commit(null, `${p.name} is ${T.bars(n + by)} long`, steps.last(p.id, (n + by) * BAR));
      const input = make('input'); input.type = 'text'; input.id = 'part-name'; input.value = p.name; input.maxLength = 24; input.setAttribute('aria-label', 'Name of the part'); input.addEventListener('change', () => { const t = input.value.trim(); if (t && t !== p.name) commit(null, `${p.name} is called ${t}`, steps.rename(p.id, t)); }); box.append(input);
      if (n > 1) add('−', () => long(n > 4 ? -4 : -1)).setAttribute('aria-label', 'Shorter'); title(T.bars(n), ''); add('+', () => long(n >= 4 ? 4 : 1)).setAttribute('aria-label', 'Longer');
      add('Copy', () => commit(null, `Copied ${p.name}`, steps.again(p.id, id)), 'Again right behind it, ⌘D');
      const other = all.filter(v => v !== cur()).map(v => [v, fold(v, v.at)]).find(([, o]) => o.parts.some(q => q.id === p.id)); if (other) add(`Take it from “${other[0].name}”`, () => commit(null, `${p.name} is the one from “${other[0].name}”`, steps.take(p.id, other[1], id)));
      if (song.parts.length > 1) add('Delete', erase, 'Delete');
      x = T.startOf(song, p.id) * goal.ppb - goal.sx; w = p.len * goal.ppb; y = 34; h = 4; if (S.view === 'studio') x = 0;
    } else {
      const r = rows[s.tr]; if (!r) { box.hidden = true; return; } const known = [...new Set(cur().steps.slice(0, now(cur())).length ? song.blocks.filter(b => b.tr === s.tr).map(b => b.ph) : [])].slice(0, 3), id = T.fresh();
      title(called(s.tr), `  bars ${s.at / BAR + 1} to ${(s.at + s.len) / BAR}`);
      known.forEach(ph => add(T.phrases[ph].name, () => { commit(null, `${T.phrases[ph].name} at bar ${s.at / BAR + 1}`, steps.lay(T.block(id, s.tr, ph, s.at, s.len))); S.sel = { kind: 'blocks', ids: [id] }; refresh(); }, 'Play this here too'));
      x = s.at * goal.ppb - goal.sx; w = s.len * goal.ppb; y = TOP + r.y; h = r.h;
    }
    const bw = box.offsetWidth, bh = box.offsetHeight; box.style.left = clamp(x + w / 2 - bw / 2, 0, Math.max(0, W - bw)) + 'px'; box.style.top = (y - bh - 7 > 74 ? y - bh - 7 : Math.min(y + h + 7, Ht - bh)) + 'px';
  }
  function erase() {
    const s = S.sel; if (!s) return; S.sel = null; S.open = null;
    if (s.kind === 'blocks') { const b = T.find(song, s.ids[0]); if (b) commit(null, s.ids.length > 1 ? `Took out ${s.ids.length} blocks` : `Took out ${name(b)} from bar ${b.at / BAR + 1}`, steps.remove(s.ids)); }
    else if (s.kind === 'part' && song.parts.length > 1) commit(null, `Took out ${song.parts.find(p => p.id === s.id).name}`, steps.drop(s.id)); else refresh();
  }
  const select = s => { S.sel = s; if (S.phase === 'ask') S.phase = 'rest'; S.news = null; refresh(true); };

  /* ---- Dragging ---- */
  const unit = () => goal.ppb > 13 ? 1 : BAR, snap = v => Math.round(v / unit()) * unit(), beatAt = x => (x - $('view').getBoundingClientRect().left + goal.sx) / goal.ppb, rowAt = y => { const t = y - $('hits').getBoundingClientRect().top; return rowList.find(r => t >= r.y - 3 && t < r.y + r.h + 3); };
  $('hits').addEventListener('pointerdown', e => {
    if (e.button || S.phase === 'think' || S.phase === 'listen') return; const hit = e.target.closest('.blk'), row = rowAt(e.clientY); $('hits').setPointerCapture(e.pointerId);
    if (hit) { const b = T.find(song, hit.dataset.id), side = e.target.tagName === 'I' ? (e.target === hit.firstChild ? 'left' : 'right') : 'move', ids = S.sel && S.sel.kind === 'blocks' && S.sel.ids.includes(b.id) ? S.sel.ids : [b.id]; S.hold = { x: e.clientX, y: e.clientY, b, side, ids, id: T.fresh() }; }
    else if (row) S.hold = { x: e.clientX, y: e.clientY, gap: true, row, from: beatAt(e.clientX) };
  });
  $('hits').addEventListener('pointermove', e => {
    const h = S.hold; if (!h) { const b = e.target.closest('.blk'), id = b ? b.dataset.id : null; if (id !== hot) { hot = id; dirty = true; } return; }
    if (!S.drag) { if (Math.hypot(e.clientX - h.x, e.clientY - h.y) < 5) return; S.drag = { ids: h.gap ? [] : h.ids }; $('tools').hidden = true; }
    if (h.gap) { const a = Math.floor(Math.min(h.from, beatAt(e.clientX)) / BAR) * BAR, z = Math.ceil(Math.max(h.from, beatAt(e.clientX)) / BAR) * BAR; S.sel = gap(h.row.id, Math.max(0, a), z, h.from); spots(); return; }
    const by = (e.clientX - h.x) / goal.ppb, b = h.b;
    if (h.side === 'move') { const d = Math.max(-Math.min(...h.ids.map(i => T.find(song, i).at)), snap(by)), row = rowAt(e.clientY), to = h.ids.length === 1 && T.swaps(b.tr) && row && row.id !== b.tr && T.swaps(row.id) ? row.id : null; h.d = d; h.to = to; h.copy = e.altKey ? h.id : null; h.run = steps.move(h.ids, d, to, h.copy); if (h.copy) S.drag.ids = h.ids.map(i => `${i}~${h.copy}`); }
    else { const from = h.side === 'left' ? Math.max(0, Math.min(snap(b.at + by), end(b) - unit())) : b.at, to = h.side === 'right' ? Math.max(snap(end(b) + by), b.at + unit()) : end(b); h.from = from; h.len = to - from; h.run = steps.size(b.id, from, to); }
    shown = h.run(song); settle(true); spots(); dirty = true;
  });
  function drop() {
    const h = S.hold, was = S.drag; S.hold = null; S.drag = null; if (!h) return;
    if (!was) {
      if (h.gap) { const g = gap(h.row.id, Math.floor(h.from / BAR) * BAR, null, h.from); select(S.sel && S.sel.kind !== 'gap' ? null : g && !(S.sel && S.sel.kind === 'gap' && S.sel.at === g.at && S.sel.tr === g.tr) ? g : null); }
      else if (drop.shift && S.sel && S.sel.kind === 'blocks') { const on = S.sel.ids.includes(h.b.id), ids = on ? S.sel.ids.filter(i => i !== h.b.id) : [...S.sel.ids, h.b.id]; select(ids.length ? { kind: 'blocks', ids } : null); }
      else { const isIt = S.sel && S.sel.kind === 'blocks' && S.sel.ids.length === 1 && S.sel.ids[0] === h.b.id; if (S.open && S.open.id !== h.b.id) S.open = { id: h.b.id, tr: h.b.tr }; select(isIt && !S.open ? null : { kind: 'blocks', ids: [h.b.id] }); }
      return;
    }
    if (h.gap) { select(S.sel); return; }
    if (!h.run || (h.side === 'move' ? !h.d && !h.to : h.from === h.b.at && h.len === h.b.len)) { refresh(true); return; }
    const n = h.ids.length > 1 ? `${h.ids.length} blocks` : name(h.b), text = h.side !== 'move' ? `${h.ids.length > 1 ? `${n} play` : does(n, 'plays', 'play')} for ${h.len % BAR ? `${h.len} beats` : T.bars(h.len / BAR)}` : h.to ? `The ${does(called(h.to), 'plays', 'play').toLowerCase()} what the ${name(h.b).toLowerCase()} played` : `${h.copy ? 'Copied' : 'Moved'} ${n} to bar ${Math.floor((h.b.at + h.d) / BAR) + 1}`;
    S.sel = { kind: 'blocks', ids: h.copy ? h.ids.map(i => `${i}~${h.copy}`) : h.ids }; commit(null, text, h.run);
  }
  $('hits').addEventListener('pointerup', e => { drop.shift = e.shiftKey; drop(); }); $('hits').addEventListener('pointercancel', () => { S.hold = S.drag = null; refresh(true); });
  $('hits').addEventListener('dblclick', e => { const b = under(e); if (b && T.find(song, b.dataset.id).ph !== 'voice') { S.open = S.open ? null : { id: b.dataset.id, tr: T.find(song, b.dataset.id).tr }; S.sel = { kind: 'blocks', ids: [b.dataset.id] }; refresh(); } });
  // While a pointer is held, clicks go to whoever holds it. This finds the block that really lies there.
  const under = e => document.elementsFromPoint(e.clientX, e.clientY).map(x => x.closest('.blk')).find(Boolean);
  /** The free stretch around a place, four bars of it unless somebody drew more. */
  function gap(tr, a, z, from) {
    const list = song.blocks.filter(b => b.tr === tr), left = Math.max(0, ...list.filter(b => end(b) <= from).map(end)), right = Math.min(Math.max(total(), a + BAR), ...list.filter(b => b.at > from).map(b => b.at));
    if (z === null) { a -= a % 16; z = a + 16; } a = Math.max(left, a); return { kind: 'gap', tr, at: a, len: Math.max(BAR, Math.min(z, right) - a) };
  }

  // The strip is drawn anew after each click, so a double click is counted here.
  const strip2 = $('parts'), inside = id => { S.pos = T.startOf(song, id); if (S.playing) play(S.pos); S.sel = null; show('studio'); }; let twice = {};
  strip2.addEventListener('pointerdown', e => { const p = e.target.closest('.part'); if (e.button || !p || S.phase !== 'rest') return; strip2.setPointerCapture(e.pointerId); const part = song.parts.find(q => q.id === p.dataset.id); S.hold = { part, x: e.clientX, size: e.target.tagName === 'I', at: T.startOf(song, part.id) }; });
  strip2.addEventListener('pointermove', e => {
    const h = S.hold; if (!h || !h.part || S.view !== 'song') return; if (!S.drag) { if (Math.abs(e.clientX - h.x) < 5 || ghost) return; S.drag = { part: h.part.id }; $('tools').hidden = true; } const by = (e.clientX - h.x) / goal.ppb;
    if (h.size) { h.len = Math.max(BAR, Math.round((h.part.len + by) / BAR) * BAR); h.run = steps.last(h.part.id, h.len); }
    else { const mid = h.at + h.part.len / 2 + by, rest = song.parts.filter(p => p.id !== h.part.id); let at = 0, to = 0; for (const p of rest) { if (mid > at + p.len / 2) to++; at += p.len; } h.to = to; h.run = steps.order(h.part.id, to); }
    shown = h.run(song); settle(true); spots(); strip(); dirty = true;
  });
  strip2.addEventListener('pointerup', () => {
    const h = S.hold, was = S.drag; S.hold = S.drag = null; if (!h || !h.part) return; const p = h.part;
    if (!was) { const t = performance.now(), again = twice.id === p.id && t - twice.t < 380; twice = { id: p.id, t }; if (again && S.view === 'song') { inside(p.id); return; } if (S.view === 'studio') { if (S.loop) S.loopPart = p.id; ring = region(); seek(T.startOf(song, p.id)); } const isIt = S.sel && S.sel.kind === 'part' && S.sel.id === p.id; if (S.loop && !isIt) { S.loopPart = p.id; rebase(S.pos); ring = region(); } select(isIt ? null : { kind: 'part', id: p.id }); return; }
    if (h.size ? h.len === p.len : h.to === song.parts.indexOf(p)) { refresh(true); return; }
    commit(null, h.size ? `${p.name} is ${T.bars(h.len / BAR)} long` : `Moved ${p.name}`, h.run);
  });
  strip2.addEventListener('pointercancel', () => { S.hold = S.drag = null; refresh(true); });
  strip2.addEventListener('click', e => { if (e.target.closest('#more')) { const id = T.fresh(); commit(null, 'Added a part', steps.extra(id, `Part ${song.parts.length + 1}`)); S.sel = { kind: 'part', id }; refresh(); } });
  let ruling = false; const rulerSeek = e => { const p = beatAt(e.clientX); if (p < total()) seek(goal.ppb > 13 ? Math.floor(p) : Math.floor(p / BAR) * BAR); };
  $('ruler').addEventListener('pointerdown', e => { ruling = true; $('ruler').setPointerCapture(e.pointerId); rulerSeek(e); }); $('ruler').addEventListener('pointermove', e => { if (ruling && !S.playing) rulerSeek(e); }); $('ruler').addEventListener('pointerup', () => { ruling = false; });

  const zoomBy = (f, x = W / 2) => { if (S.view !== 'song') return; const b = (goal.sx + x) / goal.ppb; S.open = null; S.zoom = clamp(goal.ppb * f, 1, 90); S.sx = b * S.zoom - x; layout(); };
  $('view').addEventListener('wheel', e => { if (S.view !== 'song' || S.open) return; if (e.ctrlKey || e.metaKey) { e.preventDefault(); zoomBy(Math.exp(-e.deltaY * .01), e.clientX - $('view').getBoundingClientRect().left); Object.assign(view, goal); } else if (S.zoom) { e.preventDefault(); S.sx += Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY; layout(true); } }, { passive: false });
  $('in').addEventListener('click', () => zoomBy(1.8)); $('out').addEventListener('click', () => zoomBy(1 / 1.8)); $('fit').addEventListener('click', () => { S.zoom = null; S.open = null; layout(); });

  /* ---- Asking. In the preview a few sentences stand for whatever you would say. ---- */
  let target = [], run = 0;
  const chorus = p => /chorus/i.test(p.name);
  function ideas() {
    const s = S.sel, list = [];
    if (S.view === 'sounds') return H.lab.ideas();
    if (s && s.kind === 'part') {
      const p = song.parts.find(p => p.id === s.id), a = T.startOf(song, p.id), inside = song.blocks.filter(b => b.at < a + p.len && end(b) > a), ids = inside.map(b => b.id);
      if (!inside.some(b => b.ph === 'chorus-chords')) list.push({ say: 'Its own chords and a longer melody', did: `${p.name} has chords and a melody of its own, eight bars before anything repeats`, run: steps.chorus(q => q.id === p.id), ids });
      if (inside.some(b => !['chords', 'lead', 'voice'].includes(b.tr))) list.push({ say: 'Only chords and melody', did: `${p.name} is only chords and melody`, run: steps.bare(p.id), ids });
      list.push({ say: 'Twice as long', did: `${p.name} is ${T.bars(p.len / 2)} long`, run: steps.last(p.id, p.len * 2), ids });
    } else if (s && s.kind === 'blocks') {
      const bs = s.ids.map(i => T.find(song, i)).filter(Boolean), b = bs[0]; if (!b) return []; const where = bs.length > 1 ? `in ${bs.length} places` : `at bar ${b.at / BAR + 1}`;
      if (b.ph !== 'voice') list.push({ say: 'Calmer here', did: `${does(name(b), 'is', 'are')} calmer ${where}`, run: steps.swap(s.ids, x => T.calmer(x.ph)), ids: s.ids });
      if (b.tr === 'drums') { const id = T.fresh(); list.push({ say: 'End it with a drum fill', did: 'A drum fill leads into the next part', run: steps.lay(...bs.map((x, i) => T.block(`${id}-${i}`, 'drums', 'fill', end(x) - BAR, BAR))), ids: s.ids }); }
      else if (T.swaps(b.tr) && b.tr !== 'own') list.push({ say: 'An octave higher', did: `${does(name(b), 'is', 'are')} an octave higher ${where}`, run: steps.swap(s.ids, x => T.higher(x.ph)), ids: s.ids });
    } else if (s) {
      const id = T.fresh(); list.push(s.tr === 'drums' || s.tr === 'tamb' ? { say: 'Drums again, with a fill at the end', did: `Drums from bar ${s.at / BAR + 1}, with a fill at the end`, run: steps.lay(T.block(id, 'drums', 'drums', s.at, s.len - (s.len > BAR ? BAR : 0)), T.block(id + 'f', 'drums', 'fill', s.at + s.len - BAR, BAR)), ids: [] } : s.tr === 'voice' ? { say: 'My recording here, in one piece', did: 'Your recording plays in one piece', run: steps.lay(T.block(id, 'voice', 'voice', s.at, 64)), ids: [] } : { say: 'Something here that answers the melody', did: `${does(called(s.tr), 'answers', 'answer')} the melody from bar ${s.at / BAR + 1}`, run: steps.lay(T.block(id, s.tr, T.answer(s.tr), s.at, s.len)), ids: [] });
    } else if (isLoop()) list.push({ say: 'Make it a song', song: true, did: 'A whole song from your loop, 80 bars', run: steps.arrange, ids: song.blocks.map(b => b.id) });
    else {
      if (song.parts.some(p => chorus(p)) && !song.blocks.some(b => b.ph === 'chorus-chords')) list.push({ say: 'Give every chorus its own chords and a longer melody', did: 'Every chorus has its own chords, and a melody that runs for eight bars', run: steps.chorus(chorus), ids: song.blocks.filter(b => chorus(T.partAt(song, b.at))).map(b => b.id) });
      const last = song.parts.filter(p => chorus(p) && p.len >= 64).pop(); if (last && !song.tracks.voice) { const id = T.fresh(), at = T.startOf(song, last.id); list.push({ say: 'Put my recording over the last chorus, in one piece', did: 'Your recording, 16 bars in one piece', run: steps.lay(T.block(id, 'voice', 'voice', at, 64)), ids: [] }); }
      if (!all.some(v => v.name === 'Slower')) list.push({ say: 'Try a slower version, and keep this one', did: '104 beats a minute, with softer chords', version: 'Slower', run: steps.slower, ids: song.blocks.map(b => b.id) });
    }
    return list;
  }
  const wait = ms => new Promise(ok => setTimeout(ok, ms));
  async function say(i) {
    const me = ++run; S.phase = 'listen'; target = i.ids || []; if (audio) audio.talk(true); S.words = ''; dock(); tools(); strip();
    for (const w of i.say.split(' ')) { S.words += (S.words ? ' ' : '') + w; dock(); await wait(70 + w.length * 16); if (me !== run) return; }
    await wait(320); if (me !== run) return; S.phase = 'think'; if (audio) audio.talk(false); dirty = true; dock();
    await wait(i.wait || 1100); if (me !== run) return; S.phase = 'rest';
    if (i.act) { i.act(); refresh(); return; }
    if (i.version) branch(i.version, now(cur()));
    if (i.song) { S.loop = false; S.zoom = null; }
    const s = S.sel; commit(i.say, i.did, i.run); if (s && s.kind === 'gap') S.sel = null; if (i.song) play(0); refresh();
  }
  function cancel() { run++; S.phase = 'rest'; if (audio) audio.talk(false); }
  $('make').addEventListener('click', () => { sound(); say({ ...ideas()[0], wait: 500 }); });
  $('mic').addEventListener('click', () => { if (S.phase === 'listen' || S.phase === 'think') cancel(); else { S.phase = S.phase === 'ask' ? 'rest' : 'ask'; S.news = null; } refresh(); });

  function dock() {
    app.classList.toggle('playing', S.playing); app.classList.toggle('listening', S.phase === 'listen' || S.phase === 'ask'); $('play').setAttribute('aria-label', S.playing ? 'Pause' : 'Play');
    const line = $('line'), act = $('act'), s = S.sel, put = (a, b) => { line.replaceChildren(a); if (b) line.append(' ', make('em', b)); }; act.hidden = true; const button = (t, fn) => { act.hidden = false; act.textContent = t; act.onclick = fn; };
    if (S.phase === 'listen') put(S.words); else if (S.phase === 'think') { put('Codex', 'is on it'); button('Never mind', () => { cancel(); refresh(); }); }
    else if (S.phase === 'ask') put('Listening', 'say what should change');
    else if (S.peek !== null && S.view !== 'sounds') { put('The song as it was then'); button('Back to the latest', latest); }
    else if (S.news) { put(S.news.text, S.news.more); if (S.news.undo) button('Undo', S.news.back || undo); else if (S.news.redo) button('Redo', redo); }
    else if (S.view === 'sounds') put('Hold Space', 'and say what it should sound like');
    else if (s && S.view !== 'stage') { const what = s.kind === 'part' ? (song.parts.find(p => p.id === s.id) || {}).name : s.kind === 'gap' ? `Bars ${s.at / BAR + 1} to ${(s.at + s.len) / BAR}` : s.ids.length > 1 ? `These ${s.ids.length} blocks` : T.find(song, s.ids[0]) ? name(T.find(song, s.ids[0])) : ''; put(what + '.', 'Say what should happen here'); }
    else put('Hold Space', 'and say what you want');
    const list = S.phase === 'ask' || S.phase === 'rest' && S.view !== 'stage' && (s || S.view === 'sounds') ? ideas() : [], box = $('ideas'); box.replaceChildren(...list.map(i => { const b = make('button', `“${i.say}”`); b.addEventListener('click', () => { sound(); say(i); }); return b; }));
    if (list.length) { box.prepend(make('span', 'In this preview, say')); if (S.view === 'sounds') app.style.setProperty('--dock', $('dock').offsetHeight + 42 + 'px'); }
    const v = cur(), lab = S.view === 'sounds' && H.lab; $('undo').disabled = lab ? !lab.can(-1) : S.peek === null && v.at <= 1; $('redo').disabled = lab ? !lab.can(1) : S.peek !== null || v.at >= v.steps.length;
  }

  /* ---- History ---- */
  function chips(box, list, on, choose, rename, add) {
    box.replaceChildren(...list.map((v, i) => { const b = make('button', v.name); b.setAttribute('aria-pressed', i === on); b.title = i === on ? 'Click to rename it' : 'Hear this one, at the same place in the song'; b.addEventListener('click', () => { if (i !== on) return choose(i); const n = make('input'); n.type = 'text'; n.value = v.name; n.maxLength = 24; n.setAttribute('aria-label', 'Name'); let over = false; const done = () => { if (over) return; over = true; rename(v, n.value.trim() || v.name); }; n.addEventListener('blur', done); n.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === 'Escape') done(); }); b.replaceWith(n); n.focus(); n.select(); }); return b; }));
    const p = make('button', '', 'plus'); p.innerHTML = PLUS; p.setAttribute('aria-label', add[0]); p.title = add[0]; p.addEventListener('click', add[1]); box.append(p);
  }
  function past() {
    const v = cur(), n = now(v), list = $('steps'), keep = list.scrollTop;
    chips($('versions'), all, S.v, go, (v, t) => { v.name = t; refresh(true); }, ['New version from here', () => { branch(null, n); S.news = { text: cur().name, more: 'begins here. The other one stays as it is' }; refresh(); }]);
    list.replaceChildren(...v.steps.map((d, i) => {
      const li = make('li', '', `${i >= n ? 'later' : ''}${i === n - 1 ? ' now' : ''}${d.on ? '' : ' out'}`), b = make('button', '', 'step'); if (d.said) b.append(make('b', d.said)); b.append(make('span', d.did)); if (!d.on) b.append(make('u', 'Left out'));
      b.addEventListener('click', () => { const i2 = v.steps.indexOf(d); S.peek = i2 + 1 === v.at ? null : i2 + 1; S.chosen = S.chosen === d.id && S.peek === null ? null : d.id; S.sel = null; S.news = null; refresh(); }); li.append(b);
      if (S.chosen === d.id) { const box = make('div', '', 'do'), add = (t, fn) => { const x = make('button', t); x.addEventListener('click', fn); box.append(x); }; if (S.peek !== null) add('Go on from here', () => { const old = v.name; branch(null, i + 1); S.news = { text: cur().name, more: `goes on from here. “${old}” stays as it is` }; refresh(); }); add(d.on ? 'Leave out only this' : 'Put it back', () => { d.on = !d.on; S.peek = null; S.chosen = null; S.news = { text: d.on ? `Back in: ${d.did}` : `Left out: ${d.did}`, undo: true, back: () => { d.on = !d.on; S.news = null; refresh(); } }; refresh(); }); li.append(box); }
      all.filter(o => o !== v && (o.from && o.from.after === d.id || v.from && v.from.id === o.id && v.from.after === d.id)).forEach(o => { const f = make('button', `“${o.name}” goes another way`, 'fork'); f.addEventListener('click', () => go(all.indexOf(o))); li.append(f); }); return li;
    }));
    list.scrollTop = keep; const li = list.children[n - 1]; if (li && past.n !== v.id + n) { past.n = v.id + n; if (S.peek === null) list.scrollTop = li.offsetTop + li.offsetHeight - list.clientHeight + 10; }
  }

  /** Everything follows from the steps. */
  function refresh(isQuick) {
    const bpm = song.bpm; song = shown = fold(cur(), now(cur())); if (S.sel && S.sel.kind === 'blocks') { const ids = S.sel.ids.filter(i => T.find(song, i)); S.sel = ids.length ? { kind: 'blocks', ids } : null; } if (S.sel && S.sel.kind === 'part' && !song.parts.some(p => p.id === S.sel.id)) S.sel = null; if (S.open && !T.find(song, S.open.id)) S.open = null;
    if (S.pos >= total()) S.pos = S.pos % total(); rebase(S.pos); ring = region(); $('loop').setAttribute('aria-pressed', !!ring); if (audio && bpm !== song.bpm) audio.tempo(song.bpm);
    levels(); layout(); settle(isQuick); past(); dock(); heard();
  }

  /* ---- Tracks ---- */
  TRACKS.forEach(t => {
    const b = make('div', '', 'trk'), side = make('div'), inst = make('span'), name = make('b', t.name), slider = make('input'), m = S.mix[t.id], tog = (letter, label, k) => { const x = make('button', letter, k); x.setAttribute('aria-label', `${label} ${t.name}`); x.setAttribute('aria-pressed', false); x.addEventListener('click', () => { m[k] = !m[k]; heard(); }); side.append(x); return x; };
    const mute = tog('M', 'Mute', 'mute'), solo = tog('S', 'Play only', 'solo'); Object.assign(slider, { type: 'range', min: 0, max: 150, value: 100, id: 'level-' + t.id }); slider.setAttribute('aria-label', `${t.name} level`); slider.style.setProperty('--c', D.css(t.id)); slider.addEventListener('input', () => { m.level = slider.value / 100; heard(); });
    b.append(name, inst, side, slider); $('heads').append(b); heads[t.id] = { box: b, inst, name, slider, mute, solo };
  });
  function heard() { levels(); for (const t of TRACKS) { const h = heads[t.id], m = S.mix[t.id]; h.mute.setAttribute('aria-pressed', m.mute); h.solo.setAttribute('aria-pressed', m.solo); h.box.classList.toggle('off', gain(t.id) === 0); h.slider.style.setProperty('--v', m.level / 1.5 * 100 + '%'); } dirty = true; }

  /* ---- Screens ---- */
  let light3d = null;
  function show(v) {
    if (v === S.view) return; S.view = v; S.open = null; if (S.phase === 'ask') S.phase = 'rest'; if (v !== 'song') S.sel = v === 'studio' ? S.sel : null; S.news = null; app.dataset.view = v; app.classList.remove('history'); document.querySelectorAll('#views button').forEach(b => b.setAttribute('aria-pressed', b.dataset.view === v)); $('open').textContent = v === 'sounds' ? 'My pack' : 'History'; up = 0;
    if (v === 'sounds' && S.playing) pause();
    if (v === 'stage' && !light3d) { light3d = H.ring.create($('ring')); } measure(); refresh(true); if (H.lab) H.lab.show(v === 'sounds'); if (H.why) H.why.show();
  }
  document.querySelectorAll('#views button[data-view]').forEach(b => { b.setAttribute('aria-pressed', b.dataset.view === S.view); b.addEventListener('click', () => show(b.dataset.view)); });

  /* ---- One frame ---- */
  let last = 0; const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`; let shownTime = '';
  function frame(t) {
    requestAnimationFrame(frame); const dt = clamp((t - last) / 1000, 0, .1); last = t; if (document.hidden) return;
    if (S.playing) {
      free += dt / spb(); const p = place(beat()); S.pos = Math.max(p, 0);
      if (!ring && S.pos >= total()) { pause(); S.pos = 0; free = 0; S.news = { text: `That was the whole song, ${clock(total() * spb())}`, end: true }; dock(); layout(); }
      const part = T.partAt(song, S.pos).id; if (part !== strip.here && !S.drag) { if (S.view === 'studio') layout(); else strip(); }
      if (S.zoom && S.view === 'song' && !S.drag && !S.hold) { const x = S.pos * goal.ppb - goal.sx; if (x > W * .86 || x < 0) { S.sx = S.pos * goal.ppb - W * .12; layout(); } }
      if (audio) { const b = song.tracks.voice && gain('voice') ? T.at(song, 'voice', S.pos) : null, n = b && T.heard(b, S.pos - 4, S.pos + .001).filter(n => n.b + n.d > S.pos).pop(); if (n) audio.hum(n.m, .62 * gain('voice')); else if (frame.hum) audio.hum(0, 0); frame.hum = !!n; }
    }
    const timer = `${clock(S.pos * spb())} / ${clock(total() * spb())}`; if (timer !== shownTime) { shownTime = timer; $('time').innerHTML = `<b>${clock(S.pos * spb())}</b> / ${clock(total() * spb())}`; }
    if (S.view === 'stage') { if (light3d) light3d.frame(dt, { song, pos: S.pos, playing: S.playing, gain, spb: spb(), calm: calm.matches }); } else if (S.view === 'sounds') H.lab.frame(dt, t / 1000); else {
      const goal = S.playing ? 1 : 0, busy = S.playing || live > .004 || up < 1; live += (goal - live) * (1 - Math.exp(-dt * 6)); up = Math.min(1, up + dt * 2.6); boxy += ((S.view === 'song' ? 1 : 0) - boxy) * (1 - Math.exp(-dt * 7)); let isNew = false;
      if (ease(dt) || dirty || S.phase === 'think') { dirty = false; isNew = true; paint(t / 1000); } shine();
      if (glow && (busy || isNew)) glow.frame({ view: [ox, 0, W, 1], ppb: view.ppb, sx: view.sx, pos: S.pos, spb: spb(), pace: Math.pow(clamp(view.ppb / 56, .02, 1), .55), live, box: boxy, rest: .20 + .07 * boxy, time: calm.matches ? 0 : t / 1000, ring: ring ? [ring[0], ring[1] - ring[0]] : [0, 0], exposure: up * (2 - up) });
    }
  }

  /* ---- Keys and buttons ---- */
  $('play').addEventListener('click', toggle); $('loop').addEventListener('click', () => setLoop(!S.loop));
  const back = () => S.view === 'sounds' ? H.lab.undo() : undo(), forth = () => S.view === 'sounds' ? H.lab.redo() : redo(); $('undo').addEventListener('click', back); $('redo').addEventListener('click', forth);
  $('open').addEventListener('click', () => { const on = app.classList.toggle('history'); $('open').setAttribute('aria-expanded', on); });
  addEventListener('keydown', e => {
    if (e.target.matches('input[type=text]')) return; const cmd = e.metaKey || e.ctrlKey, k = e.key.toLowerCase();
    if (cmd && k === 'z') { e.preventDefault(); e.shiftKey ? forth() : back(); } else if (cmd && k === 'd') { e.preventDefault(); const b = [...$('tools').querySelectorAll('button')].find(b => b.textContent === 'Copy'); if (b && !$('tools').hidden) b.click(); } else if (cmd || e.altKey) return;
    else if (e.code === 'Space') { if (e.target.matches('button:focus-visible')) return; e.preventDefault(); if (!e.repeat) toggle(); }
    else if (k === 'escape') { if (S.phase !== 'rest') cancel(); else if (S.open) S.open = null; else S.sel = null; S.news = null; if (H.why) H.why.close(); refresh(); }
    else if (/^[1245]$/.test(k)) { const v = { 1: 'stage', 2: 'studio', 4: 'song', 5: 'sounds' }[k]; if (v) show(v); }
    else if (S.view === 'sounds' || S.view === 'stage') return;
    else if (k === 'l') setLoop(!S.loop); else if (k === 'backspace' || k === 'delete') erase(); else if (k === 's') { const b = [...$('tools').querySelectorAll('button')].find(b => b.textContent === 'Cut here'); if (b) b.click(); }
    else if ((k === 'arrowleft' || k === 'arrowright') && S.sel && S.sel.kind === 'blocks' && !e.target.matches('input')) { e.preventDefault(); const by = (k === 'arrowleft' ? -1 : 1) * unit(), b = T.find(song, S.sel.ids[0]); if (b.at + by >= 0) commit(null, `Moved ${name(b)} to bar ${Math.floor((b.at + by) / BAR) + 1}`, steps.move(S.sel.ids, by)); }
  });
  // A click with the mouse leaves no button waiting for the space bar.
  document.addEventListener('click', e => { const b = e.detail && e.target.closest('button'); if (b) b.blur(); });
  document.addEventListener('visibilitychange', () => { if (document.hidden && S.playing) { pause(); S.away = true; } else if (!document.hidden && S.away) { S.away = false; play(); } });

  H.app = { S, all, glow, show, commit, say, play, pause, sound, refresh, dock, chips, undo, get song() { return song; }, get audio() { return audio; }, gain, calm, make, PLUS, set news(n) { S.news = n; dock(); } };
  document.addEventListener('DOMContentLoaded', () => { measure(); layout(true); settle(true); for (const x of boxes.values()) x.a = 1; refresh(true); Object.assign(view, goal); new ResizeObserver(() => { measure(); layout(true); }).observe(app); requestAnimationFrame(t => { last = t; frame(t); }); });
})(window.Helium = window.Helium || {});
