// Seven looks, one song. The app asks the stage for a frame; this decides who draws it.
// Nothing in the app knows there is more than one look, so any of them can be the only one.
(function (H) {
  'use strict';
  const LOOKS = [
    { id: 'ring', name: 'Ring', about: 'The song as a ring of glass. Every track is a strip, and every note is light inside it.' },
    { id: 'orb', name: 'Orb', about: 'The song as a drop of liquid glass. Every track is a lamp around it, and the beat moves its surface.' },
    { id: 'aurora', name: 'Aurora', about: 'The song as a curtain of light. Low notes glow at the hem, high notes at the top, and time flows out from the middle.' },
    { id: 'bloom', name: 'Bloom', about: 'The song as a flower woven from light. Every chord has its own shape, and grows through it from the heart.' },
    { id: 'cell', name: 'Cell', about: 'The song as a body that divides. Every chord splits into its notes, and the piano turns them. Touch a cell and it turns too.' },
    { id: 'pixel', name: 'Pixel', about: 'The song as a sky in pixel art. Four bars are one day, and every chord is another light.' },
    { id: 'dream', name: 'Dream', about: 'All of it at once. One drop divides forever, into cells, into dots, into pixels, and carries the song outward.' },
  ];
  const $ = id => document.getElementById(id), draw = H.stage.create, build = H.scene.build;
  const store = { get() { try { return localStorage.getItem('helium-look-2'); } catch (e) { return null; } }, set(v) { try { localStorage.setItem('helium-look-2', v); } catch (e) { /* not remembered */ } } };
  const named = () => LOOKS.find(l => l.id === location.hash.slice(1));

  let pick = (named() || LOOKS.find(l => l.id === store.get()) || LOOKS.find(l => l.id === 'bloom')).id, ask = null, stage = null, last = 0, hint = 0;
  H.scene.build = st => { ask = st; return build(st); };         // what the app wants shown, before the ring makes shapes of it

  H.stage.create = canvas => {
    const ring = draw(canvas); if (!ring) return null;
    const layers = LOOKS.map(({ id }) => ({ id, on: 0, canvas: id === 'ring' ? canvas : $(id), art: null, state: id === 'ring' ? 'ready' : 'new', small: false, rest: 0 })), of = id => layers.find(l => l.id === id);
    let size = [16, 16], first = true, pause = 0;
    // A look nobody sees keeps its programs but gives its pictures back, so seven looks need no more memory than one or two.
    const small = l => { if (l.small) return; l.small = true; l.art.resize(160, 100); }, full = l => { l.small = false; l.rest = 0; l.art.resize(...size); };
    // The other looks are prepared while the first one plays, so changing look never makes the music wait.
    function prepare(l, f, S) {
      if (l.state === 'new') { l.state = 'none'; try { l.art = H[l.id].stage(l.canvas); if (l.art) l.state = 'making'; } catch (e) { console.error(e); } }
      else if (l.state === 'making' && l.art.ready()) { if (l.id === pick) full(l); else small(l); l.art.frame(ask, S, 0, ring.path, f.info.lead.row); l.state = 'ready'; pause = .3; }
    }
    stage = Object.assign(Object.create(ring), {
      resize(w, h) { size = [w, h]; ring.resize(w, h); for (const l of layers) if (l.art && l.state === 'ready' && !l.small) l.art.resize(w, h); },
      frame(f) {
        const S = H.app ? H.app.S : { phase: 'intro', view: 'stage', push: 0 }, now = performance.now(), dt = Math.min(.1, Math.max(0, (now - last) / 1000)); last = now;
        const mine = of(pick), next = mine.state === 'new' || mine.state === 'making' ? mine : layers.find(l => l.state === 'new' || l.state === 'making'); pause -= dt; if (next && (next === mine || pause <= 0)) prepare(next, f, S);
        if (first && (mine.state === 'new' || mine.state === 'making')) return; // open on the chosen look, not on another one
        const want = S.view === 'studio' || mine.state === 'none' ? 'ring' : mine.state === 'ready' ? pick : (layers.find(l => l.on > .5) || layers[0]).id;      // the timeline is the ring, unrolled, whichever look is on
        // Looks lie on top of each other. One fades in over what is there, or fades away to show what is under it, so the light never dips.
        const w = layers.findIndex(l => l.id === want), top = layers[w], pace = dt / .9;
        layers.forEach((l, i) => { if (i > w) l.on = first ? 0 : Math.max(0, l.on - pace); });
        top.on = first || !layers.some((l, i) => i < w && l.on) ? 1 : Math.min(1, top.on + pace); if (top.on === 1) layers.forEach((l, i) => { if (i < w) l.on = 0; });
        // The ring's canvas also feels every touch, for whichever look is on, so it turns clear and is never hidden.
        for (const l of layers) {
          l.canvas.style.visibility = l.on || l.id === 'ring' ? 'visible' : 'hidden'; if (!l.on) { l.canvas.style.opacity = 0; if (l.art && l.state === 'ready' && !l.small && (l.rest += dt) > 2) small(l); continue; } if (l.art) { if (l.small) full(l); l.rest = 0; } l.canvas.style.opacity = (l.on * l.on * (3 - 2 * l.on)).toFixed(3);
          if (l.id === 'ring') ring.frame(f); else l.art.frame(ask, S, dt, ring.path, f.info.lead.row);
        }
        if (first) $('app').classList.add('lit');
        first = false;
      },
      // The app asks for the middle of the ring to know where words go.
      project(s, d, z, row) {
        const p = ring.project(s, d, z, row), l = of(pick);
        if (d !== -H.stage.R0 || l.state !== 'ready' || !l.art || !ask || (H.app && H.app.S.view === 'studio')) return p;
        return l.art.words(ask);
      },
    });
    canvas.addEventListener('pointerdown', e => { const l = of(pick); if (!l.art || l.state !== 'ready' || !ask || H.app.S.view !== 'stage') return; const r = canvas.getBoundingClientRect(); l.art.touch((e.clientX - r.left) / r.width * ask.cw, (e.clientY - r.top) / r.height * ask.ch, ask); });
    return stage;
  };

  function wear(id, quiet) {
    pick = id; store.set(id); $('app').dataset.look = id;
    document.querySelectorAll('#looks button').forEach(b => b.setAttribute('aria-pressed', b.value === id));
    if (location.hash.slice(1) !== id) history.replaceState(null, '', '#' + id);
    const t = $('about'); clearTimeout(hint); t.classList.remove('in');
    if (!quiet) { t.textContent = LOOKS.find(l => l.id === id).about; void t.offsetWidth; t.classList.add('in'); hint = setTimeout(() => t.classList.remove('in'), 6500); }
  }
  const step = d => { const i = LOOKS.findIndex(l => l.id === pick); wear(LOOKS[(i + d + LOOKS.length) % LOOKS.length].id); };

  document.querySelectorAll('#looks button').forEach(b => b.addEventListener('click', () => wear(b.value)));
  addEventListener('hashchange', () => { const l = named(); if (l && l.id !== pick) wear(l.id); });
  addEventListener('keydown', e => { if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight' || e.target.matches('input') || e.target.closest('#corners')) return; e.preventDefault(); step(e.key === 'ArrowLeft' ? -1 : 1); });
  wear(pick);
  H.looks = { LOOKS, wear, get pick() { return pick; } };
})(window.Helium = window.Helium || {});
