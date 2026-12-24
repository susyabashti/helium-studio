// The band. Every sound is synthesised here, so the page ships no samples.
// The clock is the audio clock: beat 0 sits at `t0`, and notes are queued a little ahead of time.
(function (H) {
  'use strict';
  const { BEATS, hz } = H.song;
  const AHEAD = 0.14;                       // seconds of music queued in advance

  function create(given) {
    const AC = window.AudioContext || window.webkitAudioContext;
    let ctx = given;
    if (!ctx) { if (!AC) return null; try { ctx = new AC({ latencyHint: 'interactive' }); } catch (e) { return null; } }
    const sr = ctx.sampleRate;

    const gain = (v, to) => { const g = ctx.createGain(); g.gain.value = v; if (to) g.connect(to); return g; };
    const filter = (type, f, q, to) => { const b = ctx.createBiquadFilter(); b.type = type; b.frequency.value = f; b.Q.value = q || 0; if (to) b.connect(to); return b; };
    const pan = (v, to) => { const p = ctx.createStereoPanner ? ctx.createStereoPanner() : gain(1); if (p.pan) p.pan.value = v; if (to) p.connect(to); return p; };
    const lfo = (rate, depth, param) => { const o = ctx.createOscillator(), g = gain(depth); o.frequency.value = rate; o.connect(g); g.connect(param); o.start(); return { o, g }; };

    const noise = (() => {
      const b = ctx.createBuffer(1, sr * 2, sr), d = b.getChannelData(0);
      for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
      return b;
    })();
    const wave = amps => { const im = new Float32Array(amps.length + 1), re = new Float32Array(amps.length + 1); amps.forEach((a, i) => { im[i + 1] = a; }); return ctx.createPeriodicWave(re, im); };
    const DRAWBARS = wave([.80, .85, .55, .50, 0, .32, 0, .26, 0, .08, 0, .07]);        // drawn from the 16-foot bar up
    const STRINGS = wave([1, .62, .40, .30, .17, .13, .07, .06, .035, .02]);

    // Out: talk filter, limiter, meter
    const limiter = ctx.createDynamicsCompressor();
    limiter.threshold.value = -9; limiter.knee.value = 6; limiter.ratio.value = 14; limiter.attack.value = .003; limiter.release.value = .14;
    const volume = gain(0, ctx.destination); limiter.connect(volume);            // the compressor adds its own make-up gain, hence .82 below
    const master = gain(.92, limiter), band = gain(1, master);
    const air = filter('highshelf', 2200, 0, band); air.gain.value = 5.5;
    const talk = filter('lowpass', 19000, .4, air);
    const duck = gain(1, talk);             // everything but the drums breathes with the kick

    // Room and echo
    const hall = ctx.createConvolver();
    hall.buffer = (() => {
      const n = Math.floor(sr * 1.9), b = ctx.createBuffer(2, n, sr);
      for (let c = 0; c < 2; c++) {
        const d = b.getChannelData(c); let lp = 0;
        for (let i = 0; i < n; i++) { const t = i / n, k = .55 - .42 * t; lp += ((Math.random() * 2 - 1) - lp) * k; d[i] = lp * Math.pow(1 - t, 2.6) * (i < sr * .012 ? i / (sr * .012) : 1); }
      }
      return b;
    })();
    hall.connect(gain(.62, talk));
    const wetHall = gain(1, filter('highpass', 260, .3, hall));
    const echo = gain(1), echoL = ctx.createDelay(2), echoR = ctx.createDelay(2), echoTone = filter('bandpass', 2300, .4);
    echo.connect(echoTone); echoTone.connect(echoL); echoL.connect(pan(-.65, duck)); echoL.connect(gain(.62, echoR)); echoR.connect(pan(.65, duck)); echoR.connect(gain(.44, echoL));
    echoR.connect(gain(.25, wetHall));

    // One channel per track
    const ch = {};
    const SEND = { drums: .05, bass: 0, chords: .22, piano: .16, tamb: .12, arp: .28, lead: .34 };
    H.song.LANES.forEach(l => { const g = gain(1, l.id === 'drums' || l.id === 'tamb' ? talk : duck); g.connect(gain(SEND[l.id], wetHall)); ch[l.id] = g; });
    const clapHall = gain(.30, wetHall);

    // The organ goes through a phaser, then a turning speaker: pitch, level and place all swing together.
    const organ = gain(.9), phased = gain(.55), horn = ctx.createDelay(.05), hornAmp = gain(.82), hornPan = pan(0, ch.chords), hornTone = filter('peaking', 1500, .8, hornAmp);
    {
      let node = organ; const stages = [420, 700, 1200, 2100].map(f => { const a = filter('allpass', f, .7); node.connect(a); node = a; return a; });
      node.connect(phased); node.connect(gain(.32, stages[0])); stages.forEach((a, i) => lfo(.21, 260 * (i + 1) * .7, a.frequency));
      hornTone.gain.value = 3; horn.delayTime.value = .004; organ.connect(gain(.75, horn)); phased.connect(horn); horn.connect(hornTone); hornAmp.connect(hornPan);
      lfo(6.7, .00042, horn.delayTime); lfo(6.7, .22, hornAmp.gain); if (hornPan.pan) lfo(6.7, .5, hornPan.pan);
      organ.connect(filter('lowpass', 260, .5, gain(.35, ch.chords)));
    }

    function burst(t, len, type, f, q, v, to) {
      const s = ctx.createBufferSource(), g = gain(0); s.buffer = noise;
      g.gain.setValueAtTime(v, t); g.gain.exponentialRampToValueAtTime(.0008, t + len);
      s.connect(filter(type, f, q, g)); g.connect(to); s.start(t, Math.random() * 1.6, len + .02);
      return g;
    }
    function osc(type, f, t, end, to, cents) {
      const o = ctx.createOscillator(); if (typeof type === 'string') o.type = type; else o.setPeriodicWave(type);
      o.frequency.setValueAtTime(f, t); if (cents) o.detune.value = cents; o.connect(to); o.start(t); o.stop(end); return o;
    }
    const shape = (g, t, a, peak, d, sus, end, r) => {       // attack, decay, sustain, release
      g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(peak, t + a); g.gain.setTargetAtTime(sus, t + a, d); g.gain.setTargetAtTime(0, end, r);
    };

    const VOICE = {
      kit(n, t, len, to) {
        if (n.k === 'kick') {
          const g = gain(0, to), o = osc('sine', 176, t, t + .42, g);
          o.frequency.exponentialRampToValueAtTime(56, t + .06); o.frequency.exponentialRampToValueAtTime(43, t + .32);
          g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(.84, t + .002); g.gain.setTargetAtTime(.0001, t + .07, .075);
          burst(t, .014, 'highpass', 2600, .4, .22, to);
          duck.gain.setTargetAtTime(.40, t, .004); duck.gain.setTargetAtTime(1, t + .055, .085);
        } else if (n.k === 'clap') {
          for (const [d, v] of [[0, .30], [.011, .26], [.022, .40]]) burst(t + d, d === .022 ? .19 : .016, 'bandpass', 1450, 1.1, v * n.v * 1.5, to).connect(clapHall);
        } else burst(t, .13, 'highpass', 8200, .8, .20 * n.v * 1.5, to);
      },
      synth(n, t, len, to) {
        const g = gain(0), f = filter('lowpass', 700, .9, g), end = t + len; g.connect(to);
        shape(g, t, .025, .060, .4, .045, end, .10); f.frequency.setValueAtTime(700, t); f.frequency.linearRampToValueAtTime(3400, t + Math.min(len, 1.4)); f.frequency.linearRampToValueAtTime(1900, end);
        for (const c of [-11, 2, 12]) osc('sawtooth', hz(n.m), t, end + .6, f, c);
      },
      organ(n, t, len) {
        const g = gain(0, organ), end = t + len; shape(g, t, .008, .18, .2, .157, end, .03);
        osc(DRAWBARS, hz(n.m) / 2, t, end + .3, g); burst(t, .012, 'bandpass', 2400, .8, .05, organ);
      },
      bass(n, t, len, to) {
        const g = gain(0, to), f = filter('lowpass', 300, 6, g), end = t + len; shape(g, t, .004, .165 * n.v, .16, .11 * n.v, end, .022);
        f.frequency.setValueAtTime(260 + 1500 * n.v, t); f.frequency.setTargetAtTime(280, t + .004, .07);
        osc('sawtooth', hz(n.m), t, end + .2, f); osc('square', hz(n.m), t, end + .2, gain(.35, f), 6); osc('sine', hz(n.m), t, end + .2, gain(.75, g));
      },
      piano(n, t, len, to) {
        const g = gain(0, to), f = filter('lowpass', 7200, .3, g), end = t + len + .05; shape(g, t, .002, .105 * n.v, .19, .026, end, .05);
        f.frequency.setValueAtTime(7600 * n.v, t); f.frequency.setTargetAtTime(2200, t + .01, .16);
        for (const c of [-5, 5]) osc(STRINGS, hz(n.m), t, end + .35, f, c);
        burst(t, .018, 'bandpass', 1900, .8, .035 * n.v, to);
      },
      tamb(n, t, len, to) { burst(t, .06 + .05 * n.v, 'bandpass', 9400, 1.6, .46 * n.v, to); burst(t + .012, .05, 'bandpass', 6400, 5, .27 * n.v, to); },
      arp(n, t, len, to) {
        const g = gain(0), f = hz(n.m); g.connect(to); g.connect(gain(.34, echo)); shape(g, t, .002, .13 * n.v, .085, 0, t + .3, .03);
        const m = gain(f * 1.9), c = osc('sine', f, t, t + .6, g); m.gain.setTargetAtTime(f * .05, t, .06); m.connect(c.frequency); osc('sine', f * 3.004, t, t + .6, m);
      },
      lead(n, t, len) {                     // one voice, so it can slide from note to note
        const f = hz(n.m); mono.f.forEach(p => p.setTargetAtTime(f, t, .016)); mono.g.gain.setTargetAtTime(.135 * n.v, t, .014); mono.g.gain.setTargetAtTime(0, t + len - .012, .035);
      },
    };

    const mono = (() => {
      const g = gain(0), f = filter('lowpass', 2100, 1.4, g), a = ctx.createOscillator(), b = ctx.createOscillator(); g.connect(ch.lead); g.connect(gain(.22, echo));
      a.type = 'sawtooth'; b.type = 'triangle'; b.detune.value = 7; a.connect(gain(.42, f)); b.connect(gain(.95, f)); a.frequency.value = b.frequency.value = 440; a.start(); b.start();
      const v = lfo(5.3, 7, a.detune); v.g.connect(b.detune);
      return { g, f: [a.frequency, b.frequency] };
    })();

    // A hummed voice: a buzz through a closed mouth.
    const hum = (() => {
      const g = gain(0), o = ctx.createOscillator(), out = gain(.9, g); o.setPeriodicWave(wave([1, .55, .38, .25, .18, .12, .09, .07, .05, .04])); o.frequency.value = 220;
      for (const [f, q, v] of [[260, 2.2, 1], [900, 5, .16], [2300, 7, .05]]) o.connect(filter('bandpass', f, q, gain(v, out)));
      o.connect(filter('lowpass', 420, .6, gain(.5, out))); o.start(); g.connect(master); g.connect(gain(.30, wetHall));
      return { g, f: o.frequency };
    })();

    let spb = 60 / 122, t0 = 0, horizon = 0, timer = 0, parts = () => [], on = false, loud = 1;
    const beatAt = t => (t - t0) / spb;

    function pump() {
      const until = beatAt(ctx.currentTime + AHEAD);
      if (until <= horizon) return;
      for (const p of parts()) for (const n of p.notes) {
        for (let b = Math.ceil((horizon - n.b) / BEATS) * BEATS + n.b; b < until; b += BEATS) {
          if (b < p.from - 1e-6 || b >= p.to - 1e-6 || !VOICE[p.voice]) continue;
          VOICE[p.voice](n, Math.max(ctx.currentTime, t0 + b * spb), n.d * spb, ch[p.id]);
        }
      }
      horizon = until;
    }
    const retime = () => { echoL.delayTime.value = echoR.delayTime.value = spb * .75; };
    retime();

    return {
      ctx,
      get on() { return on; },
      get beat() { return beatAt(ctx.currentTime - (ctx.outputLatency || ctx.baseLatency || 0)); },
      parts(fn) { parts = fn; },
      async play(beat) {
        await ctx.resume(); t0 = ctx.currentTime + .06 - beat * spb; horizon = beat - 1e-3; on = true;
        volume.gain.cancelScheduledValues(ctx.currentTime); volume.gain.setTargetAtTime(loud * .82, ctx.currentTime, .03);
        clearInterval(timer); timer = setInterval(pump, 25); pump();
      },
      pause() { on = false; clearInterval(timer); volume.gain.setTargetAtTime(0, ctx.currentTime, .02); mono.g.gain.cancelScheduledValues(ctx.currentTime); mono.g.gain.setTargetAtTime(0, ctx.currentTime, .02); setTimeout(() => { if (!on) ctx.suspend(); }, 160); },
      tempo(bpm) { const b = beatAt(ctx.currentTime); spb = 60 / bpm; t0 = ctx.currentTime - b * spb; retime(); },
      volume(v) { loud = v; if (on) volume.gain.setTargetAtTime(v * .82, ctx.currentTime, .03); },
      level(id, v) { ch[id].gain.setTargetAtTime(v, ctx.currentTime, .015); },
      // While someone talks the music steps back: quieter, and as if heard from the next room.
      talk(v) { talk.frequency.setTargetAtTime(v ? 1500 : 19000, ctx.currentTime, v ? .12 : .22); master.gain.setTargetAtTime(v ? .62 : .92, ctx.currentTime, .12); },
      back(v) { band.gain.setTargetAtTime(v, ctx.currentTime, .1); },
      hum(m, v) { if (v > 0) hum.f.setTargetAtTime(hz(m), ctx.currentTime, .012); hum.g.gain.setTargetAtTime(v * .55, ctx.currentTime, .03); },
      queue(from, to) { t0 = 0; horizon = from; const end = to; for (const p of parts()) for (const n of p.notes) for (let b = Math.ceil((from - n.b) / BEATS) * BEATS + n.b; b < end; b += BEATS) if (b >= p.from && b < p.to) VOICE[p.voice](n, b * spb, n.d * spb, ch[p.id]); volume.gain.value = .82; },
    };
  }

  H.audio = { create };
})(window.Helium = window.Helium || {});
