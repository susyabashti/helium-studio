// The studio: one song, one ring, three ways of looking at it.
(function (H) {
  'use strict';
  const { BEATS, LANES, STEPS, MELODY, CHORDS, fold } = H.song, { clamp, mix, smooth } = H.scene;
  const $ = id => document.getElementById(id), app = $('app'), RAD = Math.PI / 180, STOP = {};
  const calm = matchMedia('(prefers-reduced-motion: reduce)'), LANE = Object.fromEntries(LANES.map(l => [l.id, l]));
  const CONFIG = '{ "mcpServers": { "helium": { "command": "helium-mcp" } } }';
  const AGENTS = [
    { name: 'Claude Code', how: 'claude mcp add helium -- helium-mcp' },
    { name: 'Codex', how: 'codex mcp add helium -- helium-mcp' },
    { name: 'Antigravity', how: 'agy mcp add helium -- helium-mcp' },
    { name: 'Cursor', how: CONFIG },
    { name: 'Another agent', chip: 'Your agent', how: CONFIG },
  ];

  // Degrees and world units. `wide` is how much width the ring needs, so it always fits the window.
  const POSE = {
    play:   { stand: 0,  open: 0, flat: 0, pitch: 22, yaw: -14, high: 1.98, wide: 2.44, lift: .24,  aim: .07,  wet: .40, fog: .62 },
    listen: { stand: 84, open: 1, flat: 0, pitch: 6,  yaw: 0,   high: 2.62, wide: 2.24, lift: 1.12, aim: 1.05, wet: .40, fog: 0 },
    hum:    { stand: 0,  open: 0, flat: 0, pitch: 30, yaw: 8,   high: 1.72, wide: 2.30, lift: .20,  aim: .08,  wet: .36, fog: .5 },
    studio: { stand: 90, open: 0, flat: 1, pitch: 0,  yaw: 0,   high: 2,    wide: 0,    lift: 0,    aim: 0,    wet: 0,   fog: 0 },
  };

  const S = { view: 'stage', phase: 'intro', beat: 28.86, time: 0, bpm: 122, playing: !calm.matches, tracks: {}, mix: {}, done: [], agent: 0, calls: [], target: 'chords', bright: 1, motion: 1, sound: 1 };
  const spb = () => 60 / S.bpm;
  let audio = null, stage = null, room = null, idle = 0, press = 0;

  /* ---- Springs ---- */
  const springs = {};
  function ease(name, goal, speed, dt, damp = 1) {
    const s = springs[name] || (springs[name] = { x: goal, v: 0 });
    if (calm.matches) { s.x = goal; s.v = 0; return goal; }
    const n = Math.max(1, Math.ceil(dt / .008)), h = dt / n;
    for (let i = 0; i < n; i++) { s.v += (speed * speed * (goal - s.x) - 2 * damp * speed * s.v) * h; s.x += s.v * h; }
    return s.x;
  }

  /* ---- Waiting, in song time, so that pausing the music pauses the session ---- */
  let run = {}; const waits = [];
  const wait = (sec, me, soft) => new Promise((ok, no) => waits.push({ t: S.time + sec, ok, no, me, soft }));
  const until = (beat, me, soft) => new Promise((ok, no) => waits.push({ b: beat, ok, no, me, soft }));
  function wake() {
    for (let i = waits.length - 1; i >= 0; i--) {
      const w = waits[i], dead = w.me && w.me !== run;
      if (dead || (w.t !== undefined ? S.time >= w.t : S.beat >= w.b)) { waits.splice(i, 1); dead ? w.no(STOP) : w.ok(); }
    }
  }
  const hurry = () => { let hit = false; for (let i = waits.length - 1; i >= 0; i--) if (waits[i].soft && waits[i].me === run) { waits.splice(i, 1)[0].ok(); hit = true; } return hit; };
  const flow = fn => { const me = run = {}; fn(me).catch(e => { if (e !== STOP) throw e; }); };

  /* ---- The song ---- */
  const marks = new WeakMap(), mark = n => { if (!marks.has(n)) marks.set(n, JSON.stringify(n)); return marks.get(n); };
  const parts = {}, bar = ahead => Math.ceil((S.beat + ahead) / 4 - 1e-6) * 4;
  let plan = null;
  const gainOf = id => { const m = S.mix[id], solo = Object.keys(S.tracks).some(i => S.mix[i].solo); return m.mute || (solo && !m.solo) ? 0 : m.level; };
  LANES.forEach(l => { S.mix[l.id] = { level: 1, mute: false, solo: false }; parts[l.id] = []; });

  // Bring the song in line with the steps that are switched on. The sound hears about it early, the picture on the beat.
  function commit(land) {
    const want = fold(S.done.filter(d => d.on).map(d => d.step)), at = S.playing ? land || bar(.6) : S.beat;
    for (const { id } of LANES) {
      const list = parts[id] = parts[id].filter(p => p.from <= S.beat && p.to > S.beat - 1), last = list[list.length - 1], w = want[id];
      if (last && last.to >= S.beat) last.to = Infinity;
      if (last && last.to === Infinity && w && last.voice === w.voice && mark(last.notes) === mark(w.notes)) continue;
      if (last && last.to === Infinity) last.to = at;
      if (w) list.push({ id, notes: w.notes, voice: w.voice, from: at, to: Infinity });
    }
    plan = { at, want };
    if (!S.playing) arrive();
    return at;
  }
  function arrive() {
    const { at, want } = plan; plan = null;
    for (const id in want) {
      const w = want[id], t = S.tracks[id];
      if (!t || !t.goal) S.tracks[id] = { notes: w.notes, voice: w.voice, inst: w.inst, birth: S.playing ? at : -1e9, swap: at, presence: t ? t.presence : 0, out: t ? t.out : 0, dim: 1, goal: 1, raw: t && t.raw, snap: 0 };
      else {
        if (t.voice !== w.voice) t.swap = at;
        if (mark(t.notes) !== mark(w.notes) && !t.raw) { if (S.playing && id !== 'lead') t.old = t.notes; if (S.playing) t.birth = at; }
        Object.assign(t, { notes: w.notes, voice: w.voice, inst: w.inst });
      }
    }
    for (const id in S.tracks) if (!want[id]) S.tracks[id].goal = 0;
    heads();
  }
  const levels = () => { if (audio) LANES.forEach(l => audio.level(l.id, gainOf(l.id))); };

  // Mixer moves and tempo are steps too. They trade places with what was there before, so undoing is trading back.
  function trade(d) {
    const s = d.step;
    if (s.mix) for (const id in s.mix) {
      const m = S.mix[id];
      if (!d.on && d.was) Object.assign(m, d.was[id]);
      else { (d.was = d.was || {})[id] = { level: m.level, mute: m.mute }; const c = s.mix[id]; if ('mute' in c) m.mute = c.mute; if (c.by) m.level = clamp(m.level * c.by, .1, 1.5); }
    }
    if (s.bpm) { const b = d.on ? s.bpm : d.bpm; d.bpm = S.bpm; S.bpm = b; if (audio) audio.tempo(b); }
    levels(); heads();
  }
  function flip(d) { d.on = !d.on; trade(d); const at = commit(); said(); return at; }

  /* ---- The session ---- */
  function phase(name) { S.phase = name; app.dataset.phase = name; if (audio) audio.talk(name === 'listen'); dock(); }

  function hear(text, room = 18) {                       // set the words, hidden, so nothing moves as they appear
    const box = $('words'); box.textContent = ''; box.classList.remove('gone');
    const list = text.split(/\s+/).map(w => { const s = document.createElement('span'); s.textContent = w; box.append(s); return s; });
    S.words = { n: Math.max(room, text.length), list }; fit(); return list;
  }
  function fit() {
    if (!S.words) return;
    const r = .635 * ch / seen(POSE.listen), w = r * 1.68, f = clamp(Math.sqrt(1.16 * r * w / (S.words.n * .56)), 15, r * .25);
    $('words').style.cssText = `width:${w.toFixed(0)}px;height:${(r * 1.5).toFixed(0)}px;font-size:${f.toFixed(1)}px`; S.box = [w, r * 1.5];
  }
  const hush = () => { $('words').classList.add('gone'); tip(''); };

  async function speak(text, me) {
    phase('listen'); const list = hear(text), said = [];
    for (const w of list) {
      w.classList.add('in'); if (list.indexOf(w) > 1) list[list.indexOf(w) - 2].classList.add('sure');
      said.push(w.textContent); if (S.view === 'studio') tip(said.join(' '), true);
      S.push = .6 + Math.min(.6, w.textContent.length * .07);
      await wait(.10 + w.textContent.length * .036 + (/[.?]$/.test(w.textContent) ? .34 : /,$/.test(w.textContent) ? .20 : 0), me, true);
    }
    list.forEach(w => w.classList.add('sure')); await wait(.55, me, true);
  }

  async function work(step, me, land) {                  // the agent's turn: a comet runs along the ring it is about to change
    S.target = Object.keys(step.put || step.mix || { chords: 1 })[0]; S.head = .02; phase('think'); hush();
    land = land || bar(3.4); const d = { step, on: true };
    S.done.push(d); commit(land);
    const gap = Math.max(.25, ((land - S.beat) * spb() - .35) / (step.calls.length + .4));
    for (const c of step.calls) { await wait(gap * .8, me, true); S.calls.push(c); calls(); dock(c); }
    await until(land, me); trade(d); said(); S.shown = d; phase('write');
  }

  async function turn(step, me) {
    await speak(step.say, me);
    if (step.hum) await humming(me, b => H.pitch.pretend(MELODY, b));
    await work(step, me);
  }

  function session() {
    flow(async me => {
      for (const step of STEPS) { await turn(step, me); await wait(step.hum ? 9 : 4.4, me, true); }
      yours();
    });
  }
  function yours() { phase('yours'); }

  // One time round the loop, drawing what is heard. `read` gives { midi, level } for a beat in the loop.
  async function humming(me, read, real) {
    hush(); const from = bar(real ? 1.5 : .8), P = H.stage.PATH, raw = { pitch: new Float32Array(P).fill(70), on: new Float32Array(P) }, got = [];
    phase('hum'); S.humBar = 0; const old = S.tracks.lead;
    await until(from - .05, me);
    parts.lead.forEach(p => { p.to = Math.min(p.to, from); });
    S.tracks.lead = { notes: [], voice: 'lead', inst: real ? 'Your voice' : 'Voice', birth: from, swap: from, presence: old ? old.presence : 0, out: 1, dim: 1, goal: 1, raw, snap: 0 }; heads();
    let last = from, slow = null, held = 70, shift = 0;
    S.hum = () => {
      const b = S.beat - from; if (b < 0 || b >= BEATS) return;
      const r = read(b); got.push({ b: r.late ? b - r.late : b, midi: r.midi, sure: r.sure });
      if (r.midi !== null) { if (real && slow === null) shift = Math.round((70 - r.midi) / 12) * 12; const m = r.midi + shift; if (slow === null) for (let x = Math.floor((last % BEATS) / BEATS * P), n = 40; n-- && raw.on[x = (x + P - 1) % P] < .02;) raw.pitch[x] = m; slow = held = slow === null || Math.abs(m - slow) > 5 ? m : mix(slow, m, .45); } else slow = null;
      if (audio && !real) audio.hum(r.midi === null ? 0 : r.midi, r.midi === null ? 0 : r.level * 5);
      S.push = clamp((r.level || 0) * 6, 0, 1);
      for (let x = Math.floor((last % BEATS) / BEATS * P), n = Math.floor((S.beat - last) / BEATS * P) + 1; n-- > 0; x = (x + 1) % P) { raw.pitch[x] = held; raw.on[x] = r.midi === null ? 0 : clamp((r.level || 0) * 9, .35, 1); }
      last = S.beat; const k = Math.floor(b / 4); if (k !== S.humBar) { S.humBar = k; dock(); }
    };
    try { await until(from + BEATS, me); } finally { S.hum = null; if (audio && !real) audio.hum(0, 0); }
    H.scene.blur(raw.pitch, 1); H.scene.blur(raw.on, 2);
    return got;
  }

  /* ---- Your turn: talk, type or hum ---- */
  let ears = null;                                       // the browser's dictation, where there is one
  const undo = () => { const d = S.done.filter(d => d.on).pop(); if (d) flip(d); return d; };

  function ask(text) {
    text = text.trim(); if (!text) return;
    const r = H.commands.read(text, { bpm: S.bpm, tracks: Object.fromEntries(Object.entries(S.tracks).filter(([, t]) => t.goal)) });
    if (!S.playing) toggle();
    if (r && r.do) {
      hush();
      if (r.do === 'undo') { const d = undo(); yours(); tip(d ? 'Undone: ' + d.step.did : 'There is nothing to undo.'); }
      else if (r.do === 'clear') { S.done.forEach(d => { if (d.on) { d.on = false; trade(d); } }); commit(); said(); yours(); }
      else if (r.do === 'pause') { yours(); toggle(); } else if (r.do === 'play') yours(); else { yours(); show(r.do); }
    } else if (r) flow(async me => { await work(r, me); await wait(5, me, true); yours(); });
    else { hush(); yours(); tip(`This preview only knows a few phrases. Try “${H.commands.tries.slice(0, 4).join('”, “')}”.`); }
  }

  async function listen() {
    if (!ears) { typing(true); return; }
    run = {}; phase('listen'); hear(' '); if (audio) audio.back(.25); let settled = '';
    const paint = live => { const all = (settled + ' ' + live).trim(); if (!all) return; hear(all, 64).forEach((w, i, a) => { w.classList.add('in'); if (i < a.length - 1 || !live) w.classList.add('sure'); }); if (S.view === 'studio') tip(all, true); S.push = 1; };
    const off = [ears.onPartial(({ text }) => paint(text)), ears.onFinal(({ text }) => { settled += ' ' + text; paint(''); clearTimeout(S.quiet); S.quiet = setTimeout(done, 700); })];
    let over = false;
    async function done() { if (over) return; over = true; clearTimeout(S.quiet); S.endTalk = null; try { await ears.stop(); } catch (e) { /* already stopped */ } off.forEach(f => typeof f === 'function' && f()); if (audio) audio.back(1); if (settled.trim()) ask(settled); else { hush(); yours(); } }
    S.endTalk = done;
    try { await ears.start(); } catch (e) { over = true; S.endTalk = null; off.forEach(f => typeof f === 'function' && f()); if (audio) audio.back(1); ears = e && e.code === 'dismissed' ? ears : null; hush(); yours(); typing(true); }
  }

  async function humReal() {
    let mic;
    try { mic = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: false, autoGainControl: true } }); }
    catch (e) { S.noMic = true; dock(); tip(e && e.name === 'NotFoundError' ? 'No microphone was found.' : 'The microphone is not available here, so humming is off.'); return; }
    if (!S.playing) toggle();
    const ctx = audio.ctx, src = ctx.createMediaStreamSource(mic), an = ctx.createAnalyser(), buf = new Float32Array(an.fftSize = 2048); src.connect(an);
    const late = ((ctx.outputLatency || .02) + .05) / spb();
    flow(async me => {
      try {
        audio.back(.4); tip('Hum along for four bars.');
        const got = await humming(me, () => { an.getFloatTimeDomainData(buf); return Object.assign(H.pitch.detect(buf, ctx.sampleRate), { late }); }, true), notes = H.pitch.write(got); tip('');
        if (notes.length < 2) { S.tracks.lead.goal = 0; commit(); yours(); tip('No clear melody came through. Try again, a little louder.'); return; }
        await work({ id: 'you', say: 'A melody you hummed', did: `Turned your hum into ${notes.length} notes`, calls: [['hum_get', `${notes.length} notes, D minor`], ['notes_write', `lead, ${notes.length} notes`]], put: { lead: { inst: 'Soft lead', voice: 'lead', notes } } }, me);
        await wait(8, me, true); yours();
      } finally { audio.back(1); src.disconnect(); mic.getTracks().forEach(t => t.stop()); }
    });
  }

  /* ---- Transport ---- */
  function sound() { if (audio === null) audio = H.audio.create() || false; if (audio) { audio.parts(() => LANES.flatMap(l => parts[l.id])); audio.volume(S.sound); } }
  function toggle() {
    S.playing = !S.playing; app.classList.toggle('playing', S.playing); $('play').setAttribute('aria-label', S.playing ? 'Pause' : 'Play');
    if (S.playing) { sound(); if (audio) { audio.tempo(S.bpm); levels(); audio.play(S.beat); } } else if (audio) audio.pause();
  }
  function begin() {
    S.playing = false; hush(); S.hum = null; S.bpm = 122; S.typing = false; S.calls = []; calls();
    for (const id in S.mix) S.mix[id] = { level: 1, mute: false, solo: false }; for (const id in S.tracks) S.tracks[id].goal = 0; heads();
    S.done = []; for (const id in parts) parts[id] = []; said(); toggle(); session();
  }
  function skip() {                                      // straight to the finished song
    run = {}; hush(); S.hum = null; if (audio) audio.hum(0, 0);
    const have = new Set(S.done.map(d => d.step)); STEPS.forEach(s => { if (!have.has(s)) S.done.push({ step: s, on: true }); });
    if (S.tracks.lead && !S.tracks.lead.notes.length) S.tracks.lead.goal = 0;
    commit(); said(); yours();
  }
  function talk() {
    if (S.phase === 'intro') return begin();
    if (S.phase === 'listen') { if (S.endTalk) S.endTalk(); else while (hurry()); return; }
    if (S.phase === 'yours') { listen(); return; }
    if (!S.playing) toggle(); hurry();
  }

  /* ---- The pill ---- */
  let written = '';
  function write(...bits) {
    const key = JSON.stringify(bits) + innerWidth; if (key === written) return; written = key;
    const t = $('text'); t.className = 'swap'; t.style.width = ''; t.textContent = '';
    for (const [tag, s] of bits) { const e = document.createElement(tag); e.textContent = s; t.append(e, ' '); }
    const room = innerWidth - 40 - [...$('pill').children].reduce((a, e) => a + (e.id === 'line' || e.hidden ? 0 : e.offsetWidth + 6), 0);
    let w = bits.length ? t.offsetWidth : 0; if (w > room) { t.classList.add('wrap'); t.style.width = room + 'px'; w = room; }
    $('line').style.setProperty('--w', w + 'px'); t.classList.remove('swap');
  }
  function dock(call) {
    const p = S.phase, act = $('act'), a = AGENTS[S.agent], who = a.chip || a.name, button = s => { act.hidden = !s; act.textContent = s || ''; };
    const type = S.typing && p === 'yours'; $('type').hidden = !type; $('hum').hidden = p !== 'yours' || type || S.noMic || !(navigator.mediaDevices && navigator.mediaDevices.getUserMedia);
    button(p === 'yours' ? (type ? 'Close' : ears ? 'Type' : null) : p === 'write' ? 'Undo' : p === 'intro' ? null : 'Skip');
    if (p === 'intro') write(['b', 'Play the session']);
    else if (p === 'listen') write(['span', 'Listening']);
    else if (p === 'hum') write(['span', 'Humming'], ['em', `bar ${S.humBar + 1} of 4`]);
    else if (p === 'think') write(...(call ? [['span', call[0]], ['em', call[1]]] : [['span', who], ['em', 'is on it']]));
    else if (p === 'write') write(['span', S.shown.step.did]);
    else if (type) write(); else write(['span', innerWidth < 560 ? 'Your turn' : `Your turn. ${ears ? 'Say' : 'Type'} what to change.`]);
    app.style.setProperty('--on', p === 'listen' || p === 'hum' ? 1 : 0);
  }
  function tip(text, live) { const t = $('tip'); t.hidden = !text; t.textContent = text; t.className = live ? 'live' : ''; clearTimeout(S.tipOff); if (text && !live) S.tipOff = setTimeout(() => { t.hidden = true; }, 9000); }
  function typing(on) { S.typing = on; dock(); if (on) $('ask').focus(); }

  /* ---- Panels ---- */
  const icon = d => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); s.setAttribute('viewBox', '0 0 24 24'); p.setAttribute('d', d); s.append(p); return s; };
  const make = (tag, text, cls) => { const e = document.createElement(tag); if (text) e.textContent = text; if (cls) e.className = cls; return e; };
  function said() {
    $('said').replaceChildren(...S.done.map(d => {
      const li = make('li'), b = make('button'); b.type = 'button'; b.setAttribute('aria-pressed', d.on); b.title = d.on ? 'Undo' : 'Bring back';
      b.append(make('b', d.step.say), make('span', d.step.did), icon(d.on ? 'M9 7 5 11l4 4M5 11h9a5 5 0 0 1 0 10h-2' : 'm15 7 4 4-4 4M19 11h-9a5 5 0 0 0 0 10h2'));
      b.addEventListener('click', () => flip(d)); li.append(b); return li;
    }));
    $('said').scrollTop = 1e6;
  }
  function calls() { $('calls').replaceChildren(...S.calls.slice(-4).map(([n, a]) => { const li = make('li'); li.append(make('b', n), '  ' + a); return li; })); }

  const head = {};
  LANES.slice().reverse().forEach(l => {
    const box = make('div', '', 'trk'), side = make('div'), vol = make('input'), css = 'color(display-p3 ' + l.rgb.map(v => Math.pow(clamp(v * .8 + .12, 0, 1), 1 / 2.2).toFixed(3)).join(' ') + ')';
    const inst = make('span'), tog = (t, label, k) => { const b = make('button', t, k); b.type = 'button'; b.setAttribute('aria-label', `${label} ${l.name}`); b.addEventListener('click', () => { S.mix[l.id][k] = !S.mix[l.id][k]; levels(); heads(); }); side.append(b); return b; };
    const mute = tog('M', 'Mute', 'mute'), solo = tog('S', 'Solo', 'solo');
    Object.assign(vol, { type: 'range', min: 0, max: 150, id: 'vol-' + l.id }); vol.setAttribute('aria-label', l.name + ' level'); vol.style.setProperty('--c', css);
    vol.addEventListener('input', () => { S.mix[l.id].level = vol.value / 100; levels(); heads(); });
    box.append(make('b', l.name), inst, side, vol); $('tracks').append(box); head[l.id] = { box, inst, vol, mute, solo };
  });
  function heads() {
    for (const { id } of LANES) {
      const h = head[id], t = S.tracks[id], m = S.mix[id], here = t && t.goal;
      h.box.style.opacity = here ? 1 : 0; h.box.inert = !here; h.inst.textContent = t ? t.inst : ''; h.box.classList.toggle('off', !!here && gainOf(id) === 0);
      h.mute.setAttribute('aria-pressed', m.mute); h.solo.setAttribute('aria-pressed', m.solo); h.vol.value = m.level * 100; h.vol.style.setProperty('--v', m.level / 1.5 * 100 + '%');
    }
  }

  AGENTS.forEach((a, i) => {
    const row = make('div'), pick = make('button', '', 'pick'), how = make('div', '', 'how'), copy = make('button', 'Copy', 'copy'); pick.type = copy.type = 'button';
    pick.append(icon('m5 12.5 4.5 4.5L19 7.5'), make('span', a.name)); how.append(make('code', a.how), copy); row.append(pick, how); $('list').append(row);
    pick.addEventListener('click', () => { S.agent = i; agents(); dock(); });
    copy.addEventListener('click', () => navigator.clipboard.writeText(a.how).then(() => { copy.textContent = 'Copied'; setTimeout(() => { copy.textContent = 'Copy'; }, 1600); }, () => { getSelection().selectAllChildren(how.firstChild); }));
  });
  function agents() { [...$('list').children].forEach((r, i) => { r.className = i === S.agent ? 'on' : ''; r.firstChild.setAttribute('aria-pressed', i === S.agent); }); const a = AGENTS[S.agent]; $('agent').lastElementChild.textContent = a.chip || a.name; }
  function panel(open) { $('agents').hidden = !open; app.classList.toggle('asking', open); if (open) app.classList.remove('history'); $('agent').setAttribute('aria-expanded', open); }

  /* ---- Layout ---- */
  let vw = 1, vh = 1, cw = 1, ch = 1, res = 0, wall = 0, inset = { left: 0, right: 0, top: 0, bottom: 0 };
  const seen = (p, a = cw / ch) => Math.max(p.high, p.wide / a);
  function layout() {
    vw = app.clientWidth; vh = app.clientHeight; const big = S.view === 'projector' || wall > .02;
    cw = big ? 1280 : vw; ch = big ? 720 : vh; res = res || Math.min(devicePixelRatio || 1, 2);
    const k = Math.min(res, Math.sqrt(3.4e6 / (cw * ch)));
    $('screen').style.width = cw + 'px'; $('screen').style.height = ch + 'px'; if (stage) stage.resize(cw * k, ch * k);
    const small = vw <= 660, side = vw > 1080;
    inset = { left: small ? 104 : vw < 900 ? 196 : 226, right: side ? 326 : small ? 12 : 24, top: vh < 560 ? 104 : 126, bottom: vh < 560 ? 96 : 122 };
    const h = (vh - inset.top - inset.bottom) / LANES.length, w = Math.max(120, vw - inset.left - inset.right), r = $('ruler');
    LANES.forEach((l, i) => { const e = head[l.id]; Object.assign(e.box.style, { top: vh - inset.bottom - (i + 1) * h + 'px', height: h + 'px', width: inset.left - (small ? 18 : 40) + 'px' }); e.vol.hidden = h < 58; e.box.firstChild.textContent = small && l.short || l.name; });
    Object.assign(r.style, { left: inset.left + 'px', width: w + 'px', top: inset.top - 38 + 'px' }); r.textContent = '';
    for (let b = 0; b < 4; b++) { const s = make('span', String(b + 1)), g = make('i'), c = CHORDS.find(c => c.b === b * 4); if (c) s.append(make('b', c.name)); s.style.left = g.style.left = b * 25 + '%'; g.style.height = h * LANES.length + 8 + 'px'; r.append(s, g); }
    Object.assign($('needle').style, { top: inset.top - 10 + 'px', height: h * LANES.length + 20 + 'px' }); S.lane = [inset.left, w];
    room.layout(vw, vh); fit(); dock();
  }
  function show(view) {
    if (view === S.view) return; S.view = view; app.dataset.view = view; document.querySelectorAll('#views button').forEach(b => b.setAttribute('aria-pressed', b.dataset.view === view));
    app.classList.remove('history'); $('history').setAttribute('aria-expanded', false); panel(false); S.turn = null; if (view !== 'studio' && $('tip').className === 'live') tip(''); layout(); idle = 0;
  }

  /* ---- Sparks: thrown when a bright note is struck, or when the needle is writing ---- */
  const MAX = 320, sparks = [], packed = new Float32Array(MAX * 8);
  function strike(from, to) {
    if (!S.playing || calm.matches || !stage) return;
    for (const id in S.tracks) {
      const t = S.tracks[id], o = S.info && S.info[id]; if (!o || !t.goal || !t.notes.length || gainOf(id) === 0) continue;
      const fresh = to - t.birth < BEATS, bright = id === 'arp' || id === 'tamb'; if (!fresh && !bright) continue;
      for (const n of t.notes) {
        const rel = ((to - n.b) % BEATS + BEATS) % BEATS; if (rel >= to - from || to - rel < t.birth - 1e-3) continue;
        const row = (n.row !== undefined ? n.row : (n.m - o.L.mid) / o.L.span) * o.row, p = stage.project(S.needle || 0, o.d, o.z, row).w; if (!p) continue;
        for (let i = fresh ? 4 : n.v > .9 ? 2 : 1; i-- && sparks.length < MAX;) { const a = Math.random() * 6.283, v = .04 + Math.random() * (fresh ? .20 : .10); sparks.push({ p: p.slice(), v: [Math.cos(a) * v, .16 + Math.random() * (fresh ? .42 : .30), Math.sin(a) * v], t: 0, l: .7 + Math.random() * .9, c: o.L.rgb, s: 1 + Math.random() * 1.4 }); }
      }
    }
  }
  function fly(dt) {
    let n = 0;
    for (let i = sparks.length - 1; i >= 0; i--) {
      const q = sparks[i]; q.t += dt; if (q.t > q.l) { sparks.splice(i, 1); continue; }
      q.v[1] -= .34 * dt; for (let k = 0; k < 3; k++) q.p[k] += q.v[k] * dt; if (q.p[1] < 0) { q.p[1] = 0; q.v[1] *= -.3; }
      const f = Math.pow(1 - q.t / q.l, 1.6) * 3.2, w = Math.exp(-q.t * 7); packed.set([q.p[0], q.p[1], q.p[2], q.s, mix(q.c[0], 1, w * .7) * f, mix(q.c[1], .95, w * .7) * f, mix(q.c[2], .9, w * .7) * f, 0], n++ * 8);
    }
    return n;
  }

  /* ---- One frame ---- */
  let last = 0, slow = 0, shift = 0;
  function frame(now) {
    requestAnimationFrame(frame);
    const gap = (now - last) / 1000, dt = clamp(gap, 0, .1); last = now; if (document.hidden) return;
    const was = S.beat;
    if (S.playing) {
      S.time += dt; S.beat += dt / spb();
      if (audio && audio.on) { const e = audio.beat - S.beat; S.beat += Math.abs(e) > .4 ? e : e * Math.min(1, dt * 5); }
      if (plan && S.beat >= plan.at) arrive();
      wake(); if (S.hum) S.hum();
    }
    const studio = S.view === 'studio', P = studio ? POSE.studio : POSE[S.phase === 'listen' ? 'listen' : S.phase === 'hum' ? 'hum' : 'play'], m = S.motion * (calm.matches ? 0 : 1);

    // The ring settles into its pose; the camera follows a little behind it.
    const flat = clamp(ease('flat', P.flat, 4.6, dt), 0, 1), stand = ease('stand', P.stand, 4.4, dt, .86), open = ease('open', P.open, 4.8, dt), drift = m * (1 - flat);
    if (S.turn && !S.turn.held && (S.turn.rest -= dt) < 0) S.turn = null;
    const yaw = ease('yaw', P.yaw + (S.turn ? S.turn.yaw : 0), S.turn ? 9 : 3.4, dt) + Math.sin(S.time * .21) * 3.2 * drift, pitch = ease('pitch', clamp(P.pitch + (S.turn ? S.turn.pitch : 0), 1, 86), S.turn ? 9 : 3.4, dt) + Math.sin(S.time * .16 + 1) * 1.1 * drift;
    wall = ease('wall', S.view === 'projector' ? 1 : 0, 3.6, dt); if (S.view !== 'projector' && wall < .02 && cw === 1280 && ch === 720 && (vw !== 1280 || vh !== 720)) { wall = springs.wall.x = 0; layout(); }

    // Studio holds the music still and moves the needle; everywhere else the needle stands and the music turns.
    if (flat < .002 && !studio) S.hold = null; else if (!S.hold) S.hold = Math.round((S.beat - 8) / BEATS) * BEATS + 8;
    if (S.hold && flat > .998) S.hold = Math.floor(S.beat / BEATS) * BEATS + 8;
    const recenter = S.hold ? (S.hold - S.beat) * flat : 0;

    let kick = 9;
    for (const id in S.tracks) {
      const t = S.tracks[id], on = gainOf(id); t.presence += (t.goal - t.presence) * (1 - Math.exp(-dt * (t.goal ? 5 : 4))); t.out += (1 - t.out) * (1 - Math.exp(-dt * 3.4)); t.dim += ((on === 0 ? .07 : .55 + .45 * Math.min(1.3, on)) - t.dim) * (1 - Math.exp(-dt * 9));
      if (t.raw && t.notes.length) { t.snap += (1 - t.snap) * (1 - Math.exp(-dt * 2.6)); if (t.snap > .999) { t.raw = null; } }
      if (t.old && S.beat - t.birth > BEATS) t.old = null; if (!t.goal && t.presence < .004) { delete S.tracks[id]; continue; }
      if (id === 'drums' && on > 0 && t.goal) for (const n of t.notes) if (n.k === 'kick') { const a = ((S.beat - n.b) % BEATS + BEATS) % BEATS; if (S.beat - a >= t.birth - 1e-3) kick = Math.min(kick, a * spb()); }
    }
    const thump = S.playing ? Math.exp(-kick * 9) * m : 0, empty = !Object.values(S.tracks).some(t => t.goal), think = S.phase === 'think', talking = S.phase === 'listen';

    S.push = (S.push || 0) * Math.exp(-dt * 6); const level = ease('level', S.push, 24, dt); S.head = ((S.head || 0) + dt * .82) % 1;
    const vr = ease('vr', talking || (empty && !think) ? .705 : think || S.phase === 'write' ? LANE[S.target].r : .43, think ? 5 : 4, dt), comet = ease('comet', think ? 1 : 0, 6, dt), glow = ease('glow', talking || think || (empty && S.phase !== 'intro') ? 1 : 0, 5, dt);
    app.style.setProperty('--level', level.toFixed(3));

    if (stage) {
      const high = ease('high', seen(P) * (S.view === 'projector' ? .86 : 1), 3.8, dt), aim = ease('aim', P.aim, 3.8, dt), lift = ease('lift', P.lift, 4.4, dt); shift = ease('shift', studio ? 0 : (S.view === 'projector' ? 0 : -.022), 4, dt);
      const f = H.scene.build({
        cw, ch, beat: S.beat, spb: spb(), time: S.time, tracks: S.tracks, unroll: flat, open, visible: high, pitch: pitch * RAD, yaw: yaw * RAD, stand: stand * RAD, target: [0, aim, .04 * (1 - flat)], lift: [0, lift, 0], shift: [(inset.left - inset.right) / 2 / cw * flat, shift], feather: .16 * smooth(.5, 1, wall),
        wet: ease('wet', P.wet, 4, dt), fog: ease('fog', P.fog, 4, dt), gloss: .12, inset, recenter, live: ease('live', S.playing || S.phase === 'intro' ? 1 : 0, 6, dt), rest: mix(.034, .20, flat), thump, tall: ease('tall', S.phase === 'hum' ? 1 : 0, 4, dt), calm: m < .5,
        voiceLine: { d: vr - H.stage.R0, z: 0, rad: .0052, rgb: [.80, .84, .95], gain: glow * (1 - flat) }, sparks: packed, sparkCount: fly(dt), exposure: S.bright,
      });
      S.info = f.info; S.needle = f.needle; const lead = S.tracks.lead; if (lead && (lead.raw || lead.notes.length)) H.scene.melody(stage.path, f, lead, { beat: S.beat, spb: spb() });
      H.scene.voice(stage.path, { t: S.time, amp: .012 * (1 - comet) + level * .050, level, comet, head: S.head }); stage.look(f); strike(was, S.beat); stage.frame(f);

      const c = stage.project(0, -H.stage.R0, 0, 0); if (S.words) $('words').style.translate = `${(c.x - S.box[0] / 2).toFixed(1)}px ${(c.y - S.box[1] / 2).toFixed(1)}px`;
      if (dt > .024 && S.playing) { if (++slow > 50 && res > .7) { res *= .82; slow = 0; layout(); } } else slow = Math.max(0, slow - .5);
    }
    $('screen').style.transform = cw === 1280 && (wall > 0 || S.view === 'projector') ? room.matrix(wall, cw, ch, vh * POSE.play.high / seen(POSE.play, vw / vh)) : ''; if (wall > .01) room.glow((.42 + thump * .4) * (empty ? .25 : 1) * S.bright);
    app.style.setProperty('--studio', smooth(.72, 1, flat).toFixed(3)); app.classList.toggle('flat', flat > .7);
    if (flat > .7) $('needle').style.translate = `${(S.lane[0] + ((S.beat % BEATS + BEATS) % BEATS) / BEATS * S.lane[1]).toFixed(1)}px 0`;
    idle += dt; app.classList.toggle('quiet', idle > 4 && S.playing && !studio && $('agents').hidden && S.phase !== 'intro' && S.phase !== 'yours' && !app.contains(document.activeElement && document.activeElement.matches(':focus-visible') ? document.activeElement : null));
  }

  /* ---- Hands ---- */
  $('play').addEventListener('click', e => { e.stopPropagation(); S.phase === 'intro' ? begin() : toggle(); });
  $('pill').addEventListener('click', e => { if (S.phase === 'intro') begin(); });
  $('mic').addEventListener('click', talk); $('hum').addEventListener('click', humReal);
  $('act').addEventListener('click', () => { if (S.phase === 'write') { const d = S.shown; if (d) { flip(d); $('act').textContent = d.on ? 'Undo' : 'Redo'; } } else if (S.phase === 'yours') typing(!S.typing); else skip(); });
  $('again').addEventListener('click', begin);
  $('line').addEventListener('click', () => { if (S.phase === 'yours' && !S.typing) typing(true); });
  $('type').addEventListener('submit', e => { e.preventDefault(); const v = $('ask').value; $('ask').value = ''; ask(v); });
  $('sound').addEventListener('click', () => { S.sound = S.sound ? 0 : 1; $('sound').setAttribute('aria-pressed', !!S.sound); if (audio) audio.volume(S.sound); });
  $('agent').addEventListener('click', () => panel($('agents').hidden));
  $('history').addEventListener('click', () => { const on = app.classList.toggle('history'); $('history').setAttribute('aria-expanded', on); });
  document.querySelectorAll('#views button').forEach(b => b.addEventListener('click', () => show(b.dataset.view)));
  $('bright').addEventListener('input', e => { S.bright = e.target.value / 100; fill(e.target); }); $('motion').addEventListener('input', e => { S.motion = e.target.value / 100; fill(e.target); });
  const fill = r => r.style.setProperty('--v', (r.value - r.min) / (r.max - r.min) * 100 + '%');
  $('square').addEventListener('click', () => room.reset()); $('snap').addEventListener('click', () => { if (S.photo) { URL.revokeObjectURL(S.photo); S.photo = null; room.photo(null); $('snap').textContent = 'Try it on a photo of your wall'; } else $('photo').click(); });
  $('photo').addEventListener('change', e => { const f = e.target.files[0]; if (!f) return; S.photo = URL.createObjectURL(f); room.photo(S.photo); $('snap').textContent = 'Back to the drawn room'; e.target.value = ''; });
  for (const t of ['pointermove', 'pointerdown', 'keydown']) addEventListener(t, () => { idle = 0; }, { passive: true });
  addEventListener('pointerdown', e => { if (!$('agents').hidden && !e.target.closest('#agents,#agent')) panel(false); });

  $('stage').addEventListener('pointerdown', e => { if (S.view !== 'stage') return; $('stage').setPointerCapture(e.pointerId); S.turn = { x: e.clientX, y: e.clientY, yaw: S.turn ? S.turn.yaw : 0, pitch: S.turn ? S.turn.pitch : 0, held: true, rest: 1.4 }; });
  $('stage').addEventListener('pointermove', e => { const t = S.turn; if (!t || !t.held) return; t.yaw -= (e.clientX - t.x) * .28; t.pitch += (e.clientY - t.y) * .22; t.x = e.clientX; t.y = e.clientY; });
  for (const t of ['pointerup', 'pointercancel']) $('stage').addEventListener(t, () => { if (S.turn) S.turn.held = false; });

  // Tap Space to play or pause, hold it to talk.
  addEventListener('keydown', e => {
    if (e.target.matches('input[type=text]')) { if (e.key === 'Escape') typing(false); return; }
    if (e.key === 'Escape') { panel(false); app.classList.remove('history'); } else if (e.key === '1' || e.key === '2' || e.key === '3') show(['stage', 'studio', 'projector'][e.key - 1]);
    else if ((e.metaKey || e.ctrlKey) && e.key === 'z') { e.preventDefault(); undo(); }
    else if (e.code === 'Space' && !(e.target.matches('button') && e.target.matches(':focus-visible'))) { e.preventDefault(); if (!e.repeat) press = setTimeout(() => { press = 0; talk(); }, 260); }
  });
  addEventListener('keyup', e => { if (e.code !== 'Space' || e.target.matches('input')) return; if (press) { clearTimeout(press); press = 0; S.phase === 'intro' ? begin() : toggle(); } else if (S.endTalk) S.endTalk(); });
  document.addEventListener('visibilitychange', () => { if (document.hidden) { if (S.playing && audio) { S.away = true; toggle(); } } else if (S.away) { S.away = false; toggle(); } });

  /* ---- Open ---- */
  room = H.room.create($('room'), $('screen'), $('corners'), () => {});
  try { stage = H.stage.create($('stage')); } catch (e) { console.error(e); }
  if (!stage) { tip('This design needs WebGL 2, which this browser has turned off.'); }
  S.done = STEPS.map(step => ({ step, on: true })); const song = fold(STEPS);
  for (const id in song) S.tracks[id] = Object.assign(song[id], { birth: -1e9, swap: -1e9, presence: 1, out: 1, dim: 1, goal: 1, snap: 1 });
  app.classList.toggle('playing', S.playing); [$('bright'), $('motion')].forEach(fill); agents(); heads(); said(); phase('intro'); layout();
  new ResizeObserver(layout).observe(app); requestAnimationFrame(t => { last = t; frame(t); });
  if (window.claude && window.claude.use) window.claude.use('dictation').then(d => { ears = d; dock(); }, () => {});
  H.app = { S, show, ask, skip, talk, toggle, begin, layout };
})(window.Helium = window.Helium || {});
