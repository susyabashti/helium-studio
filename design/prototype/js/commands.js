// The few things this page understands by itself, so it can be tried without an agent.
// In the app these are the fast lane: small, clear requests that never need to leave the Mac.
// Each command becomes a step, exactly like the ones an agent makes, so it can be undone the same way.
(function (H) {
  'use strict';
  const { STEPS } = H.song;
  const NAMES = [
    ['tamb', /tambourine|\btamb/], ['drums', /drum|\bbeat\b|kick|\bkit\b/], ['bass', /bass/], ['piano', /piano/],
    ['arp', /\barp|sparkl|pluck/], ['lead', /\blead\b|melody|vocal|\bhum\b/], ['chords', /chord|organ|synth|\bpad/],
  ];
  const TITLE = { drums: 'Drums', bass: 'Bass', chords: 'Chords', piano: 'Piano', tamb: 'Tambourine', arp: 'Arpeggiator', lead: 'Lead' };
  const find = id => STEPS.find(s => s.id === id);
  const adds = { drums: 'chords', bass: 'bass', chords: 'chords', piano: 'piano', tamb: 'tamb', arp: 'arp', lead: 'lead' };

  // Returns a step, or { do: name } for the ones that are about the app itself, or null.
  function read(text, now) {
    const t = ' ' + text.toLowerCase().replace(/[’']/g, '').replace(/[^a-z0-9 ]+/g, ' ') + ' ';
    const ids = NAMES.filter(([, re]) => re.test(t)).map(([id]) => id), id = ids[0], has = i => !!now.tracks[i];
    const step = (did, calls, more) => Object.assign({ id: 'you', say: text, did, calls }, more);
    const list = a => a.map((i, k) => (k ? TITLE[i].toLowerCase() : TITLE[i])).join(' and ');

    if (/\bundo\b|take that back|never ?mind|go back/.test(t)) return { do: 'undo' };
    if (/start over|clear (it|everything|the song)|new song/.test(t)) return { do: 'clear' };
    if (/\b(show|open|go to|switch to)\b/.test(t)) { const v = ['stage', 'studio', 'projector'].find(v => t.includes(v)); if (v) return { do: v }; }
    if (/^ (stop|pause|hold on) /.test(t)) return { do: 'pause' };
    if (/^ (play|go|continue|resume) $/.test(t)) return { do: 'play' };

    const num = t.match(/\b(\d{2,3})\b/);
    if (num && /tempo|bpm|beats per|\bto\b|\bat\b/.test(t) && +num[1] >= 60 && +num[1] <= 180) return step(`Tempo is now ${num[1]}`, [['tempo_set', num[1]]], { bpm: +num[1] });
    if (!id && /faster|speed (it )?up|quicker/.test(t)) { const b = Math.min(150, now.bpm + 6); return step(`Tempo is now ${b}`, [['tempo_set', '' + b]], { bpm: b }); }
    if (!id && /slower|slow (it )?down/.test(t)) { const b = Math.max(90, now.bpm - 6); return step(`Tempo is now ${b}`, [['tempo_set', '' + b]], { bpm: b }); }
    if (!id) return null;

    const all = (o) => Object.fromEntries(ids.map(i => [i, o]));
    if (/\bunmute\b|bring .*back|put .*back/.test(t) && has(id)) return step(`${list(ids)} back in`, ids.map(i => ['mix_set', `${i}, on`]), { mix: all({ mute: false }) });
    if (/\bonly\b|\bjust\b|\bsolo\b/.test(t)) return step(`Only ${list(ids).toLowerCase()}`, ids.map(i => ['mix_set', `${i}, solo`]), { mix: Object.fromEntries(Object.keys(now.tracks).map(i => [i, { mute: !ids.includes(i) }])) });
    if (/\bremove\b|\bdelete\b|get rid of/.test(t)) return step(`Removed the ${list(ids).toLowerCase()}`, ids.map(i => ['track_remove', i]), { put: all(null) });
    if (/\bmute\b|\bdrop\b|\blose\b|take out|take .* out|without|\bkill\b|\bstop\b|turn off|no more/.test(t)) return step(`Muted the ${list(ids).toLowerCase()}`, ids.map(i => ['mix_set', `${i}, off`]), { mix: all({ mute: true }) });
    if (/louder|turn .*\bup\b|more volume/.test(t)) return step(`${list(ids)} louder`, ids.map(i => ['mix_set', `${i}, +3 dB`]), { mix: all({ by: 1.4 }) });
    if (/quieter|softer|turn .*\bdown\b|less volume/.test(t)) return step(`${list(ids)} quieter`, ids.map(i => ['mix_set', `${i}, -3 dB`]), { mix: all({ by: .7 }) });
    if (ids.includes('chords') && /organ|leslie/.test(t)) return step('Chords are now an organ', [['track_update', 'chords, drawbar organ']], { put: find('organ').put });
    if (ids.includes('chords') && /synth/.test(t)) return step('Chords are now a synth', [['track_update', 'chords, poly synth']], { put: { chords: find('chords').put.chords } });
    if (id === 'bass' && /simpl|plain|calm|less/.test(t)) return step('Bass is back to the root notes', [['notes_write', 'bass, 16 notes']], { put: find('bass').put });
    if (id === 'bass' && has('bass') && /alive|livel|busy|busier|funk|octave|more/.test(t)) return step('Bass plays octaves and walks between chords', [['notes_write', 'bass, 48 notes']], { put: find('alive').put });
    if (/\badd\b|bring|\bput\b|\bwant\b|\bgive\b|need|lets|how about|play/.test(t)) {
      const missing = ids.filter(i => !has(i));
      if (!missing.length) return step(`${list(ids)} back in`, ids.map(i => ['mix_set', `${i}, on`]), { mix: all({ mute: false }) });
      return step(`Added the ${list(missing).toLowerCase()}`, missing.map(i => ['track_add', i]), { put: Object.fromEntries(missing.map(i => [i, find(adds[i]).put[i]])) });
    }
    return null;
  }

  H.commands = { read, TITLE, tries: ['Mute the drums', 'Faster', 'Only bass and piano', 'Make the chords a synth', 'Undo'] };
})(window.Helium = window.Helium || {});
