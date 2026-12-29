// The stage as it is today: the ring of the first preview, playing whatever the song has at this moment.
(function (H) {
  'use strict';
  const RAD = Math.PI / 180, BEATS = 16;
  function create(canvas) {
    let stage = null; try { stage = H.stage.create(canvas); } catch (e) { return null; }
    if (!stage) return null;
    const tracks = {}, none = new Float32Array(8); let time = 0, win = null, cw = 1, ch = 1, last = null;
    /** The notes of the four bars around the needle, lane by lane. */
    function load(song, at, isJump) {
      win = at;
      for (const l of H.song.LANES) {
        const has = song.tracks[l.id], notes = has ? song.blocks.filter(b => b.tr === l.id).flatMap(b => H.tune.heard(b, at, at + BEATS)).map(n => ({ ...n, b: n.b - at })) : [];
        const t = tracks[l.id] || (tracks[l.id] = { presence: 0, out: 1, dim: 1, notes: [], birth: -1e9, swap: -1e9 });
        if (JSON.stringify(notes) !== JSON.stringify(t.notes)) { t.old = isJump ? null : t.notes; t.birth = isJump ? -1e9 : at; }
        Object.assign(t, { notes, goal: has ? 1 : 0, voice: l.id });
      }
    }
    return {
      resize(w, h) { cw = w; ch = h; const k = Math.min(devicePixelRatio || 1, 2, Math.sqrt(3.2e6 / (w * h))); stage.resize(w * k, h * k); },
      frame(dt, { song, pos, playing, gain, spb, calm }) {
        time += dt; const at = Math.floor(pos / BEATS) * BEATS;
        if (at !== win || song !== last) { load(song, at, win === null || at !== win + BEATS || song !== last); last = song; }
        let kick = 9;
        for (const id in tracks) {
          const t = tracks[id], on = gain(id); t.presence += (t.goal - t.presence) * (1 - Math.exp(-dt * 5)); t.dim += ((on === 0 ? .07 : t.notes.length ? 1 : .25) - t.dim) * (1 - Math.exp(-dt * 6));
          if (id === 'drums' && on) for (const n of t.notes) if (n.k === 'kick') { const a = pos - at - n.b; if (a >= 0) kick = Math.min(kick, a * spb); }
        }
        const drift = calm ? 0 : 1, high = Math.max(1.98, 2.44 / (cw / ch)), shown = {}; for (const id in tracks) if (tracks[id].presence > .01) shown[id] = tracks[id];
        const f = H.scene.build({
          cw, ch, beat: pos, spb, time, tracks: shown, unroll: 0, open: 0, visible: high, pitch: (22 + Math.sin(time * .16 + 1) * 1.1 * drift) * RAD, yaw: (-14 + Math.sin(time * .21) * 3.2 * drift) * RAD, stand: 0, target: [0, .07, .04], lift: [0, .24, 0], shift: [0, -.022], feather: 0,
          wet: .4, fog: .62, gloss: .12, inset: { left: 0, right: 0, top: 0, bottom: 0 }, recenter: 0, live: playing ? 1 : 0, rest: .034, thump: playing ? Math.exp(-kick * 9) * drift : 0, tall: 0, calm,
          voiceLine: { d: .43 - H.stage.R0, z: 0, rad: .0052, rgb: [.8, .84, .95], gain: 0 }, sparks: none, sparkCount: 0, exposure: 1,
        });
        if (shown.lead && shown.lead.notes.length) H.scene.melody(stage.path, f, shown.lead, { beat: pos, spb });
        H.scene.voice(stage.path, { t: time, amp: 0, level: 0, comet: 0, head: 0 }); stage.look(f); stage.frame(f);
      },
    };
  }
  H.ring = { create };
})(window.Helium = window.Helium || {});
