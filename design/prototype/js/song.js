// The song, and the session that builds it.
// A session is a list of steps. Each step is something a person said and the edits an agent made.
// The song is never edited in place: it is the result of folding the steps, so undo is "leave one out".
(function (H) {
  'use strict';

  const BEATS = 16;            // the loop: four bars of four
  const CHORDS = [
    { b: 0, d: 8, name: 'Dm7' },
    { b: 8, d: 4, name: 'Fmaj7' },
    { b: 12, d: 4, name: 'G' },
  ];

  // Each track takes one line of helium's emission spectrum, longest wavelength outermost.
  // Colours are linear light, already pulled into the display gamut.
  // r: radius on the ring. half: half the height of its glass. row: height of one pitch row. mid, span: how pitch maps to rows.
  const LANES = [
    { id: 'drums',  name: 'Drums',       nm: 706.5, r: 1.000, half: .040, row: .026, flat: .16, mid: 40, span: 6,   rgb: [1.00, .070, .200] },
    { id: 'bass',   name: 'Bass',        nm: 667.8, r: .905,  half: .046, row: .026, flat: .17, mid: 45, span: 6.5, rgb: [1.00, .190, .085] },
    { id: 'chords', name: 'Chords',      nm: 587.6, r: .812,  half: .050, row: .022, flat: .15, mid: 60, span: 5,   rgb: [1.00, .500, .150] },
    { id: 'piano',  name: 'Piano',       nm: 501.6, r: .722,  half: .050, row: .022, flat: .15, mid: 72, span: 4,   rgb: [.220, 1.00, .640] },
    { id: 'tamb',   name: 'Tambourine', short: 'Tamb',  nm: 492.2, r: .642,  half: .024, row: .020, flat: .15, mid: 54, span: 4,   rgb: [.300, .860, 1.00] },
    { id: 'arp',    name: 'Arpeggiator', short: 'Arp', nm: 471.3, r: .570,  half: .056, row: .020, flat: .14, mid: 81, span: 4.2, rgb: [.090, .360, 1.00] },
    { id: 'lead',   name: 'Lead',        nm: 447.1, r: .490,  half: .062, row: .016, flat: .10, mid: 70, span: 1.6, rgb: [.500, .230, 1.00] },
  ];

  const N = (b, d, m, v = 1, k) => ({ b, d, m, v, k });

  function drums() {
    const n = [];
    for (let b = 0; b < BEATS; b++) {
      n.push({ b, d: .34, m: 36, v: 1, k: 'kick', row: 0 });
      if (b % 2) n.push({ b, d: .16, m: 39, v: .8, k: 'clap', row: 1 });
      n.push({ b: b + .5, d: .12, m: 46, v: .5, k: 'hat', row: -1 });
    }
    return n;
  }

  function chords() {
    const v = [[50, 57, 60, 65], [53, 57, 60, 64], [55, 59, 62, 67]];
    return CHORDS.flatMap((c, i) => v[i].map((m, row) => ({ b: c.b, d: c.d - .3, m, v: .8, row: row - 1.5 })));
  }

  function bassPlain() {
    const roots = [[38, 38, 38, 38], [38, 38, 38, 36], [41, 41, 41, 41], [43, 43, 43, 45]];
    return roots.flatMap((bar, i) => [0, 1.5, 2, 3.5].map((o, j) => N(i * 4 + o, j % 2 ? .4 : 1.0, bar[j], .9)));
  }

  function bassAlive() {
    const g = [0, .5, .75, 1, 1.5, 1.75, 2, 2.5, 2.75, 3, 3.5, 3.75];
    const bars = [
      [38, 50, 38, 38, 50, 48, 38, 50, 45, 48, 50, 45],
      [38, 50, 38, 38, 50, 48, 38, 50, 45, 41, 43, 40],
      [41, 53, 41, 41, 53, 48, 41, 45, 48, 50, 48, 45],
      [43, 55, 43, 43, 55, 53, 43, 47, 50, 43, 47, 48],
    ];
    return bars.flatMap((bar, i) => bar.map((m, j) => N(i * 4 + g[j], j % 3 === 2 ? .2 : .36, m, m > 46 ? .8 : 1)));
  }

  function piano() {
    const v = [[69, 72, 74, 77], [69, 72, 74, 77], [69, 72, 76, 81], [67, 71, 74, 79]];
    return v.flatMap((ch, i) => [0, .75, 1.5, 2.5, 3.25].flatMap((o, j) =>
      ch.map((m, row) => ({ b: i * 4 + o, d: .34, m, v: j === 0 ? 1 : .82, row: row - 1.5 }))));
  }

  function arp() {
    const v = [
      [74, 77, 81, 84, 86, 84, 81, 77], [74, 77, 81, 84, 86, 84, 81, 77],
      [72, 77, 81, 84, 88, 84, 81, 77], [74, 79, 83, 86, 91, 86, 83, 79],
    ];
    const n = [];
    for (let i = 0; i < 64; i++) {
      const m = v[i >> 4][i % 8];
      n.push({ b: i / 4, d: .1, m, v: i % 4 ? .7 : 1, row: (m - 81) / 4.2 });
    }
    return n;
  }

  function tambourine() {
    const n = [];
    for (let i = 0; i < 32; i++) n.push({ b: i / 2, d: .07, m: 54, v: i % 2 ? 1 : .45, row: 0 });
    for (let i = 0; i < 8; i++) n.push({ b: i * 2 + 1.75, d: .05, m: 54, v: .35, row: 0 });
    return n;
  }

  // The melody that gets hummed. Beats, length, pitch.
  const MELODY = [
    [.5, 1, 69], [1.5, .5, 72], [2, 1.5, 74], [3.5, .5, 72],
    [4, 1.5, 69], [5.5, .5, 67], [6, 1, 65], [7, .75, 67],
    [8, 1, 69], [9, 1, 72], [10, 1.5, 76], [11.5, .5, 74],
    [12, 1, 74], [13, 1, 71], [14, 1, 67], [15, .75, 69],
  ].map(([b, d, m]) => ({ b, d, m, v: 1 }));

  // What was said, who heard it, and what changed. `calls` are the MCP tool calls the agent made.
  const STEPS = [
    {
      id: 'chords',
      say: 'We want some chords, kind of disco-y. D minor seven, two bars, into F major seven, into G.',
      did: 'Added chords and a disco beat',
      calls: [
        ['chords_set', 'Dm7 x2, Fmaj7, G'],
        ['track_add', 'chords, poly synth'],
        ['track_add', 'drums, disco kit'],
      ],
      put: { chords: { inst: 'Poly synth', voice: 'synth', notes: chords() }, drums: { inst: 'Disco kit', voice: 'kit', notes: drums() } },
    },
    {
      id: 'organ',
      say: 'Can you change it to more like an organ, but with a Leslie and a kind of phaser on it?',
      did: 'Chords are now an organ, with Leslie and phaser',
      calls: [['track_update', 'chords, drawbar organ'], ['effect_add', 'chords, Leslie, fast'], ['effect_add', 'chords, phaser, slow']],
      put: { chords: { inst: 'Leslie organ', voice: 'organ', notes: chords() } },
    },
    {
      id: 'bass',
      say: 'Let’s bring in a bass line.',
      did: 'Added a bass line',
      calls: [['track_add', 'bass, analog bass'], ['notes_write', 'bass, 16 notes']],
      put: { bass: { inst: 'Analog bass', voice: 'bass', notes: bassPlain() } },
    },
    {
      id: 'alive',
      say: 'Make the bass line more alive.',
      did: 'Bass plays octaves and walks between chords',
      calls: [['notes_write', 'bass, 48 notes']],
      put: { bass: { inst: 'Analog bass', voice: 'bass', notes: bassAlive() } },
    },
    {
      id: 'piano',
      say: 'How about a housey piano? The classic house piano sound.',
      did: 'Added a house piano',
      calls: [['track_add', 'piano, house piano'], ['notes_write', 'piano, 80 notes']],
      put: { piano: { inst: 'House piano', voice: 'piano', notes: piano() } },
    },
    {
      id: 'arp',
      say: 'An arpeggiator type thing, sparkling on top of everything.',
      did: 'Added an arpeggiator',
      calls: [['track_add', 'arp, glass pluck'], ['notes_write', 'arp, 64 notes'], ['effect_add', 'arp, echo, dotted eighth']],
      put: { arp: { inst: 'Glass pluck', voice: 'arp', notes: arp() } },
    },
    {
      id: 'tamb',
      say: 'Bring in a tambourine.',
      did: 'Added a tambourine',
      calls: [['track_add', 'tambourine']],
      put: { tamb: { inst: 'Hand tambourine', voice: 'tamb', notes: tambourine() } },
    },
    {
      id: 'lead', hum: true,
      say: 'I want to put in a lead line. I’ll sing it to you.',
      did: 'Turned the hum into a lead line',
      calls: [['hum_get', '16 notes, D minor'], ['track_add', 'lead, soft lead'], ['notes_write', 'lead, 16 notes']],
      put: { lead: { inst: 'Soft lead', voice: 'lead', notes: MELODY } },
    },
  ];

  // Fold the steps that are switched on into a song.
  function fold(steps) {
    const tracks = {};
    for (const st of steps) {
      for (const id in st.put) {
        if (st.put[id] === null) delete tracks[id];
        else tracks[id] = Object.assign({}, tracks[id], st.put[id], { step: st.id });
      }
    }
    return tracks;
  }

  const NAMES = ['C', 'C♯', 'D', 'E♭', 'E', 'F', 'F♯', 'G', 'A♭', 'A', 'B♭', 'B'];
  const noteName = m => NAMES[((Math.round(m) % 12) + 12) % 12] + (Math.floor(Math.round(m) / 12) - 1);
  const chordAt = b => CHORDS.find(c => b >= c.b && b < c.b + c.d) || CHORDS[0];

  H.song = { BEATS, CHORDS, LANES, STEPS, MELODY, fold, noteName, chordAt, hz: m => 440 * Math.pow(2, (m - 69) / 12) };
})(window.Helium = window.Helium || {});
