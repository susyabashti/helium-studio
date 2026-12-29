// Only in the preview: which of the Laws of UX stands behind what. The names and sentences are from lawsofux.com.
(function (H) {
  'use strict';
  const $ = id => document.getElementById(id), { make, S } = H.app;
  const LAWS = {
    jakob: ['Jakob’s Law', 'jakobs-law', 'Users prefer your site to work the same way as all the other sites they already know.'],
    zeigarnik: ['Zeigarnik Effect', 'zeigarnik-effect', 'People remember uncompleted or interrupted tasks better than completed tasks.'],
    tesler: ['Tesler’s Law', 'teslers-law', 'For any system there is a certain amount of complexity which cannot be reduced.'],
    chunk: ['Chunking', 'chunking', 'Individual pieces of an information set are broken down and then grouped together in a meaningful whole.'],
    fitts: ['Fitts’s Law', 'fittss-law', 'The time to acquire a target is a function of the distance to and size of the target.'],
    similar: ['Law of Similarity', 'law-of-similarity', 'The human eye tends to perceive similar elements as a complete picture, shape, or group.'],
    model: ['Mental Model', 'mental-model', 'A compressed model based on what we think we know about a system and how it works.'],
    joined: ['Uniform Connectedness', 'law-of-uniform-connectedness', 'Elements that are visually connected are perceived as more related than elements with no connection.'],
    postel: ['Postel’s Law', 'postels-law', 'Be liberal in what you accept, and conservative in what you send.'],
    choice: ['Choice Overload', 'choice-overload', 'The tendency for people to get overwhelmed when they are presented with a large number of options.'],
    doherty: ['Doherty Threshold', 'doherty-threshold', 'Productivity soars when a computer and its users interact at a pace (<400ms) that ensures that neither has to wait on the other.'],
    hick: ['Hick’s Law', 'hicks-law', 'The time it takes to make a decision increases with the number and complexity of choices.'],
    region: ['Common Region', 'law-of-common-region', 'Elements tend to be perceived into groups if they are sharing an area with a clearly defined boundary.'],
    razor: ['Occam’s Razor', 'occams-razor', 'Among competing hypotheses that predict equally well, the one with the fewest assumptions should be selected.'],
  };
  const same = ['jakob', '#views', 'You know Stage, Studio and Projector. They keep their look, their place and their keys. Song and Sounds come after them, and nothing else on the screen moves.', .5, 1.24];
  const say = ['postel', '#pill', 'Whatever you call it is fine, on every screen. Helium turns it into music terms, and you never have to.', 1.18, .5];
  const steps = ['joined', '#steps li:nth-child(5)', 'One line joins the steps, and a version branches off from it. You can see where two versions part.', 1, 1];
  const versions = ['model', '#versions', 'You know branches from code. A version works the same way: going back never deletes anything, and you can switch while the music plays.', .8, .5];
  const PINS = {
    stage: [same, ['razor', '#pill', 'Still one control and one picture. The new functions live on screens of their own, so this one stays empty.', 1.18, .5]],
    studio: [same, versions, steps, ['chunk', '#parts', 'You work on one part at a time, up close. The strip above it is the whole song, as it is today.'], say],
    song: [same, ['zeigarnik', '#make:not(.gone)', 'The rest of your song is already sketched behind the loop. Something unfinished asks to be finished.', .5, 1.5], ['tesler', '#view:has(#make.gone) #blocks', 'Arranging a song is work, and it can’t be wished away. Helium does the first round, and you only move what you don’t like.', .5, .62], ['chunk', '#parts:has(.part:nth-child(3))', 'Eighty bars are hard to keep in mind. Eight parts with names are not.', .62, 1.2], ['similar', '#heads .trk:nth-child(3)', 'One instrument, one colour, on every screen. You find the bass without reading.', .5, 1], ['fitts', '#tools:not([hidden])', 'What you can do with a block appears right next to it, not in a menu at the other end of the screen.', .9, -.25], versions, steps, say],
    sounds: [same, ['doherty', '#dials', 'You turn a dial by ear, so you have to hear it at once. The shape follows right away too.', .5, .5], ['hick', '#form', 'One sound is large, and only that one can be changed.', .5, .12], ['choice', '#three:not(:empty)', 'Three ideas side by side, never a list of hundreds.'], ['region', '#pads', 'Everything inside this panel is yours. What you didn’t keep is not in it.', .5, 1.12], say],
  };
  let isOn = false;
  function show() {
    const box = $('laws'); box.replaceChildren(); $('why').setAttribute('aria-pressed', isOn); if (!isOn) return; const taken = [];
    for (const [law, where, text, fx = .5, fy = .5] of PINS[S.view]) {
      const e = document.querySelector(where); if (!e) continue; const r = e.getBoundingClientRect(); if (!r.width || getComputedStyle(e).visibility === 'hidden' || r.right > innerWidth + 40) continue;
      const b = make('button', LAWS[law][0]); box.append(b); const w = b.offsetWidth; let x = Math.min(Math.max(8, r.left + r.width * fx - w / 2), innerWidth - w - 8), y = Math.min(r.top + r.height * fy - 15, innerHeight - 40);
      while (taken.some(t => Math.abs(t.y - y) < 34 && x < t.x + t.w + 6 && x + w + 6 > t.x)) y += y > innerHeight - 80 ? -140 : 35; taken.push({ x, y, w }); b.style.left = x + 'px'; b.style.top = y + 'px'; b.setAttribute('aria-expanded', false);
      b.addEventListener('click', () => { const was = b.getAttribute('aria-expanded') === 'true'; shut(); if (was) return; b.setAttribute('aria-expanded', true); const [name, slug, words] = LAWS[law], d = make('div'), p = make('p'), a = make('a', 'Read about it on lawsofux.com'); p.append(make('q', words)); a.href = `https://lawsofux.com/${slug}/`; a.target = '_blank'; a.rel = 'noopener'; d.append(make('h3', name), p, make('p', text), a); box.append(d);
        d.style.left = Math.min(Math.max(16, x + w / 2 - d.offsetWidth / 2), innerWidth - d.offsetWidth - 16) + 'px'; d.style.top = (y + 38 + d.offsetHeight < innerHeight - 8 ? y + 38 : Math.max(8, y - d.offsetHeight - 8)) + 'px'; });
    }
  }
  const shut = () => { $('laws').querySelectorAll('div').forEach(d => d.remove()); $('laws').querySelectorAll('button').forEach(b => b.setAttribute('aria-expanded', false)); };
  const close = () => { if (isOn) { isOn = false; show(); } };
  $('why').addEventListener('click', () => { isOn = !isOn; show(); }); addEventListener('resize', () => isOn && show());
  H.why = { show: () => isOn && setTimeout(show, 480), close };
})(window.Helium = window.Helium || {});
