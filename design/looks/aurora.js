// Aurora: the song as one curtain of light over black water.
//
// The middle of the curtain is now. Light is born there and travels outward to both sides until it reaches the horizon,
// so what hangs in front of you is the last few seconds of music. Height is pitch: the drums burn along the hem,
// the arpeggio glitters near the top, and the melody is one bright line drawn across the cloth.
(function (H) {
  'use strict';
  const REACH = 4.6, TALL = 1.3, SIDE = 640, ROWS = 14, LONG = 6.0, NOTES = 420, KICKS = 6, LW = 1024, LH = 256, SONG_Y = '.62';

  // What the music has lit lately: across is how long ago, up is pitch.
  const NOTE_V = `#version 300 es
precision highp float;
layout(location=0) in vec2 aQ; layout(location=1) in vec4 aA; layout(location=2) in vec4 aB; layout(location=3) in vec4 aC; layout(location=4) in vec3 aD; out vec2 vP; flat out vec4 vA,vB,vC; flat out vec3 vD;
void main(){
  vD=aD; float from=max(0.,aA.x-aA.y-aC.y*4.), to=aA.x+.05; vP=vec2(mix(from,to,aQ.x),mix(aA.z-.02,aA.z+aA.w*5.2,aQ.y)); vA=aA; vB=aB; vC=aC;
  gl_Position=vec4(vP.x/${REACH.toFixed(2)}*2.-1.,vP.y/${TALL.toFixed(2)}*2.-1.,0.,1.);
}`;
  const NOTE_F = `#version 300 es
precision highp float; in vec2 vP; flat in vec4 vA,vB,vC; flat in vec3 vD; out vec4 o;
void main(){
  float t=vA.x-vP.x, held=min(t,vA.y), rise=1.-exp(-max(t,0.)/vC.x), body=mix(1.,exp(-held*2.4),vC.z)*(t>vA.y?exp(-(t-vA.y)/vC.y):1.);
  float y=vP.y-vA.z, tail=vA.w*(.55+.45*exp(-held*3.)), up=exp(-max(y,0.)/tail)*smoothstep(-.016,.010,y);
  float hem=exp(-y*y/1.6e-4)*.55;                                             // each ray is brightest where it begins
  float g=rise*body*(1.+vB.w*exp(-max(t,0.)*8.));
  vec3 c=mix(vB.rgb,vD,smoothstep(0.,2.6,max(y,0.)/tail)*vC.w);                 // and cools as it climbs
  o=vec4(c*(up+hem)*g,1.);
}`;
  // The melody lights the cloth above it. The line itself is drawn later, straight onto the cloth, so that it stays one clean stroke.
  const LINE_F = `#version 300 es
precision highp float; uniform sampler2D uPath; uniform vec4 uLine; uniform vec3 uCol; in vec2 vT; out vec4 o;
void main(){
  float a=vT.x*${REACH.toFixed(2)}; if(a>uLine.w) discard; vec4 p=texture(uPath,vec2(uLine.x-a/uLine.y,.25));
  float y=vT.y*${TALL.toFixed(2)}-(${SONG_Y}+p.r*uLine.z); o=vec4(uCol*(exp(-max(y,0.)/.24)*smoothstep(-.02,.02,y)*.20+exp(-y*y/1.6e-3)*.10)*p.g,1.);
}`;

  // The cloth. Each column of it stands on the water at one point and leans to another, and lets a little light through at every fold.
  const CLOTH_V = `#version 300 es
precision highp float;
layout(location=0) in vec2 aQ; layout(location=1) in vec3 aA; layout(location=2) in vec3 aB; layout(location=3) in vec3 aC; layout(location=4) in vec3 aD;
uniform mat4 uVP; uniform vec4 uAt; uniform float uFlip; centroid out vec4 vP; centroid out vec3 vN,vW;
void main(){
  float k=aQ.x, y=aQ.y*${TALL.toFixed(2)}, up=aQ.y*aQ.y*(1.4-.4*aQ.y);
  vec3 lo=mix(aA,aC,k), hi=mix(aB,aD,k); vec2 p=mix(lo.xy,hi.xy,up); float th=mix(lo.z,hi.z,up); vec2 n=vec2(sin(th),cos(th));
  p+=n*uAt.x+vec2(0.,uAt.y); float s=(float(gl_InstanceID)+k)/${SIDE.toFixed(1)}-1.;
  vP=vec4(s,y,s*${LONG.toFixed(1)},0.); vN=vec3(n.x,0.,n.y); vW=vec3(p.x,(y+uAt.z)*uFlip,p.y); gl_Position=uVP*vec4(vW,1.);
}`;
  const CLOTH_F = `#version 300 es
precision highp float; uniform sampler2D uLight,uRays,uPath; uniform vec3 uEye,uCool,uCol; uniform vec4 uLine; uniform vec4 uAt,uPart; uniform float uTime,uGain,uDelay,uSoft,uPulse,uHead; centroid in vec4 vP; centroid in vec3 vN,vW; out vec4 o;
void main(){
  float a=min(abs(vP.x),1.), y=clamp(vP.y,0.,${TALL.toFixed(2)}), m=vP.z;         // a fold seen edge-on can hand over values from outside the cloth
  vec3 V=normalize(uEye-vW); float c=abs(dot(normalize(vN),V)), fold=1./max(c,.17);
  // Fine rays stand in the cloth and wander along it, two sets at different speeds.
  float lean=y*.022, r1=texture(uRays,vec2(m*.55-uTime*.012+lean,.13+y*.05)).r, r2=texture(uRays,vec2(m*.42+uTime*.009+lean*1.3,.61+y*.04)).g;
  float tall=smoothstep(.02,.34,y), rays=mix(1.,(.02+2.6*r1*r1*r1+.6*r1)*(.60+.80*r2),.45+.50*tall), rough=smoothstep(0.,.03,a);
  vec2 at=vec2(a+uDelay+((r2-.5)*.016+(r1-.5)*.022)*rough,(y+((r1-.5)*.10+(r2-.5)*.02)*tall)/${TALL.toFixed(2)});
  vec3 L=textureLod(uLight,at,uSoft).rgb*.78+textureLod(uLight,at,uSoft+3.4).rgb*.30;
  vec3 c0=L*uGain*rays+uCool*exp(-y*3.4)*(.35+.9*r1)*smoothstep(-.005,.012,y);
  if(uCol.b>.004&&a*${REACH.toFixed(2)}<uLine.w){
    float k=uLine.x-a*${REACH.toFixed(2)}/uLine.y; vec4 p=texture(uPath,vec2(k,.25)); float e=(p.r-texture(uPath,vec2(k-.003,.25)).r)*uLine.z/(.003*uLine.y)*${(REACH / LONG).toFixed(3)};
    float d=abs(y-(${SONG_Y}+p.r*uLine.z))/sqrt(1.+e*e), px=fwidth(y)*.9, w=max(.0038,px); c0+=(uCol*2.4*p.g+vec3(1.,.95,.98)*1.5*p.a*uPart.z)*exp(-d*d/(w*w))*.0038/w+uCol*exp(-d/.018)*.26*p.g;
  }
  float h=(vP.x-uHead)*17.; c0+=vec3(1.,1.05,1.15)*uPulse*exp(-h*h)*(exp(-y/.045)*3.2+exp(-y/.24)*.26);
  float far=exp(-a*1.55)*(1.-smoothstep(.78,1.,a)), top=1.-smoothstep(.72,1.,y/${TALL.toFixed(2)});
  float part=smoothstep(uPart.x,uPart.x+uPart.y,abs(vW.x));                 // drawn aside to make room for words
  o=vec4(min(c0*fold*far*top*part,vec3(24.)),1.);
}`;

  // The reflection is only drawn where water can show it, plus a margin below the frame so nothing is cut off at the edge.
  // Water draws it out downward: a hair by the horizon, more and more toward your feet.
  const LOW = -.12, SPAN = .58;
  const DRAWN = `const float LOW=${LOW}, SPAN=${SPAN}; float drawn(vec2 q){ return (.0030+.074*smoothstep(0.,.44,-q.y/sqrt(1.+dot(q,q))))/SPAN; }`;
  // The first of two passes fills in between the steps of the second, so even a thin bright line melts instead of repeating.
  const DRAW_F = `#version 300 es
precision highp float; uniform sampler2D uDeep; uniform vec4 uRay; in vec2 vT; out vec4 o;
${DRAWN}
void main(){
  float e=.05*drawn((vec2(vT.x,LOW+vT.y*SPAN)*2.-1.)*uRay.xy+uRay.zw), l=log2(max(1.,e*float(textureSize(uDeep,0).y))); vec3 s=vec3(0.);
  for(int i=-4;i<5;i++) s+=textureLod(uDeep,vT+vec2(0.,float(i)*e),l).rgb*(5.-abs(float(i)));
  o=vec4(s/25.,1.);
}`;

  // Black water: the curtain upside down, broken by slow ripples and by a ring from every kick.
  const WATER_F = `#version 300 es
precision highp float; uniform sampler2D uSky,uDeep; uniform vec3 uEye,uR,uB; uniform vec4 uRay,uKick[${KICKS}]; uniform float uTime,uWet; in vec2 vT; out vec4 o;
${DRAWN}
void main(){
  vec3 c=textureLod(uSky,vT,0.).rgb; vec2 q=(vT*2.-1.)*uRay.xy+uRay.zw; vec3 d=normalize(uR*q.x+vec3(0.,q.y,0.)-uB);
  if(d.y<-.0012){
    float t=-uEye.y/d.y; vec3 W=uEye+d*t; float near=1./(1.+t*.55), g=0.; vec2 n=vec2(0.);
    n+=vec2(.55,.83)*cos(dot(W.xz,vec2(.55,.83))*9.+uTime*.9)*.30+vec2(-.7,.71)*cos(dot(W.xz,vec2(-.7,.71))*15.-uTime*1.2)*.22+vec2(.2,.98)*cos(dot(W.xz,vec2(.2,.98))*27.+uTime*1.7)*.16;
    n*=.018;
    for(int i=0;i<${KICKS};i++){ vec4 k=uKick[i]; if(k.y<1e-4) continue; vec2 e=W.xz-k.zw; float r=length(e)+1e-4, x=(r-k.x)/(.06+k.x*.05); n+=e/r*k.y*exp(-x*x)*cos(x*3.4); }
    float f=.03+.97*pow(1.-clamp(-d.y,0.,1.),5.), wide=drawn(q), l=log2(2.+.075*wide*float(textureSize(uDeep,0).y)), side=exp2(l)/float(textureSize(uDeep,0).x); vec3 s=vec3(0.); float w=0.;
    vec2 at=vec2(vT.x+n.x*.9*near,(vT.y+n.y*1.5*near-LOW)/SPAN);
    for(int i=0;i<9;i++){ float e=(float(i)-4.)/4., k=exp(-3.*e*e); s+=textureLod(uDeep,at+vec2((float(i&1)-.5)*side,e*wide),l).rgb*k; w+=k; }
    c+=s/w*f*uWet;
  }
  o=vec4(c,1.);
}`;

  const VOICE_V = `#version 300 es
precision highp float; layout(location=0) in vec2 aQ; uniform mat4 uVP; uniform vec4 uV; uniform float uFlip; uniform vec2 uPx; out vec2 vQ;
float w(float x){ return .5*sin(x*7.+uV.x*2.3)+.3*sin(x*12.-uV.x*3.7)+.2*sin(x*23.+uV.x*5.9); }
void main(){ float x=aQ.x*2.-1., e=1.-x*x; float y=.035+uV.y*w(x*1.3)*e*e; vec4 p=uVP*vec4(x*uV.z,y*uFlip,.02,1.), q=uVP*vec4(x*uV.z+.001,(.035+uV.y*w((x+.001/uV.z)*1.3)*e*e)*uFlip,.02,1.); vec2 t=normalize((q.xy/q.w-p.xy/p.w)*vec2(uPx.x,1.)); vQ=vec2(x,aQ.y*2.-1.); p.xy+=vec2(-t.y/uPx.x,t.x)*vQ.y*.030*uPx.y*p.w; gl_Position=p; }`;
  const VOICE_F = `#version 300 es
precision highp float; uniform vec4 uV; in vec2 vQ; out vec4 o;
void main(){ float d=abs(vQ.y), e=pow(max(0.,1.-vQ.x*vQ.x),1.5); o=vec4(vec3(.86,.92,1.05)*(exp(-d*d*160.)*2.2+exp(-d*7.)*.22)*e*uV.w,1.); }`;

  const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) { let v = 0; for (let k = 0; k < 4; k++) v += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = v; } return o; };

  // Where each kind of note begins on the cloth, how tall its rays are, and how it swells and fades.
  // y: height of the middle pitch. step: height of one semitone. tail: length of the ray, and `to`, the colour it cools to.
  // glow, flash: brightness while held, and when struck. rise, fall, decay: how fast it comes, goes and settles.
  const VIOLET = [.36, .10, 1.0], BLUE = [.05, .26, 1.0];
  const HANG = {
    kick:   { y: .000, step: 0,     tail: .075, rise: .012, fall: .10, decay: 1, glow: .26, flash: 4.2, turn: .8, to: [.62, .05, .70] },
    clap:   { y: .020, step: 0,     tail: .240, rise: .010, fall: .10, decay: 1, glow: .06, flash: 1.6, turn: .9, to: VIOLET },
    hat:    { y: .012, step: 0,     tail: .040, rise: .008, fall: .06, decay: 1, glow: .10, flash: .9,  turn: 0 },
    bass:   { y: .070, step: .0050, tail: .055, rise: .022, fall: .10, decay: .9, glow: .13, flash: 1.3, turn: .6, to: [.80, .06, .30] },
    chords: { y: .165, step: .0062, tail: .055, rise: .100, fall: .30, decay: .15, glow: .075, flash: .3, turn: 0 },
    piano:  { y: .300, step: .0105, tail: .230, rise: .018, fall: .18, decay: .9, glow: .10, flash: 1.9, turn: 1, to: BLUE },
    arp:    { y: .560, step: .0150, tail: .110, rise: .010, fall: .14, decay: 1, glow: .20, flash: 2.0, turn: .8, to: VIOLET },
    tamb:   { y: .800, step: 0,     tail: .080, rise: .008, fall: .09, decay: 1, glow: .09, flash: 1.2, turn: .8, to: BLUE },
  };

  function stage(canvas) {
    const g = H.gpu.open(canvas); if (!g) return null; const { gl } = g;
    const { springs, clamp, mix, smooth } = H.ear, { BEATS, LANES } = H.song, LANE = Object.fromEntries(LANES.map(l => [l.id, l]));
    const P = { note: g.program(NOTE_V, NOTE_F), line: g.program(H.gpu.QUAD, LINE_F), cloth: g.program(CLOTH_V, CLOTH_F), draw: g.program(H.gpu.QUAD, DRAW_F), water: g.program(H.gpu.QUAD, WATER_F), voice: g.program(VOICE_V, VOICE_F) };
    const calm = matchMedia('(prefers-reduced-motion: reduce)'), ease = springs(() => calm.matches);

    const quad = g.buffer(new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]));
    const attr = (i, n, stride, at, each) => { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, n, gl.FLOAT, false, stride, at); gl.vertexAttribDivisor(i, each); };
    const notes = new Float32Array(NOTES * 15), nb = gl.createBuffer(), noteVao = gl.createVertexArray();
    gl.bindVertexArray(noteVao); gl.bindBuffer(gl.ARRAY_BUFFER, quad); attr(0, 2, 0, 0, 0); gl.bindBuffer(gl.ARRAY_BUFFER, nb); gl.bufferData(gl.ARRAY_BUFFER, notes.byteLength, gl.DYNAMIC_DRAW); for (let i = 0; i < 4; i++) attr(1 + i, i < 3 ? 4 : 3, 60, i * 16, 1);

    // One strip of cloth is a column of quads; the path it follows is worked out every frame.
    const strip = []; for (let y = 0; y <= ROWS; y++) strip.push(0, Math.pow(y / ROWS, 1.25), 1, Math.pow(y / ROWS, 1.25));
    const way = new Float32Array((SIDE * 2 + 1) * 6), wb = gl.createBuffer(), clothVao = gl.createVertexArray();
    gl.bindVertexArray(clothVao); g.buffer(new Float32Array(strip)); attr(0, 2, 0, 0, 0); gl.bindBuffer(gl.ARRAY_BUFFER, wb); gl.bufferData(gl.ARRAY_BUFFER, way.byteLength, gl.DYNAMIC_DRAW); for (let i = 0; i < 4; i++) attr(1 + i, 3, 24, i * 12, 1);
    const wire = []; for (let i = 0; i <= 260; i++) wire.push(i / 260, 0, i / 260, 1); const voiceVao = gl.createVertexArray(); gl.bindVertexArray(voiceVao); g.buffer(new Float32Array(wire)); attr(0, 2, 0, 0, 0); gl.bindVertexArray(null);

    const light = g.target(LW, LH, { mips: true }), path = g.texture(H.stage.PATH, 2, { wrapS: gl.REPEAT });
    const rays = (() => {                                        // streaks: noise that hardly changes with height
      const W = 2048, R = 32, d = new Uint8Array(W * R * 4); let seed = 11; const r = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
      const make = sizes => sizes.map(([n, a]) => [n, a, Array.from({ length: R / 4 }, () => Float32Array.from({ length: n }, r))]), broad = make([[24, .5], [61, .3], [131, .2]]), fine = make([[97, .25], [211, .4], [467, .35]]);
      const at = (oct, x, y) => { let v = 0; const h = y / 4, h0 = Math.floor(h), hk = h - h0; for (const [n, a, t] of oct) { const p = x / W * n, i = Math.floor(p), k = p - i, s = k * k * (3 - 2 * k), A = t[h0 % (R / 4)], B = t[(h0 + 1) % (R / 4)]; v += a * mix(mix(A[i], A[(i + 1) % n], s), mix(B[i], B[(i + 1) % n], s), hk); } return clamp((v - .5) * 2.4 + .5, 0, 1) * 255; };
      for (let y = 0; y < R; y++) for (let x = 0; x < W; x++) { const i = (y * W + x) * 4; d[i] = at(broad, x, y); d[i + 1] = at(fine, x, y); }
      const t = g.texture(W, R, { mips: true, format: gl.RGBA8, wrapS: gl.REPEAT, wrapT: gl.REPEAT }); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, W, R, gl.RGBA, gl.UNSIGNED_BYTE, d); gl.generateMipmap(gl.TEXTURE_2D); return t;
    })();

    let W = 0, Hh = 0, soft, sky, deepSoft, deep, drawn, all, bloom, time = 0, cam = null; const touches = [];
    function resize(w, h) {
      w = Math.max(16, Math.round(w)); h = Math.max(16, Math.round(h)); if (w === W && h === Hh) return;
      if (sky) [soft, sky, deepSoft, deep, drawn, all, bloom].forEach(t => t.free());
      W = canvas.width = w; Hh = canvas.height = h; const a = w >> 1, b = Math.ceil(h * SPAN / 2);
      soft = g.smooth(w, h); sky = g.target(w, h); deepSoft = g.smooth(a, b); deep = g.target(a, b, { mips: true }); drawn = g.target(a, b, { mips: true }); all = g.target(w, h); bloom = g.chain(w, h);
    }

    // The path of the cloth is a direction that wanders, added up step by step. Cloth bends but never stretches.
    function walk(m) {
      const ds = LONG / SIDE, put = (i, x0, z0, a0, x1, z1, a1) => { const o = i * 6; way[o] = x0; way[o + 1] = z0; way[o + 2] = a0; way[o + 3] = x1; way[o + 4] = z1; way[o + 5] = a1; };
      for (const side of [-1, 1]) {
        let x0 = m.open, z0 = 0, x1 = m.open, z1 = 0; const ph = side < 0 ? 2.4 : 0;
        for (let i = 0; i <= SIDE; i++) {
          const s = i * ds, loose = smooth(0, .75, s) * m.loose, tilt = side * m.tilt * (1 - smooth(0, 1.1, s)), back = m.back * smooth(0, 2.2, s);
          let w = 1.18 * Math.sin(2.5 * s - .200 * m.t + ph + 1.3) + .72 * Math.sin(4.9 * s - .31 * m.t + ph * 1.7 + .4) + .26 * Math.sin(10.3 * s - .52 * m.t + ph * 2.3), v = .34 * Math.sin(3.4 * s - .27 * m.t + ph + 2.1) + .18 * Math.sin(7.9 * s - .43 * m.t + ph);
          for (const k of m.gusts) { const d = (s - k[2] - k[0] * 1.5) / .34; if (d * d < 9) w += k[1] * Math.exp(-d * d) * Math.sin(d * 3.1); }
          for (const k of m.kicks) { const d = (s - k[0] * 2.1 - .12) / .30; if (d * d < 9) w += k[1] * Math.exp(-d * d) * Math.sin(d * 3.1); }
          const a0 = back + w * loose + tilt, a1 = a0 + v * loose; put(side < 0 ? SIDE - i : SIDE + i, side * x0, z0, side * a0, side * x1, z1, side * a1);
          x0 += Math.cos(a0) * ds; z0 -= Math.sin(a0) * ds; x1 += Math.cos(a1) * ds; z1 -= Math.sin(a1) * ds;
        }
      }
      gl.bindBuffer(gl.ARRAY_BUFFER, wb); gl.bufferSubData(gl.ARRAY_BUFFER, 0, way);
    }

    // While the song is young its chords have the whole cloth to themselves. They step back as other tracks arrive.
    function gather(st) {
      let c = 0; const others = ['bass', 'piano', 'tamb', 'arp', 'lead'].reduce((s, id) => s + (st.tracks[id] ? st.tracks[id].presence : 0), 0), room = Math.pow(1 - Math.min(1, others / 5), 1.5);
      for (const id in st.tracks) {
        const tr = st.tracks[id], L = LANE[id]; if (!L || id === 'lead' || tr.presence < .004) continue; const on = tr.presence * tr.dim;
        for (const [list, old] of tr.old ? [[tr.old, 1], [tr.notes, 0]] : [[tr.notes, 0]]) for (const n of list) {
          const len = n.d * st.spb, k = HANG[n.k] || HANG[id], first = ((st.beat - n.b) % BEATS + BEATS) % BEATS;
          for (let rel = first; rel * st.spb < REACH + len + k.fall * 4 && c < NOTES; rel += BEATS) {
            const struck = st.beat - rel >= tr.birth - 1e-3; if (struck === !!old) continue;
            const wide = id === 'chords' ? 1 + 2.4 * room : 1, v = k.glow * n.v * on * (id === 'chords' ? 1 + .9 * room : 1), hi = k.to || L.rgb;
            notes.set([rel * st.spb, len, k.y + (k.step ? (n.m - L.mid) * k.step : 0), k.tail * wide * (.8 + .4 * n.v), ...L.rgb.map(x => x * v), k.flash, k.rise, k.fall, k.decay, k.turn, ...hi.map(x => x * v)], c++ * 15);
          }
        }
      }
      return c;
    }

    const shape = st => { const a = st.cw / st.ch; return { x: st.cw / 2, y: st.ch * (a < 1 ? .40 : .42) }; };

    function frame(st, S, dt, stagePath, row) {
      const motion = calm.matches ? 0 : S.motion === undefined ? 1 : S.motion, k = W / st.cw, a = st.cw / st.ch;
      const listen = ease('listen', S.phase === 'listen' ? 1 : 0, 3.4, dt), think = ease('think', S.phase === 'think' ? 1 : 0, 5, dt), hum = ease('hum', S.phase === 'hum' ? 1 : 0, 4, dt), level = ease('level', clamp(S.push || 0, 0, 1.2), 14, dt);
      time += dt * motion;
      const lead = st.tracks.lead, ld = lead ? lead.presence * lead.dim : 0, drums = st.tracks.drums, dr = drums ? drums.presence * drums.dim * st.live : 0, kicks = [];
      if (drums) for (const n of drums.notes) if (n.k === 'kick') { const rel = ((st.beat - n.b) % BEATS + BEATS) % BEATS, age = rel * st.spb; if (age < 3 && st.beat - rel >= drums.birth - 1e-3) kicks.push([age, dr]); }
      kicks.sort((p, q) => p[0] - q[0]);
      const count = gather(st), any = clamp(Object.keys(st.tracks).reduce((s, id) => s + st.tracks[id].presence * st.tracks[id].dim, 0), 0, 1);
      const open = .92 * listen * Math.min(1, a / 1.5);
      for (let i = touches.length - 1; i >= 0; i--) { touches[i].age += dt; if (touches[i].age > 3) touches.splice(i, 1); }
      walk({ t: time, open, gusts: touches.map(t => [t.age, .75 * motion * smooth(0, .16, t.age) * Math.exp(-t.age * 1.3), Math.abs(t.x) * 1.1]), loose: mix(1, 1.15, listen), back: mix(.62, .80, listen), tilt: (1 - listen) * (.40 * Math.sin(time * .23 + .6) + .16 * Math.sin(time * .41)), kicks: kicks.slice(0, KICKS).map(([age, v]) => [age, .34 * v * motion * smooth(0, .12, age) * Math.exp(-age * .9)]) });

      // Light
      g.into(light, true); g.add(true); P.note.set({}); gl.bindVertexArray(noteVao); gl.bindBuffer(gl.ARRAY_BUFFER, nb); gl.bufferSubData(gl.ARRAY_BUFFER, 0, notes, 0, count * 15); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, count);
      const raw = lead && lead.raw ? 1 - lead.snap : 0, ink = LANE.lead.rgb.map((v, i) => mix(v, [.80, .84, .95][i], raw) * ld), song = [st.beat / BEATS, BEATS * st.spb, .034 / row, lead ? Math.max(0, (st.beat - lead.birth) * st.spb) : 0];
      if (ld > .003) {
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, path); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, H.stage.PATH, 2, gl.RGBA, gl.FLOAT, H.ear.stroke(stagePath));
        g.fill(P.line, light, { uPath: path, uLine: song, uCol: ink });
      }
      g.add(false); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, light.t); gl.generateMipmap(gl.TEXTURE_2D);

      // Camera: low over the water and level, so the curtain hangs straight. The lens is shifted up rather than tilted.
      const yaw = (st.yaw + 14 * Math.PI / 180) * .6, far = ease('far', mix(2.05, 2.2, listen), 3, dt), high = clamp(.21 + (st.pitch * 180 / Math.PI - 22) * .006 * (1 - listen), .05, .6), fov = .50, up = .25;
      const cy = Math.cos(yaw), sy = Math.sin(yaw), eye = [sy * far, high, cy * far], R = [cy, 0, -sy], B = [sy, 0, cy], n = .05, zf = 40;
      const vp = mul([1 / (fov * a), 0, 0, 0, 0, 1 / fov, 0, 0, 0, up, (zf + n) / (n - zf), -1, 0, 0, 2 * zf * n / (n - zf), 0], [R[0], 0, B[0], 0, 0, 1, 0, 0, R[2], 0, B[2], 0, 0, -high, -far, 1]);
      const under = vp.slice(); for (let i = 0; i < 16; i += 4) under[i + 1] = vp[i + 1] / SPAN + vp[i + 3] * ((1 - 2 * LOW) / SPAN - 1);
      cam = { eye, R, B, a, fov, up };

      const cool = [.05, .10, .24].map(v => v * mix(.62, .30, any)), pulse = think * 1.2, head = (S.head || 0) * 2.6 - 1.3;
      const base = { uEye: eye, uLight: light, uRays: rays, uTime: time, uCool: cool, uPart: [open - .001, .001 + .20 * Math.min(1, listen * 5), ld, 0], uHead: head };
      const cloth = (to, flip, uVP, tall) => {
        g.into(to, true); g.add(true); gl.bindVertexArray(clothVao); const sheet = v => { P.cloth.set(Object.assign({ uVP, uFlip: flip, uPath: path, uLine: song, uCol: ink.map(v => v / 3) }, base, v)); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, (ROWS + 1) * 2, SIDE * 2); };
        const dim = mix(1, .55, listen);
        for (const d of [-1, 0, 1]) sheet({ uAt: [d * .0034, -.10, .012, 0], uGain: .26 * dim * (d ? .8 : 1.1), uDelay: 0, uSoft: d ? .8 : 0, uPulse: pulse / 3 });
        sheet({ uCol: [0, 0, 0], uAt: [.05, -1.15, .02, 0], uGain: .17 * dim, uDelay: .22, uSoft: 2.6, uPulse: 0 });
        if (listen > .01) { gl.bindVertexArray(voiceVao); P.voice.set({ uVP, uV: [time * 1.2, .012 + .085 * level, Math.min(1.05, .62 * a), listen * (.55 + .7 * level)], uFlip: flip, uPx: [a * tall, tall] }); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 522); }
      };
      const lens = [fov * a, fov, 0, up * fov], mips = t => { gl.bindTexture(gl.TEXTURE_2D, t.t); gl.generateMipmap(gl.TEXTURE_2D); };
      cloth(soft, 1, vp, 1); soft.resolve(sky); cloth(deepSoft, -1, under, 1 / SPAN); deepSoft.resolve(deep); g.add(false); mips(deep); g.fill(P.draw, drawn, { uDeep: deep, uRay: lens }); mips(drawn);

      const rings = new Float32Array(KICKS * 4); let r = 0;
      for (const t of touches) if (r < 2) rings.set([t.age * .62, .10 * smooth(0, .08, t.age) * Math.exp(-t.age * 1.3), t.x, t.z], r++ * 4);
      for (const [age, v] of kicks) if (r < KICKS) rings.set([.05 + age * .66, .055 * v * motion * smooth(0, .08, age) * Math.exp(-age * 1.15), 0, .02], r++ * 4);
      g.fill(P.water, all, { uSky: sky, uDeep: drawn, uEye: eye, uR: R, uB: B, uRay: lens, uKick: rings, uTime: time, uWet: 1.0 });
      g.show(all, bloom.run(all, .84), { bloom: .055, bleach: .25, exposure: st.exposure * 1.12, feather: st.feather, time });
      gl.bindVertexArray(null);
    }
    return { frame, ready: g.ready, resize, get size() { return [W, Hh]; }, words: shape,
      // A touch lands on the water, or blows through the cloth above it.
      touch(x, y, st) {
        if (!cam) return; const { eye, R, B, a, fov, up } = cam, qx = (x / st.cw * 2 - 1) * fov * a, qy = (1 - y / st.ch * 2 + up) * fov, d = [R[0] * qx - B[0], qy, R[2] * qx - B[2]], t = qy < -.06 ? -eye[1] / qy : (eye[2] + .1) / -d[2];
        touches.push({ age: 0, x: eye[0] + d[0] * t, z: qy < -.06 ? eye[2] + d[2] * t : -.1 }); if (touches.length > 4) touches.shift();
      },
    };
  }

  H.aurora = { stage };
})(window.Helium = window.Helium || {});
