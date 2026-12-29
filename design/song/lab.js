// Where sounds are made. One is large, and everything you do is heard at once.
(function (H) {
  'use strict';
  const { DIALS, get, shape, paint, colour, clamp } = H.sound, A = H.app, { S, make } = A, T = H.tune, $ = id => document.getElementById(id);
  const RECIPE = { bright: .6, size: .5, hard: .6, rough: .1, long: .4, far: .2 };
  const sounds = {}, forms = new Map(); let count = 0;
  const born = (name, line, wave, dials, kind = 'notes', root = 62) => { const id = 's' + ++count; sounds[id] = { id, name, line, wave, kind, root, past: [], next: [], ...RECIPE, ...dials }; return id; };

  const packs = [{ name: 'My sounds', ids: [
    born('Night brass', 'Soft trumpets from the end of a long street', 'brass', { bright: .47, size: .45, hard: .32, far: .62, long: .55 }),
    born('Ice bell', 'A thin bell with a long tail', 'glass', { bright: .8, size: .3, hard: .9, long: .72, far: .45 }, 'notes', 74),
    born('Big door', 'Something heavy falls shut', 'hit', { bright: .32, size: .7, hard: .8, long: .55, far: .4, rough: .3 }, 'hit', 45),
    born('Paper choir', 'Breathy voices, close to you', 'choir', { bright: .42, size: .6, hard: .12, long: .5, far: .3 }, 'notes', 62),
  ] }];
  let pack = 0, now = packs[0].ids[0], three = [], playing = null, isOn = false;
  const cur = () => sounds[now], gate = r => r.kind === 'hit' ? .1 : .3 + (1 - r.hard) * .5 + r.long * .5;

  // What somebody says, and what comes back. In the app the agent writes these recipes.
  const ASKS = [
    { say: 'Epic trumpets, like in a film trailer', make: () => [
      born('Wall of brass', 'Many trumpets and trombones, right in front of you', 'brass', { bright: .74, size: .95, hard: .66, rough: .34, long: .5, far: .3 }),
      born('Far-off fanfare', 'A whole army of horns behind the hills', 'brass', { bright: .56, size: .8, hard: .5, rough: .1, long: .74, far: .82 }),
      born('Golden three', 'Three bright trumpets with a sharp start', 'brass', { bright: .86, size: .36, hard: .92, rough: .16, long: .3, far: .22 }, 'notes', 65)] },
    { say: 'One hit that shakes the room', make: () => [
      born('Earthquake', 'Deep and slow to die away', 'hit', { bright: .3, size: 1, hard: .7, rough: .5, long: .85, far: .5 }, 'hit', 43),
      born('Iron gate', 'Metal, short and hard', 'hit', { bright: .72, size: .6, hard: 1, rough: .4, long: .4, far: .25 }, 'hit', 50),
      born('Thunder drum', 'A huge drum in a huge hall', 'hit', { bright: .42, size: .8, hard: .85, rough: .15, long: .6, far: .8 }, 'hit', 45)] },
    { say: 'Glass that sings', make: () => [
      born('Singing glass', 'A wet finger on the rim of a glass', 'glass', { bright: .5, size: .7, hard: .15, long: .85, far: .5 }, 'notes', 74),
      born('Raindrops', 'Small, short and close', 'glass', { bright: .9, size: .15, hard: 1, long: .25, far: .15 }, 'notes', 79),
      born('Church of ice', 'Bells in a very large room', 'glass', { bright: .66, size: .9, hard: .8, long: .8, far: .95 }, 'notes', 69)] },
  ];
  function ideas() {
    const r = cur(), list = ASKS.filter(a => !a.used).slice(0, 2).map(a => ({ say: a.say, wait: 900, act: () => { a.used = true; const ids = a.make(); three = ids; choose(ids[0]); A.news = { text: 'Three ideas.', more: 'Listen, and keep the ones you like' }; } }));
    list.push({ say: 'Darker, and further away', wait: 700, act: () => { change({ bright: clamp(r.bright - .2, 0, 1), far: clamp(r.far + .3, 0, 1) }); draw(); hit(r.root); A.news = { text: `${r.name} is darker and further away`, undo: true, back: undo }; } }); return list;
  }

  /* ---- Hearing ---- */
  const dials = r => Object.fromEntries(DIALS.map(d => [d[0], r[d[0]]]));
  function start(b, t, v) { const c = A.audio.ctx, s = c.createBufferSource(), g = c.createGain(); s.buffer = b; g.gain.value = v; s.connect(g); g.connect(out()); s.start(t); return s; }
  let end = null; function out() { const c = A.audio.ctx; if (!end) { end = c.createDynamicsCompressor(); end.threshold.value = -8; end.ratio.value = 8; const g = c.createGain(); g.gain.value = .8; end.connect(g); g.connect(c.destination); } return end; }
  /** A tap: the note as it is right now. */
  async function hit(midi) {
    if (!A.sound()) return; const r = cur(), me = playing = { id: r.id, t: 0 }, [b] = await Promise.all([get({ ...r }, midi, gate(r)), A.audio.ctx.resume()]); if (playing !== me) return;
    if (hit.last) try { hit.last.g ? 0 : hit.last.stop(A.audio.ctx.currentTime + .04); } catch (e) { /* over already */ }
    hit.last = start(b, A.audio.ctx.currentTime, .8); me.len = b.duration; me.go = performance.now();
  }
  /** A note in the song. `recipe` is a copy, so what happens here later doesn't change the song. */
  const used = {};
  function play(id, midi, d, t, v) { const u = used[id]; if (!u) return; const g = Math.max(.1, Math.round(d * 10) / 10), p = get(u, midi, u.kind === 'hit' ? .1 : g), go = b => start(b, Math.max(t, A.audio.ctx.currentTime), v); p.ready ? go(p.ready) : p.then(b => { if (A.audio.ctx.currentTime < t + .12) go(b); }); }

  const formOf = r => { const k = JSON.stringify([r.wave, r.root, dials(r)]); if (!forms.has(k)) forms.set(k, get({ ...r }, r.root, gate(r)).then(b => shape(b))); return forms.get(k); };
  function small(canvas, r) { const k = Math.min(devicePixelRatio || 1, 2); formOf(r).then(f => { const w = canvas.clientWidth || 84, h = canvas.clientHeight || 44, c = canvas.getContext('2d'); canvas.width = w * k; canvas.height = h * k; c.setTransform(k, 0, 0, k, 0, 0); paint(c, w, h, r, f, { quiet: true }); }); }

  /* ---- Changing ---- */
  function change(to) { const r = cur(); r.past.push(dials(r)); r.next = []; Object.assign(r, to); }
  const step = (a, b) => { const r = cur(); if (!r[a].length) return; r[b].push(dials(r)); Object.assign(r, r[a].pop()); draw(); hit(r.root); };
  const undo = () => { step('past', 'next'); A.news = null; }, redo = () => { step('next', 'past'); A.news = null; };
  function choose(id) { now = id; $('where').hidden = true; draw(); hit(cur().root); A.news = null; }

  const sliders = DIALS.map(([k, a, b]) => {
    const l = make('label'), i = make('input'); Object.assign(i, { type: 'range', min: 0, max: 100, id: 'dial-' + k }); i.setAttribute('aria-label', `${a} to ${b.toLowerCase()}`); l.append(make('span', a), make('span', b), i); $('dials').append(l); let was = null, wait = 0;
    i.addEventListener('input', () => { const r = cur(); if (!was) was = dials(r); r[k] = i.value / 100; i.style.setProperty('--v', i.value + '%'); clearTimeout(wait); wait = setTimeout(() => { load(); hit(r.root); }, 70); });
    i.addEventListener('change', () => { const r = cur(); if (was) { r.past.push(was); r.next = []; was = null; } A.dock(); side(); }); return [k, i];
  });
  const KEYS = [-12, -9, -7, -5, -2, 0, 2, 3, 5, 7, 10, 12, 15];
  $('keys').append(make('span', 'Lower'), ...KEYS.map((n, i) => { const b = make('button'); b.setAttribute('aria-label', n ? `${Math.abs(n)} steps ${n < 0 ? 'lower' : 'higher'}` : 'As it is'); const press = () => { b.classList.add('down'); hit(cur().root + n); setTimeout(() => b.classList.remove('down'), 180); }; b.addEventListener('pointerdown', press); b.addEventListener('click', e => { if (!e.detail) press(); }); b.dataset.key = 'asdfghjkl;\''[i] || ''; return b; }), make('span', 'Higher'));
  addEventListener('keydown', e => { if (!isOn || e.repeat || e.metaKey || e.ctrlKey || e.target.matches('input[type=text]')) return; const b = [...$('keys').querySelectorAll('button')].find(b => b.dataset.key && b.dataset.key === e.key.toLowerCase()); if (b) b.dispatchEvent(new PointerEvent('pointerdown')); });
  $('sound').addEventListener('click', () => hit(cur().root));
  $('called').addEventListener('change', () => { cur().name = $('called').value.trim() || cur().name; draw(); }); $('called').addEventListener('keydown', e => { if (e.key === 'Enter') $('called').blur(); });
  $('keep').addEventListener('click', () => { const p = packs[pack], at = p.ids.indexOf(now); if (at < 0) { p.ids.push(now); A.news = { text: `${cur().name} is in “${p.name}”`, undo: true, back: () => { p.ids = p.ids.filter(i => i !== p.ids[p.ids.length - 1]); A.news = null; draw(); } }; } else { p.ids.splice(at, 1); A.news = { text: `Took ${cur().name} out of “${p.name}”`, undo: true, back: () => { p.ids.splice(at, 0, now); A.news = null; draw(); } }; } draw(); });

  $('use').addEventListener('click', () => { const box = $('where'), open = box.hidden; box.hidden = !open; box.style.bottom = $('lab').getBoundingClientRect().bottom - $('use').getBoundingClientRect().top + 8 + 'px'; $('use').setAttribute('aria-expanded', open); if (!open) return; const song = A.song, add = (text, tr) => { const b = make('button'), i = make('i'); i.style.background = tr === 'own' ? '#fff' : H.draw.css(tr); b.append(i, text); b.addEventListener('click', () => into(tr)); box.append(b); };
    box.replaceChildren(make('p', 'Play it')); if (!song.tracks.own) add(song.parts.some(p => /chorus/i.test(p.name)) ? 'On a new track, in every chorus' : 'On a new track', 'own'); for (const t of [...T.TRACKS].reverse()) if (song.tracks[t.id] && T.swaps(t.id)) add(`Instead of: ${song.tracks[t.id][0]}`, t.id); });
  function into(tr) {
    const r = cur(), id = `${r.id}-${++count}`; used[id] = { ...r }; $('where').hidden = true; A.show('song');
    A.commit(null, tr === 'own' ? `${r.name} plays on a new track` : `${T.TRACKS.find(t => t.id === tr).name} plays with ${r.name}`, T.steps.sound(tr, r.name, 'own:' + id, r.kind === 'hit'));
    // Its first notes are made before the song goes there, and the rest while it plays.
    const list = A.song.blocks.filter(b => b.tr === tr), at = Math.min(...list.map(b => b.at)), gate = n => r.kind === 'hit' ? .1 : Math.max(.1, Math.round(Math.min(n.d * 60 / A.song.bpm, 3) * 10) / 10);
    const all = [...new Set(list.map(b => b.ph))].flatMap(ph => T.phrases[ph].notes.slice(0, 40)).sort((a, b) => a.b - b.b), made = all.map(n => get(used[id], n.m, gate(n), true));
    Promise.race([Promise.all(made.filter((_, i) => all[i].b < 2)), new Promise(ok => setTimeout(ok, 1200))]).then(() => { if (S.view === 'song' && A.song.tracks[tr]) A.play(at); });
  }

  /* ---- Seeing ---- */
  let form = null, from = null, blend = 1, live = 0, up = 0, slow = 0;
  function load() { const r = cur(), me = load.me = {}; formOf(r).then(f => { if (load.me !== me) return; from = form; form = f; blend = from ? 0 : 1; }); }
  function side() {
    const p = packs[pack], live = new Set(Object.values(A.song.tracks).map(t => t[1]).filter(v => v.startsWith('own:')).map(v => v.slice(4).split('-')[0]));
    A.chips($('packs'), packs, pack, i => { pack = i; draw(); }, (v, t) => { v.name = t; draw(); }, ['New pack', () => { packs.push({ name: `Pack ${packs.length + 1}`, ids: [] }); pack = packs.length - 1; draw(); }]);
    const list = p.ids.map(id => { const r = sounds[id], b = make('button'), c = make('canvas'); b.append(c, r.name); b.setAttribute('aria-pressed', id === now); if (live.has(id)) { const e = make('em'); e.title = 'The song plays it'; b.append(e); } b.addEventListener('click', () => choose(id)); requestAnimationFrame(() => small(c, r)); return b; });
    const add = make('button', '', 'new'); add.innerHTML = A.PLUS + 'New sound'; add.addEventListener('click', () => { three = []; choose(born('New sound', 'Say what it should be, or turn the dials', 'brass', {})); $('called').select(); }); $('pads').replaceChildren(...list, add);
  }
  function draw() {
    if (!isOn) return; const r = cur(), kept = packs[pack].ids.includes(now); load(); $('called').value = r.name; $('words').textContent = r.line; $('keep').textContent = kept ? 'In my pack' : 'Keep it'; $('keep').classList.toggle('kept', kept); $('keep').title = kept ? 'Click to take it out' : 'Put it into my pack';
    sliders.forEach(([k, i]) => { i.value = r[k] * 100; i.style.setProperty('--v', r[k] * 100 + '%'); });
    $('three').replaceChildren(...three.map(id => { const x = sounds[id], b = make('button'), c = make('canvas'); b.append(c, make('span', x.name)); b.setAttribute('aria-pressed', id === now); b.addEventListener('click', () => choose(id)); requestAnimationFrame(() => small(c, x)); return b; })); side(); A.dock();
  }
  let W = 0, Ht = 0;
  function frame(dt, time) {
    const e = $('form'), k = Math.min(devicePixelRatio || 1, 2), w = e.clientWidth, h = e.clientHeight, c = e.getContext('2d'); if (w !== W || h !== Ht) { W = w; Ht = h; e.width = w * k; e.height = h * k; } c.setTransform(k, 0, 0, k, 0, 0); c.clearRect(0, 0, w, h); if (!form) return;
    blend = Math.min(1, blend + dt * 4.5); const b = blend * blend * (3 - 2 * blend), f = from && b < 1 ? form.map((x, i) => [x[0] * b + from[i][0] * (1 - b), x[1] * b + from[i][1] * (1 - b)]) : form;
    paint(c, w, h, cur(), f); if (!A.glow) return;
    const for_ = playing && playing.go && playing.id === now ? (performance.now() - playing.go) / 1000 : 1e9, isLive = playing && for_ < playing.len; live += ((isLive ? 1 : 0) - live) * (1 - Math.exp(-dt * (isLive ? 14 : 4))); up = Math.min(1, up + dt * 2.6); slow += dt * (A.calm.matches ? 0 : .7 + live * 2.2);
    const box = e.getBoundingClientRect(), all = $('app').getBoundingClientRect(), len = playing ? playing.len : 1; H.sound.strands(A.glow, { x: box.left - all.left, y: box.top - all.top, w, h }, cur(), f, slow);
    A.glow.frame({ view: [box.left - all.left, 0, w, 1], ppb: w / len, sx: 0, pos: Math.min(for_, len + 9), spb: 1, pace: 1.3, live, rest: .75, time, ring: [0, 0], exposure: up * (2 - up) });
  }

  H.lab = { ideas, play, undo, redo, can: d => cur()[d < 0 ? 'past' : 'next'].length > 0, show: on => { isOn = on; $('where').hidden = true; if (on) { W = 0; up = 0; draw(); } }, frame };
})(window.Helium = window.Helium || {});
