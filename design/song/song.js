// A whole song: parts on top, tracks from top to bottom, and blocks that can lie anywhere and be of any length.
// Everything here is a plain function from one song to the next, so that any step can be taken back or left out.
(function (H) {
  'use strict';
  const { STEPS, LANES } = H.song, BAR = 4;

  /* ---- What blocks play. A phrase has a length of its own, and a block that is longer plays it again. ---- */
  const phrases = {};
  const phrase = (id, name, bars, notes) => (phrases[id] = { id, name, len: bars * BAR, notes });
  const put = (step, track) => STEPS.find(s => s.id === step).put[track].notes;
  phrase('drums', 'Disco beat', 4, put('chords', 'drums'));
  phrase('chords', 'Chords', 4, put('organ', 'chords'));
  phrase('bass-plain', 'First bass line', 4, put('bass', 'bass'));
  phrase('bass', 'Bass line', 4, put('alive', 'bass'));
  phrase('piano', 'House piano', 4, put('piano', 'piano'));
  phrase('arp', 'Arpeggio', 4, put('arp', 'arp'));
  phrase('tamb', 'Tambourine', 4, put('tamb', 'tamb'));
  phrase('lead', 'Hummed melody', 4, put('lead', 'lead'));

  // A chorus with chords of its own. It runs for eight bars before anything comes back.
  const CHORUS = [
    { root: 34, low: [53, 58, 62, 69], high: [70, 74, 77, 81] }, { root: 36, low: [52, 55, 60, 67], high: [67, 72, 76, 79] },
    { root: 33, low: [52, 57, 60, 67], high: [69, 72, 76, 79] }, { root: 38, low: [53, 57, 60, 65], high: [69, 72, 74, 77] },
    { root: 34, low: [53, 58, 62, 69], high: [70, 74, 77, 81] }, { root: 36, low: [52, 55, 60, 67], high: [72, 76, 79, 84] },
    { root: 41, low: [53, 57, 60, 64], high: [69, 72, 77, 81] }, { root: 33, low: [52, 57, 61, 67], high: [69, 73, 76, 79] },
  ];
  const over = make => CHORUS.flatMap((c, i) => make(c).map(n => ({ v: 1, ...n, b: n.b + i * BAR })));
  phrase('chorus-chords', 'Chorus chords', 8, over(c => c.low.map(m => ({ b: 0, d: 3.8, m, v: .8 }))));
  phrase('chorus-piano', 'Chorus piano', 8, over(c => [0, .75, 1.5, 2.5, 3.25].flatMap(b => c.high.map(m => ({ b, d: .34, m, v: b ? .82 : 1 })))));
  phrase('chorus-bass', 'Chorus bass', 8, over(c => [0, .5, .75, 1, 1.5, 1.75, 2, 2.5, 2.75, 3, 3.5, 3.75].map((b, i) => ({ b, d: i % 3 === 2 ? .2 : .36, m: c.root + [0, 12, 0, 0, 12, 7, 0, 12, 7, 12, 12, 7][i], v: i % 3 ? .85 : 1 }))));
  phrase('chorus-arp', 'Chorus arpeggio', 8, over(c => [0, 1, 2, 3, 4, 3, 2, 1, 0, 1, 2, 3, 4, 3, 2, 1].map((k, i) => ({ b: i / 4, d: .1, m: [...c.high, c.high[0] + 12][k] + (c.high[0] < 70 ? 12 : 0), v: i % 4 ? .7 : 1 }))));
  const TUNE = [[0, 1.5, 74], [1.5, .5, 77], [2, 2, 81], [4, 1.5, 79], [5.5, .5, 76], [6, 2, 72], [8, 1.5, 76], [9.5, .5, 74], [10, 1, 72], [11, 1, 69], [12, 3, 74], [16, 1, 74], [17, 1, 77], [18, 1, 81], [19, 1, 82], [20, 1.5, 84], [21.5, .5, 82], [22, 2, 79], [24, 2, 81], [26, 1, 77], [27, 1, 79], [28, 2, 76], [30, 1.5, 73]].map(([b, d, m]) => ({ b, d: d * .96, m, v: 1 }));
  phrase('chorus-lead', 'Chorus melody', 8, TUNE);
  // Sixteen bars in one piece, with a pause in the middle.
  phrase('voice', 'Your recording', 16, [...TUNE.map(n => ({ ...n, m: n.m - 12 })), ...TUNE.filter(n => n.b >= 12).map(n => ({ ...n, b: n.b + 32, m: n.m - 12 }))]);
  phrase('fill', 'Drum fill', 1, [{ b: 0, d: .34, k: 'kick', v: 1 }, { b: 1, d: .34, k: 'kick', v: 1 }, ...[0, 1, 2, 2.5, 3, 3.25, 3.5, 3.75].map((b, i) => ({ b, d: .16, k: 'clap', v: .45 + i * .07 }))].map(n => ({ m: n.k === 'kick' ? 36 : 39, ...n })));

  // What a sound of your own plays when it joins the song.
  const stab = (c, tones) => [[0, 1.3], [2.5, .4], [3, .9]].flatMap(([b, d]) => tones(c).map(m => ({ b, d, m, v: b ? .85 : 1 })));
  phrase('own-loop', 'Big chords', 4, [[50, 62, 69, 74], [50, 62, 65, 72], [53, 65, 69, 72], [55, 62, 67, 71]].flatMap((c, i) => stab(c, x => x).map(n => ({ ...n, b: n.b + i * BAR }))));
  phrase('own-chorus', 'Big chords', 8, over(c => stab(c, x => [x.root + 24, ...x.high.slice(0, 3)].map(m => m > 76 ? m - 12 : m))));
  phrase('own-hit', 'One hit', 8, [{ b: 0, d: 4, m: 48, v: 1 }]);
  const CHORDS = { chords: [[0, 'Dm7'], [8, 'Fmaj7'], [12, 'G']], 'chorus-chords': ['B♭maj7', 'C', 'Am7', 'Dm7', 'B♭maj7', 'C', 'Fmaj7', 'A7'].map((n, i) => [i * 4, n]) };

  const TRACKS = [
    ...LANES.map(l => ({ id: l.id, name: l.name, short: l.short || l.name, rgb: l.rgb })),
    { id: 'own', name: 'Own sound', short: 'Own', rgb: [1, .46, .84] },
    { id: 'voice', name: 'Vocals', short: 'Vocals', rgb: [.92, .93, 1] },
  ];
  const VOICES = { drums: ['Disco kit', 'kit'], bass: ['Analog bass', 'bass'], chords: ['Leslie organ', 'organ'], piano: ['House piano', 'piano'], tamb: ['Hand tambourine', 'tamb'], arp: ['Glass pluck', 'arp'], lead: ['Soft lead', 'lead'], voice: ['Your voice', 'hum'], own: ['Your sound', 'none'] };
  /** These can play what was written for another one of them. */
  const swaps = id => ['bass', 'chords', 'piano', 'arp', 'lead', 'own'].includes(id);

  /* ---- Small tools ---- */
  let count = 0;
  const fresh = () => 'n' + ++count;
  const end = b => b.at + b.len, total = s => s.parts.reduce((a, p) => a + p.len, 0);
  const startOf = (s, id) => { let at = 0; for (const p of s.parts) { if (p.id === id) return at; at += p.len; } return -1; };
  const partAt = (s, beat) => { let at = 0; for (const p of s.parts) { at += p.len; if (beat < at) return p; } return s.parts[s.parts.length - 1]; };
  const find = (s, id) => s.blocks.find(b => b.id === id);
  const at = (s, tr, beat) => s.blocks.find(b => b.tr === tr && b.at <= beat && end(b) > beat);

  /** Makes room on a track. What was there is shortened, or parted in two. */
  const clear = (blocks, tr, from, to, but = []) => blocks.flatMap(b => {
    if (b.tr !== tr || but.includes(b.id) || b.at >= to || end(b) <= from) return [b];
    const left = b.at < from, right = end(b) > to;
    return [...(left ? [{ ...b, len: from - b.at }] : []), ...(right ? [{ ...b, id: left ? `${b.id}/${to}` : b.id, at: to, len: end(b) - to, off: b.off + to - b.at }] : [])];
  });
  /** Nothing begins before the song, no two blocks share a name, and the last part lasts as long as there is something to hear. */
  function tidy(s) {
    const seen = new Set(), blocks = s.blocks.filter(b => b.len > 0 && end(b) > 0).map(b => { let id = b.id; while (seen.has(id)) id += '+'; seen.add(id); return id === b.id ? b : { ...b, id }; });
    const last = Math.ceil(Math.max(0, ...blocks.map(end)) / BAR) * BAR, more = last - total(s);
    return { ...s, blocks, parts: more > 0 ? s.parts.map((p, i) => i === s.parts.length - 1 ? { ...p, len: p.len + more } : p) : s.parts };
  }
  const lay = (s, list) => tidy({ ...s, blocks: list.reduce((all, b) => [...clear(all, b.tr, b.at, end(b), list.map(x => x.id)), b], s.blocks.filter(b => !list.some(x => x.id === b.id))) });

  /** A song as a list of parts that carry their own blocks along, and back again. */
  function apart(s) {
    let from = 0;
    return s.parts.map(p => {
      const to = from + p.len, start = from; from = to;
      return { ...p, blocks: s.blocks.filter(b => b.at < to && end(b) > start).map(b => { const a = Math.max(b.at, start); return { ...b, id: a > b.at ? `${b.id}|${p.id}` : b.id, at: a - start, len: Math.min(end(b), to) - a, off: b.off + a - b.at }; }) };
    });
  }
  function together(s, list) {
    let from = 0; const blocks = [];
    for (const p of list) { for (const b of p.blocks) blocks.push({ ...b, at: b.at + from }); from += p.len; }
    return tidy({ ...s, parts: list.map(({ blocks: _, ...p }) => p), blocks });
  }
  const onParts = change => s => { const list = apart(s), done = change(list); return together(s, done || list); };

  /* ---- Steps ---- */
  const block = (id, tr, ph, at, len, off = 0) => ({ id, tr, ph, at, len, off });
  const bars = n => n === 1 ? '1 bar' : `${n} bars`;
  const add = (tr, ph) => s => ({ ...s, tracks: { ...s.tracks, [tr]: s.tracks[tr] || VOICES[tr] }, blocks: [...s.blocks.filter(b => b.tr !== tr), block(tr, tr, ph, 0, 16)] });
  const empty = { bpm: 122, tracks: {}, parts: [{ id: 'loop', name: 'Loop', len: 16 }], blocks: [] };

  // The order in which the instruments came in is what makes a replay sound like a song. So that is how it begins.
  function arrange(s) {
    const plan = [
      ['Intro', 8, { chords: 0, tamb: 4, arp: 4 }],
      ['Verse', 16, { chords: 0, drums: 0, bass: 0, piano: 8, tamb: 8 }, true],
      ['Chorus', 8, { chords: 0, drums: 0, bass: 0, piano: 0, tamb: 0, arp: 0, lead: 0 }],
      ['Verse 2', 8, { chords: 0, drums: 0, bass: 0, piano: 0, tamb: 0 }, true],
      ['Chorus 2', 8, { chords: 0, drums: 0, bass: 0, piano: 0, tamb: 0, arp: 0, lead: 0 }],
      ['Break', 8, { chords: 0, arp: 0, lead: 4 }],
      ['Chorus 3', 16, { chords: 0, drums: 0, bass: 0, piano: 0, tamb: 0, arp: 0, lead: 0 }],
      ['Outro', 8, { chords: 0, drums: 0, arp: 4 }],
    ];
    const loop = Object.fromEntries(s.blocks.map(b => [b.tr, b])), used = new Set(), blocks = []; let from = 0;
    const parts = plan.map(([name, len, heard, isQuiet], i) => {
      for (const tr in heard) if (loop[tr]) { blocks.push(block(used.has(tr) ? `${tr}-${i}` : tr, tr, tr === 'bass' && isQuiet && loop[tr].ph === 'bass' ? 'bass-plain' : loop[tr].ph, (from + heard[tr]) * BAR, (tr === 'drums' && name === 'Outro' ? 4 : len - heard[tr]) * BAR)); used.add(tr); }
      from += len; return { id: 'p' + i, name, len: len * BAR };
    });
    return { ...s, parts, blocks };
  }

  const steps = {
    move: (ids, by, to, copy) => s => {
      const moved = ids.map(id => find(s, id)).filter(Boolean).map(b => ({ ...b, id: copy ? `${b.id}~${copy}` : b.id, tr: to && swaps(b.tr) ? to : b.tr, at: Math.max(0, b.at + by) }));
      return lay({ ...s, tracks: to ? { ...s.tracks, [to]: s.tracks[to] || VOICES[to] } : s.tracks }, moved);
    },
    size: (id, from, to) => s => { const b = find(s, id); if (!b) return s; const L = phrases[b.ph].len; return lay(s, [{ ...b, at: from, len: to - from, off: ((b.off + from - b.at) % L + L) % L }]); },
    split: (ids, beat, name) => s => ({ ...s, blocks: s.blocks.flatMap(b => ids.includes(b.id) && b.at < beat && end(b) > beat ? [{ ...b, len: beat - b.at }, { ...b, id: `${b.id}~${name}`, at: beat, len: end(b) - beat, off: b.off + beat - b.at }] : [b]) }),
    remove: ids => s => ({ ...s, blocks: s.blocks.filter(b => !ids.includes(b.id)) }),
    lay: (...list) => s => lay({ ...s, tracks: list.reduce((t, b) => ({ ...t, [b.tr]: t[b.tr] || VOICES[b.tr] }), s.tracks) }, list),
    swap: (ids, change) => s => ({ ...s, blocks: s.blocks.map(b => ids.includes(b.id) ? { ...b, ph: change(b) } : b) }),
    order: (id, to) => onParts(list => { const i = list.findIndex(p => p.id === id); if (i >= 0) { const [p] = list.splice(i, 1); list.splice(to, 0, p); } }),
    again: (id, name) => onParts(list => { const i = list.findIndex(p => p.id === id); if (i >= 0) list.splice(i + 1, 0, { ...list[i], id: `${id}~${name}`, blocks: list[i].blocks.map(b => ({ ...b, id: `${b.id}~${name}` })) }); }),
    drop: id => onParts(list => list.length > 1 ? list.filter(p => p.id !== id) : list),
    rename: (id, name) => s => ({ ...s, parts: s.parts.map(p => p.id === id ? { ...p, name } : p) }),
    extra: (id, name) => s => ({ ...s, parts: [...s.parts, { id, name, len: 8 * BAR }] }),
    /** What sounds at the end of a part goes on, or stops earlier. */
    last: (id, len) => onParts(list => list.map(p => p.id !== id ? p : { ...p, len, blocks: p.blocks.filter(b => b.at < len).map(b => end(b) >= Math.min(p.len, len) ? { ...b, len: len - b.at } : b) })),
    take: (id, other, name) => onParts(list => list.map(p => { const from = p.id === id && apart(other).find(q => q.id === id); return from ? { ...from, blocks: from.blocks.map(b => ({ ...b, id: `${b.id}~${name}` })) } : p; })),
    chorus: ids => onParts(list => list.map(p => {
      if (!ids(p)) return p;
      const kept = p.blocks.filter(b => b.tr === 'drums' || b.tr === 'tamb' || b.tr === 'voice');
      return { ...p, blocks: [...kept, ...['chords', 'bass', 'piano', 'arp', 'lead'].map(tr => block(`${p.id}:${tr}`, tr, `chorus-${tr}`, 0, p.len))] };
    })),
    bare: id => onParts(list => list.map(p => {
      if (p.id !== id) return p;
      const kept = p.blocks.filter(b => ['chords', 'lead', 'voice'].includes(b.tr)), own = kept.some(b => b.ph === 'chorus-chords');
      return { ...p, blocks: kept.some(b => b.tr !== 'chords') ? kept : [...kept, block(`${p.id}:bare`, 'lead', own ? 'chorus-lead' : 'lead', 0, p.len)] };
    })),
    /** A sound of your own: instead of the one that a track has, or on a track of its own, in every chorus. */
    sound: (tr, name, voice, isHit) => s => {
      const next = { ...s, tracks: { ...s.tracks, [tr]: [name, voice] } }; if (tr !== 'own' || s.tracks.own) return next;
      let from = 0; const spots = s.parts.map(p => { const at = from; from += p.len; return { p, at }; }), some = spots.filter(x => /chorus/i.test(x.p.name));
      return lay(next, (some.length ? some : spots).map(({ p, at: a }) => { const rich = s.blocks.some(b => b.ph === 'chorus-chords' && b.at === a); return block(`own:${p.id}`, 'own', isHit ? 'own-hit' : rich ? 'own-chorus' : 'own-loop', a, p.len); }));
    },
    slower: s => ({ ...s, bpm: 104, tracks: { ...s.tracks, chords: ['Warm synth', 'synth'] }, blocks: s.blocks.map(b => b.ph === 'bass' ? { ...b, ph: 'bass-plain' } : b) }),
    arrange,
  };

  /* ---- Phrases made from others ---- */
  function calmer(id) {
    const p = phrases[id], key = id + ', calmer'; if (phrases[key] || id === 'voice') return phrases[key] ? key : id;
    const notes = p.notes.filter(n => n.k ? n.k !== 'clap' && (n.k === 'hat' || n.b % 2 === 0) : n.b % 1 === 0 && (p.len < 8 || p.notes.length < 24 || n.b % 2 === 0)).map(n => ({ ...n, v: n.v * .75, d: n.k ? n.d : Math.max(n.d, .8) }));
    phrase(key, `${p.name}, calmer`, p.len / BAR, notes); return key;
  }
  function higher(id) { const p = phrases[id], key = id + ', higher'; if (!phrases[key]) phrase(key, `${p.name}, higher`, p.len / BAR, p.notes.map(n => ({ ...n, m: n.m + 12 }))); return key; }
  function answer(tr) {
    const key = 'answer-' + tr, by = { bass: -36, chords: -12, piano: 0, arp: 12, lead: 0 }[tr] || 0;
    if (!phrases[key]) phrase(key, 'An answer', 4, [[1, .5, 77], [1.5, .5, 79], [2, 1.6, 81], [5, .5, 79], [5.5, .5, 77], [6, 1.6, 74], [9, .5, 74], [9.5, .5, 77], [10, 1, 79], [11, 1, 81], [13, .5, 84], [13.5, .5, 81], [14, 1.7, 79]].map(([b, d, m]) => ({ b, d, m: m + by, v: .9 })));
    return key;
  }

  /** The notes of a block that begin in a stretch of the song. */
  function heard(b, from, to) {
    const { len: L, notes } = phrases[b.ph], out = [], base = b.at - b.off;
    for (let k = Math.floor((Math.max(from, b.at) - base) / L) - 1, last = Math.ceil((Math.min(to, end(b)) - base) / L); k <= last; k++) for (const n of notes) {
      const t = base + k * L + n.b;
      if (t >= b.at - 1e-6 && t < end(b) - 1e-6 && t >= from && t < to) out.push({ ...n, b: t, d: Math.min(n.d, end(b) - t) });
    }
    return out;
  }

  H.tune = { BAR, CHORDS, TRACKS, VOICES, phrases, steps, block, bars, add, empty, fresh, swaps, end, total, startOf, partAt, find, at, heard, calmer, higher, answer };
})(window.Helium = window.Helium || {});
