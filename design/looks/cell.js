// Cell: the song as a body that divides.
// Every chord arrives as one drop of light and splits into its notes, a cell for each. Channels run in from the edges, the piano turns
// the cells and so joins the channels in new ways, and just before the next chord everything heals and flows back together.
// Where the cells settle says which chord it is. Every note of the scale has its own colour, so a note that stays keeps its colour.
(function (H) {
  'use strict';
  const DOTS = 6, ECHOES = 5, BEADS = 8, FW = 1120, FH = 840;

  const BODY = `
uniform vec4 uCell[4]; uniform vec3 uJoin; uniform float uHole;
float smin(float a,float b,float k){ if(k<1e-3) return min(a,b); float h=max(k-abs(a-b),0.)/k; return min(a,b)-h*h*k*.25; }
float body(vec2 p){ vec4 d; for(int i=0;i<4;i++) d[i]=length(p-uCell[i].xy)-uCell[i].z; return smin(smin(d.x,d.y,uJoin.x),smin(d.z,d.w,uJoin.y),uJoin.z); }`;

  // The flat drawing: how far every point is from the edge of the glass, how far from the middle of a channel,
  // how far its cell has come forward and how brightly it was struck.
  const FIELD = `#version 300 es
precision highp float;
uniform vec2 uBox,uSquash; uniform vec4 uCut[4],uDrop; uniform vec3 uVoice; uniform float uSlot; in vec2 vT; out vec4 o;
${BODY}
// One straight channel from edge to edge and two bent ones that meet it there. lo to hi is the part that is open.
float cut(vec2 q,float lo,float hi){
  if(hi-lo<.004) return 9.;
  float s=length(vec2(q.x-clamp(q.x,mix(-1.1,1.1,lo),mix(-1.1,1.1,hi)),q.y));
  vec2 v=vec2(q.x,abs(q.y))-1.; float t=clamp(atan(-v.y,-v.x),mix(-.1,1.67,lo),mix(-.1,1.67,hi)); return min(s,length(v+vec2(cos(t),sin(t))));
}
void main(){
  vec2 p=(vT*2.-1.)*uBox; float a=atan(p.y,p.x);
  p*=uSquash*(1.+uVoice.x*(.5*sin(a*3.+uVoice.y)+.3*sin(a*5.-uVoice.y*1.7)+.2*sin(a*8.+uVoice.y*2.9))+uVoice.z*sin(a*2.+uVoice.y*.31)*.5);
  vec4 d; float wire=9., sum=1e-9; vec2 up=vec2(0.);
  for(int i=0;i<4;i++){
    float r=uCell[i].z, c=cos(uCell[i].w), s=sin(uCell[i].w), e=length(p-uCell[i].xy)-r; vec2 q=(p-uCell[i].xy)/r; q=vec2(c*q.x+s*q.y,c*q.y-s*q.x);
    float w=exp(-e*36.), k=cut(q,uCut[i].x,uCut[i].y)*r; d[i]=-smin(-e,k-uSlot*r*min(1.,(uCut[i].y-uCut[i].x)*5.),.05); up+=uCut[i].zw*w; sum+=w; if(e<.03) wire=min(wire,k);
  }
  float hole=uHole-length(p), piece=max(smin(smin(d.x,d.y,uJoin.x),smin(d.z,d.w,uJoin.y),uJoin.z),hole);
  if(uDrop.z>.004) piece=smin(piece,length(p-uDrop.xy)-uDrop.z,uDrop.w);
  o=vec4(piece,wire,up/sum);
}`;

  const GLASS = `#version 300 es
precision highp float;
uniform sampler2D uF,uPath; uniform vec2 uBox,uMid; uniform float uUnit,uFar,uDeep,uRound,uWall,uTop; uniform mat3 uPose; uniform vec3 uEye;
uniform vec4 uTone[4],uCore[4],uEcho[${ECHOES}],uBead[${BEADS}],uGlow,uHalo,uLine,uLamp; uniform vec4 uDot[${DOTS}]; uniform vec3 uInk,uWire; uniform vec2 uMix; in vec2 vT; out vec4 o;
${BODY}
vec3 tones(vec2 q){ vec3 f=vec3(0.); float s=1e-9; for(int i=0;i<4;i++){ vec2 v=q-uCore[i].xy; float w=uTone[i].w*pow(dot(v,v)+uMix.x,-uMix.y); f+=uTone[i].rgb*w; s+=w; } return f/s; }
// Behind the glass: the glow of the bass, the outline running outward on every kick, and the melody.
vec3 behind(vec2 q,vec2 at,float px){
  float d=max(body(q),uHole-length(q)), l=max(body(at),uHole-length(at)); vec3 t=tones(q), c=tones(at)*(uHalo.x*exp(-max(l,0.)/.13)+uHalo.y*exp(-max(l,0.)/.70))*smoothstep(-.05,.02,l);
  for(int i=0;i<${ECHOES};i++){ if(uEcho[i].z<.002) continue; float w=max(uEcho[i].y,px), x=(d-uEcho[i].x)/w; c+=mix(t,vec3(.55,.60,.80),.35)*uEcho[i].z*exp(-x*x)*uEcho[i].y/w*step(uHole,length(q)); }
  if(uLine.w>.003){
    float k=uLine.x+(q.x-uLine.y)/12., e=.0035; vec4 a=texture(uPath,vec2(k,.25)), n=texture(uPath,vec2(uLine.x-.002,.25)); float up=(texture(uPath,vec2(k+e,.25)).r-texture(uPath,vec2(k-e,.25)).r)*uLine.z/(2.*e*12.); up=clamp(up,-3.5,3.5);
    float h=abs(q.y-a.r*uLine.z), y=h/sqrt(1.+up*up), w=max(.017,px), past=smoothstep(uLine.y+.25,uLine.y-.05,q.x);  vec2 b=vec2(q.x-uLine.y,q.y-a.r*uLine.z);
    c+=((uInk*a.g*(.35+1.5*past)+vec3(1.,.97,.95)*a.a*1.6*step(q.x,uLine.y))*(exp(-y*y/(w*w))*.017/w)+(uInk*.4+.6)*mix(a.a,n.a,step(uLine.y,q.x))*.10*exp(-(q.x>uLine.y?length(b):h/sqrt(1.+min(up*up,1.5)))/.09)+mix(uInk,vec3(1.),.7)*a.b*exp(-dot(b,b)/.0032)*2.2)*uLine.w*smoothstep(5.8,4.0,abs(q.x));
  }
  return c;
}
// The studio the glass stands in: one wide soft light overhead, one narrow one to the side.
float soft(vec3 d,vec3 at,vec3 sx,vec3 sy,vec2 size,vec2 edge){ float z=dot(d,at); if(z<.02) return 0.; vec2 e=(abs(vec2(dot(d,sx),dot(d,sy)))/z-size)/edge, m=1./(1.+exp(clamp(e,-12.,12.)*3.)); return m.x*m.y; }
vec3 room(vec3 d,float fine){
  return vec3(1.,1.02,1.08)*(7.*soft(d,vec3(0.,.848,.530),vec3(1.,0.,0.),vec3(0.,-.530,.848),vec2(1.7,.09),vec2(.5,max(.035,fine)))+.16*smoothstep(-.1,.75,d.y)*smoothstep(1.1,.5,d.y))
    +vec3(.75,.85,1.1)*1.3*soft(d,vec3(-.891,.12,.438),vec3(.441,0.,.897),vec3(0.,1.,0.),vec2(.05,.9),vec2(.16,.5));
}
float solid(vec3 p){ vec4 f=texture(uF,p.xy/uBox*.5+.5); vec2 w=vec2(f.r,abs(p.z-f.b)-uDeep)+uRound; return min(max(w.x,w.y),0.)+length(max(w,0.))-uRound; }
vec3 glass(vec3 p,vec3 rd,float px){
  vec2 uv=p.xy/uBox*.5+.5, h=1.3/vec2(${FW}.,${FH}.); vec4 f=texture(uF,uv);
  vec2 g=vec2(texture(uF,uv+vec2(h.x,0.)).r-texture(uF,uv-vec2(h.x,0.)).r,texture(uF,uv+vec2(0.,h.y)).r-texture(uF,uv-vec2(0.,h.y)).r)/(4.*h*uBox); g/=max(length(g),.4);
  float z=p.z-f.b; vec2 w=max(vec2(f.r,abs(z)-uDeep)+uRound,vec2(0.)), dome=vec2(0.); float s=1e-9;
  for(int i=0;i<4;i++){ vec2 v=p.xy-uCell[i].xy; float k=pow(dot(v,v)+uMix.x,-uMix.y); dome+=v/uCell[i].z*k; s+=k; }
  vec3 n=normalize(vec3(g*w.x+dome/s*uRound*.13*step(uHole,0.),(z<0.?-1.:1.)*w.y+1e-4)), t=tones(p.xy);
  float nv=max(-dot(n,rd),0.), fr=.04+.96*pow(1.-nv,5.); vec3 c=room(uPose*reflect(rd,n),1.3*px/uRound)*min(.6,fr*1.5);
  // Inside, every note burns as a small lamp, and the glass around it glows with its colour.
  vec3 T=refract(rd,n,1./1.44); float run=T.z<-.05?min((-uDeep-z)/T.z,1.6):1.6; vec3 m=vec3(p.xy,z), inner=tones((m+T*run*.6).xy)*uGlow.x*(1.-exp(-run*4.));
  for(int i=0;i<4;i++){ vec3 v=vec3(uCore[i].xy,0.)-m; v-=T*clamp(dot(v,T),0.,run); float q=dot(v,v); inner+=uTone[i].w*uCore[i].z*(uTone[i].rgb*exp(-q/uCore[i].w)+mix(uTone[i].rgb,vec3(1.),.55)*.24*exp(-q*5./uCore[i].w)); }
  float rim=exp(min(f.r,0.)/.045);
  inner*=1.+f.a*1.1; inner+=uWire*exp(-max(f.g,0.)/.10)*.55; c+=mix(t,vec3(1.),.12)*rim*uGlow.y+mix(t,vec3(1.),.3)*f.a*.10;                     // light that cannot leave through the faces leaves at the edges
  for(int i=0;i<${BEADS};i++){ if(uBead[i].z<.002) continue; vec3 v=vec3(uBead[i].xy,.05)-p; float q=dot(v,v); inner+=mix(t,vec3(1.),.45)*uBead[i].z*.030/(q+.012)*exp(-q*5.); }
  { vec3 v=vec3(uLamp.xy,.1)-p; float q=dot(v,v); inner+=vec3(1.,1.02,1.1)*uLamp.z*.10/(q+.03)*exp(-q*uLamp.w); }
  // What is behind shows through, bent by the edges, each colour a little differently.
  vec3 far=vec3(0.); for(int i=0;i<3;i++){ vec3 r=refract(rd,n,1./(1.36+.07*float(i))); if(r.z>-.08) continue; vec3 e=m+r*min((-uDeep-z)/r.z,1.6), k=normalize(mix(r,rd,.45)); far[i]=behind(e.xy-k.xy/k.z*(uWall-uDeep),p.xy,px)[i]; }
  return c+(1.-fr)*(inner+far*mix(vec3(1.),t,.35)*uGlow.w);
}
void main(){
  float px=1./uUnit; vec3 rd=normalize(vec3((gl_FragCoord.xy-uMid)*px,-uFar))*uPose, ro=uEye; float t=(uTop-ro.z)/rd.z, end=(-uDeep-ro.z)/rd.z;
  vec3 c=vec3(0.), back=behind((ro+rd*(-uWall-ro.z)/rd.z).xy,(ro+rd*(-ro.z)/rd.z).xy,px), a=ro+rd*t, b=ro+rd*end; bool hit=false; float last=1e3, tl=t, edge=0., te=0.;
  if(all(lessThan(min(abs(a.xy),abs(b.xy)),uBox))){
    for(int i=0;i<44;i++){ float d=solid(ro+rd*t); if(d<.0009){ hit=true; break; }
      if(d>last){ float k=1.-last/(1.25*px); if(k>edge){ edge=k; te=tl; } }                       // the ray only just missed an edge: remember it, to draw that edge smoothly
      last=d; tl=t; t+=max(d*.9,.0015); if(t>end) break; }
    if(!hit){ float k=1.-last/(1.25*px); if(k>edge){ edge=k; te=tl; } }
  }
  vec3 p=ro+rd*t; c=hit?glass(p,rd,px):back;
  // In the open: the neon in the channels, the beads that run along it, and the dots in the gaps.
  if(!hit||p.z<0.){
    vec2 q=(ro+rd*(-ro.z)/rd.z).xy; vec3 t=tones(q); float w=max(.013,px), k=texture(uF,clamp(q/uBox*.5+.5,0.,1.)).g;
    c+=uWire*(exp(-k*k/(w*w))*.013/w*1.5+.16*exp(-k/.05));
    for(int i=0;i<${BEADS};i++){ if(uBead[i].z<.002) continue; vec2 v=q-uBead[i].xy; float e=dot(v,v); c+=(mix(t,vec3(1.),.75)*exp(-e/.0019)*3.2+t*exp(-e/.014)*.45)*uBead[i].z; }
    for(int i=0;i<${DOTS};i++){ if(uDot[i].z<.004) continue; float e=length(q-uDot[i].xy)-uDot[i].z; c+=mix(t,vec3(.9,.95,1.1),.6)*(smoothstep(px*.7,-px*.7,e)+.10*exp(-max(e,0.)/.08))*uDot[i].w; }
  }
  if(edge>0.) c=mix(c,glass(ro+rd*te,rd,px),smoothstep(0.,1.,edge));
  o=vec4(c,1.);
}`;

  // Colours go round the circle of fifths, so notes that belong together sit next to each other.
  const FIFTHS = [[1, .13, .09], [1, .05, .36], [.46, .06, 1], [.045, .15, 1], [.0, .42, 1], [.0, .72, .56], [.05, .80, .20], [.40, .80, .04], [.88, .70, .02], [1, .62, .03], [1, .50, .04], [1, .40, .045]];
  const hue = m => FIFTHS[(m * 7) % 12];

  // Where the cells of a chord settle, in cell radii. `half` is the first division, `at` the second.
  const R = 1.32, PLANS = {
    one: { at: [[0, 0]], half: [[0, 0]], of: [0], size: 1.45 },
    pair: { at: [[-1, 0], [1, 0]], half: [[-1, 0], [1, 0]], of: [0, 1], size: 1.40 },
    row: { at: [[-2, 0], [0, 0], [2, 0]], half: [[-.99, 0], [1.33, 0]], of: [0, 0, 1], size: 1.14 },
    corner: { at: [[-1, 1], [-1, -1], [1, -1]], half: [[-R, 0], [1, 0]], of: [0, 0, 1], size: 1.14 },
    square: { at: [[-1, 1], [-1, -1], [1, 1], [1, -1]], half: [[-R, 0], [R, 0]], of: [0, 0, 1, 1], size: 1 },
    step: { at: [[-2, -1], [0, -1], [0, 1], [2, 1]], half: [[-R * .707, -R * .707], [R * .707, R * .707]], of: [0, 0, 1, 1], size: 1 },
    fall: { at: [[-2, 1], [0, 1], [0, -1], [2, -1]], half: [[-R * .707, R * .707], [R * .707, -R * .707]], of: [0, 0, 1, 1], size: 1 },
    ell: { at: [[-2, 1], [-2, -1], [0, -1], [2, -1]], half: [[-R, 0], [R, 0]], of: [0, 0, 1, 1], size: 1 },
  };
  function plan(c) {
    const n = Math.min(4, c.voices), minor = c.third === 3;
    if (n < 3) return PLANS[n < 2 ? 'one' : 'pair']; if (n === 3) return PLANS[minor ? 'corner' : 'row'];
    return PLANS[c.third === 5 ? 'ell' : minor ? (c.seventh === 11 ? 'fall' : 'square') : c.seventh === 11 ? 'step' : 'ell'];
  }
  // The gaps between cells, where the small dots live: every place that touches two cells or more.
  const gaps = new Map();
  function between(p) {
    if (gaps.has(p)) return gaps.get(p); const seen = {};
    for (const [x, y] of p.at) for (const [i, j] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) { const k = (x + i) + ',' + (y + j); seen[k] = (seen[k] || 0) + 1; }
    const list = Object.keys(seen).filter(k => seen[k] > 1).map(k => k.split(',').map(Number)).slice(0, DOTS); gaps.set(p, list); return list;
  }

  function stage(canvas) {
    const g = H.gpu.open(canvas); if (!g) return null; const { gl } = g;
    const { hear, harmony, land, springs, stroke, clamp, mix, smooth } = H.ear, { BEATS } = H.song, TAU = Math.PI * 2;
    const P = { field: g.program(H.gpu.QUAD, FIELD), glass: g.program(H.gpu.QUAD, GLASS) };
    const calm = matchMedia('(prefers-reduced-motion: reduce)'), ease = springs(() => calm.matches), path = g.texture(H.stage.PATH, 2, { wrapS: gl.REPEAT }), field = g.target(FW, FH), taps = [];
    let W = 0, Hh = 0, scene, bloom, time = 0, key = '', tune = null, turned = [], pose = null, voices = [], coming = [];
    function resize(w, h) {
      w = Math.max(16, Math.round(w)); h = Math.max(16, Math.round(h)); if (w === W && h === Hh) return;
      if (scene) [scene, bloom].forEach(t => t.free()); W = canvas.width = w; Hh = canvas.height = h; scene = g.target(w, h); bloom = g.chain(w, h);
    }
    const shape = st => { const tall = st.cw < st.ch * .9; return { unit: tall ? Math.min(st.cw * .205, st.ch * .125) : Math.min(st.ch * .165, st.cw * .132), listen: st.ch * Math.min(.36, .43 * st.cw / st.ch), x: st.cw / 2, y: st.ch * (st.cw < st.ch ? .45 : .47), tall }; };
    const pack = (n, list) => { const o = new Float32Array(n * 4); list.slice(0, n).forEach((v, i) => o.set(v, i * 4)); return o; };

    // Which notes the cells are. A note that was in the last chord keeps its cell, and so its colour.
    function cast(c, last) { const fresh = c.pitch.map(m => m % 12).filter((m, i, a) => a.indexOf(m) === i).slice(0, 4), out = new Array(fresh.length).fill(null); fresh.forEach(m => { const i = last.indexOf(m); if (i >= 0 && i < out.length) out[i] = m; }); fresh.forEach(m => { if (!out.includes(m)) out[out.indexOf(null)] = m; }); return out; }
    // What turns the cells while this chord lasts: the piano if it plays, then the claps, then the chord's own pulse.
    function score(st, h) {
      const t = st.tracks, here = id => t[id] && t[id].presence * t[id].dim > .3, inside = b => (b - h.now.b + BEATS) % BEATS, once = l => [...new Set(l)].sort((a, b) => a - b);
      const from = here('piano') ? t.piano.notes : here('drums') ? t.drums.notes.filter(n => n.k === 'clap') : null;
      return once(from ? from.map(n => inside(n.b)) : [2, 4, 6].filter(b => b < h.now.d)).filter(b => b > 1.2 && b < h.now.d - .6);
    }

    function frame(st, S, dt, stagePath, row) {
      if (!W) return; const now = hear(st), motion = calm.matches ? 0 : S.motion === undefined ? 1 : S.motion, move = Math.min(1, motion), k = W / st.cw, size = shape(st), live = st.live, unit = size.unit, spb = st.spb; time += dt * motion;
      const phase = S.phase, listen = ease('listen', phase === 'listen' ? 1 : 0, 4.4, dt), think = ease('think', phase === 'think' ? 1 : 0, 5, dt), level = ease('level', clamp(S.push || 0, 0, 1.2), 18, dt), any = clamp(Object.values(now).reduce((a, t) => a + t.on, 0), 0, 1);
      const open = ease('open', phase === 'listen' ? 1 : phase === 'think' ? .80 : 0, 4.6, dt, .86), hollow = clamp(open * 1.5, 0, 1);

      // The life of a chord: divide on the downbeat, open the channels, turn, heal, flow together.
      const h = harmony(st), on = smooth(0, .6, now.chords.on) * (1 - smooth(0, .5, open)), secs = h ? h.age * spb : 9, left = h ? h.left : 9, form = h ? plan(h.now) : PLANS.one, n = form.at.length, id = h ? h.now.i + ':' + Math.floor((st.beat - h.age + .01) / BEATS) : '';
      if (h && id !== key) { key = id; tune = score(st, h); turned = [0, 0, 0, 0]; voices = cast(h.now, voices); coming = cast(h.next, voices); }
      const still = (v, rest) => mix(rest, v, move), g1 = smooth(.40, 0, left), g2 = smooth(.70, .24, left);
      const p1 = still(land(secs + .02, 11.5, .52) * (1 - g1), 1) * on, p2 = still(land(secs - .21, 11.5, .52) * (1 - g2), 1) * on, q1 = still(land(secs + .10, 13, .62) * (1 - g1), 1) * on;
      const drums = now.drums, kicks = drums.hits.filter(v => v.k === 'kick'), beatOf = v => drums.on * live * v, kick = kicks.reduce((a, v) => a + Math.exp(-v.age * 7.5) * smooth(0, .03, v.age), 0) * beatOf(1), clap = drums.hits.filter(v => v.k === 'clap').reduce((a, v) => a + Math.exp(-v.age * 6.5) * smooth(0, .02, v.age), 0) * beatOf(1);
      const chord = ease('chord', now.chords.on * Math.min(1, now.chords.env / 2.2), 9, dt), bass = now.bass, low = ease('low', bass.on * Math.min(1, bass.env), 12, dt), jelly = bass.hits.reduce((a, v) => a + v.v * Math.exp(-v.age * 5.5) * Math.sin(v.age * 19), 0) * bass.on * live * motion;

      const first = R * (n === 2 ? .76 : 1), whole = mix(1.35, 1.72, on) * (1 + .012 * Math.sin(time * 1.1) * (1 - on)), pulse = (1 + .035 * kick * motion) * (1 + .03 * level * listen), big = mix(1, form.size, smooth(0, 1, p1)), rl = size.listen / unit, thin = mix(.115, .15, think);
      const strikes = [0, 0, 0, 0], jump = [0, 0, 0, 0], angle = [0, 0, 0, 0], order = [0, 3, 1, 2].filter(i => i < n);
      if (h && tune) tune.forEach((b, i) => { const age = (h.age - b) * spb; if (age < 0) return; const j = order[i % n], e = Math.exp(-age * 4.2) * smooth(0, .03, age); angle[j] += (i % 2 ? -1 : 1) * Math.PI / 2 * still(land(age, 13, .55), 1); strikes[j] += e; });
      const piano = now.piano, hit = piano.hits.reduce((a, v) => Math.max(a, v.v * Math.exp(-v.age * 5)), 0) * piano.on * live;
      for (let i = taps.length - 1; i >= 0; i--) { const v = taps[i]; v.age += dt; if (v.age > 3 || (v.cell !== null && v.key !== key)) { if (v.age > 3) { taps.splice(i, 1); continue; } v.cell = null; } if (v.cell !== null) { jump[v.cell] += Math.exp(-v.age * 5) * smooth(0, .04, v.age); } }
      turned.forEach((v, i) => { angle[i] += taps.filter(v2 => v2.cell === i && v2.key === key).reduce((a, v2) => a + Math.PI / 2 * still(land(v2.age, 13, .55), 1), v); });

      const cells = [], tones = [], cores = [], cuts = [], base = i => [1, 0, 3, 2][i] * Math.PI / 2, fresh = smooth(0, .22, secs), rest = [2, 9, 4, 9], pool = mix(.62, 1, on);
      for (let i = 0; i < 4; i++) {
        const j = Math.min(i, n - 1), at = form.at[j], half = form.half[form.of[j]], two = n > 2 && form.of.filter(v => v === form.of[j]).length > 1, flip = v => size.tall && Math.abs(form.at[0][0]) > 1.5 ? [v[1], -v[0]] : v, A = flip(at), B = flip(half);
        const r2 = n < 3 ? 1 : two ? R : 1, place = (a, b) => [0, 1].map(d => mix(B[d] * a, A[d], n < 3 ? 1 * a : b) * mix(1, form.size, clamp(a, 0, 1))), c = n < 3 ? [A[0] * p1 * form.size, A[1] * p1 * form.size] : place(p1, p2), q = n < 3 ? [A[0] * q1 * form.size, A[1] * q1 * form.size] : place(q1, still(land(secs + .08, 12, .62) * (1 - g1), 1) * on);
        const small = n < 3 ? mix(whole, form.size, clamp(p1, 0, 1)) : mix(mix(whole, r2 * form.size, clamp(p1, 0, 1)), form.size, clamp(p2, 0, 1)), radius = mix(small, rl + thin, open) * pulse;
        const spin = time * .55 + i * TAU / 4 + 1.1, orbit = mix(.72, rl, hollow), loose = 1 - clamp(q1, 0, 1);
        const wait = j * .07, hi = still(smooth(0, 1, (secs - .34 - wait) / .44), 1), lo = still(smooth(0, 1, (1.34 - left - j * .10) / .74), 0);
        cells.push([c[0] * pulse, c[1] * pulse, radius, base(j) + angle[j]]);
        const tint = list => list.length ? hue(list[Math.min(i, list.length - 1)]) : hue(rest[i]), a0 = tint(voices), b0 = tint(coming), turn = smooth(.55, .05, left), pure = ease('pure', h ? 1 : 0, 6, dt), tone = a0.map((v, d) => mix(hue(rest[i])[d], mix(v, b0[d], turn), pure));
        tones.push([...tone, i < n || n === 1 ? 1 : 0]);
        const note = .22 + .30 * any * mix(.5, 1, live) + .75 * chord + strikes[j] * .7 * on + .6 * level * listen;
        cores.push([q[0] + Math.cos(spin) * orbit * loose, q[1] + Math.sin(spin) * orbit * loose, note * mix(1, .8, hollow), mix(.34, .30, loose) * (1 + .3 * chord) * mix(1, 1.6, hollow)]);
        cuts.push([lo, Math.max(lo, hi * smooth(.75, 1, on)), (.10 * strikes[j] + .16 * jump[j]) * on * motion, clamp(strikes[j] * Math.max(hit, .55) + jump[j], 0, 1.6) * on]);
      }
      const neck = p => p <= 0 || p >= 1 ? 0 : .92 * Math.pow(4 * p * (1 - p), .55), join = [n > 3 || n === 3 ? neck(p2) : 0, n > 3 ? neck(p2) : 0, n > 1 ? neck(p1) : 0];

      // Small dots in the gaps keep the eighths: on the beat in every other gap, off it in the rest.
      const dots = [], ticks = [...drums.hits.filter(v => v.k === 'hat').map(v => [v, drums.on * .8]), ...now.tamb.hits.map(v => [v, now.tamb.on])];
      between(form).forEach((v, i) => { const e = ticks.reduce((a, [t, w]) => Math.round(t.b * 2) % 2 === i % 2 ? Math.max(a, w * t.v * Math.exp(-t.age * 5.5) * smooth(0, .035, t.age)) : a, 0) * live; const f = size.tall && Math.abs(form.at[0][0]) > 1.5 ? [v[1], -v[0]] : v; dots.push([f[0] * form.size * p2 * pulse, f[1] * form.size * p2 * pulse, form.size * (.030 + .075 * Math.min(1, e)) * clamp(p2 * 1.6 - .6, 0, 1) * clamp((drums.on + now.tamb.on) * 1.2, 0, 1) * smooth(.4, 1, on), .55 + 1.6 * e]); });

      // Every kick sends the outline outward. Further out it forgets its corners.
      const echoes = [...kicks.slice(0, ECHOES).map(v => [.10 + 3.1 * (1 - Math.exp(-v.age * 1.25)), .013, beatOf(.62) * Math.exp(-v.age * 2.0) * smooth(0, .05, v.age) * (1 - .9 * listen) * mix(.4, 1, move), 0]), ...taps.map(v => [.10 + 3.1 * (1 - Math.exp(-v.age * 1.25)), .013, .8 * Math.exp(-v.age * 2), 0])].sort((a, b) => b[2] - a[2]);
      // The arpeggio rolls through the channels, one bead for each note, from the edge to where they meet.
      const beads = now.arp.hits.filter(v => v.age < .8).slice(0, BEADS).map(v => {
        const i = Math.round(v.b * 4), j = i % n, way = (i * 2 + (i >> 2)) % 3, s = 1 - Math.pow(1 - clamp(v.age / .62, 0, 1), 1.7), [x, y, r, a] = cells[j], t = s * Math.PI / 2;
        const [lx, ly] = way === 0 ? [mix(-1.02, 1.02, s), 0] : [1 - Math.cos(t), (1 - Math.sin(t)) * (way === 1 ? 1 : -1)], ca = Math.cos(a), sa = Math.sin(a);
        return [x + r * (ca * lx - sa * ly), y + r * (sa * lx + ca * ly), now.arp.on * live * v.v * smooth(0, .03, v.age) * smooth(.8, .35, v.age) * clamp((cuts[j][1] - cuts[j][0]) * 1.4, 0, 1), 0];
      });

      // The pose: nearly square to you, breathing a little, and it faces you when you speak.
      const free = 1 - listen, pitch = (-.20 + (st.pitch - 22 * Math.PI / 180) * .9 + .035 * Math.sin(time * .37)) * free, yaw = (-.21 + st.yaw * .95 + .10 * Math.sin(time * .29)) * free, cp = Math.cos(pitch), sp = Math.sin(pitch), cy = Math.cos(yaw), sy = Math.sin(yaw), far = 15;
      const uPose = [cy, sp * sy, -cp * sy, 0, cp, sp, sy, -sp * cy, cp * cy], eye = [uPose[2] * far, uPose[5] * far, uPose[8] * far]; pose = { m: uPose, eye, unit, x: size.x, y: size.y, far, cells, n, on };
      const wide = Math.max(...cells.map(c => Math.abs(c[0]) + c[2])) + .35, high = Math.max(...cells.map(c => Math.abs(c[1]) + c[2])) + .35, uBox = [Math.max(wide, 2.4), Math.max(high, 1.8)];
      const head = Math.PI / 2 - (S.head || 0) * TAU, ro = rl + thin, dr = mix(ro, ro * .99, think), hole = hollow > .01 ? mix(-.2, (cells[0][2] - 2 * thin), smooth(0, 1, hollow)) : -1;
      const share = { uCell: pack(4, cells), uJoin: join, uHole: hole };
      g.add(false);
      g.fill(P.field, field, Object.assign({ uBox, uSquash: [1 - .030 * jelly, 1 + .030 * jelly], uCut: pack(4, cuts), uDrop: [Math.cos(head) * (cells[0][2] - thin), Math.sin(head) * (cells[0][2] - thin), think * .20, .22], uVoice: [.035 * level * listen + .006 * hollow, time * 2.6, .02 * (1 - on) * (1 - hollow)], uSlot: .125 }, share));

      const lead = st.tracks.lead, ld = lead ? lead.presence * lead.dim * (1 - listen) : 0, raw = lead && lead.raw ? 1 - lead.snap : 0;
      if (ld > .003) { gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, path); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, H.stage.PATH, 2, gl.RGBA, gl.FLOAT, stroke(stagePath)); }
      // The bass is the neon in the channels, in the colour of its note. A clap makes it flash.
      const root = bass.pitch !== null ? hue(bass.pitch) : [.045, .15, 1], wire = root.map((v, i) => mix(ease('w' + i, v, 14, dt), 1, .12 + .5 * clap) * (.95 * low + 1.3 * clap) * on);
      const deep = mix(.20, .13, hollow), loosen = 1 - smooth(.2, 1, Math.min(p1, 1) * .5 + Math.min(p2, 1) * .5);
      g.fill(P.glass, scene, Object.assign({
        uF: field, uPath: path, uBox, uMid: [size.x * k, Hh - size.y * k], uUnit: unit * k, uFar: far, uDeep: deep, uRound: deep * .86, uWall: .62, uTop: deep + Math.max(0, ...cuts.map(c => c[2])) + .001, uPose, uEye: eye,
        uTone: pack(4, tones), uCore: pack(4, cores), uEcho: pack(ECHOES, echoes), uBead: pack(BEADS, beads), uGlow: [(.10 + .12 * any + .16 * chord) * mix(1, .75, hollow), .42 + .42 * chord + .2 * level * listen, 0, .85], uMix: [mix(.05, .9, loosen), mix(2.8, 1.8, loosen)],
        uHalo: [.12 * any + .20 * chord + .30 * kick, .010 * any + .018 * chord + .030 * low, 0, 0], uWire: wire, uDot: pack(DOTS, dots), uLine: [st.beat / BEATS, 3.05, .30 / row, ld], uInk: [.52, .25, 1.0].map((v, i) => mix(v, [.80, .84, .95][i], raw)), uLamp: [Math.cos(head) * dr, Math.sin(head) * dr, think * 1.6, 3.2],
      }, share));
      g.show(scene, bloom.run(scene, .80), { bloom: .055, bleach: .3, exposure: st.exposure * 1.15 * mix(h ? smooth(0, .3, secs) * smooth(0, .3, left * spb) : 1, 1, Math.max(move, 1 - on)), feather: st.feather, time });     // with less motion, one shape fades into the next
    }
    // Touch a cell and it turns.
    function touch(x, y) {
      let cell = null; if (pose && pose.on > .5) {
        const v = [(x - pose.x) / pose.unit, (pose.y - y) / pose.unit, -pose.far], m = pose.m, d = [m[0] * v[0] + m[1] * v[1] + m[2] * v[2], m[3] * v[0] + m[4] * v[1] + m[5] * v[2], m[6] * v[0] + m[7] * v[1] + m[8] * v[2]], t = -pose.eye[2] / d[2], p = [pose.eye[0] + d[0] * t, pose.eye[1] + d[1] * t];
        pose.cells.slice(0, pose.n).forEach((c, i) => { if (Math.hypot(p[0] - c[0], p[1] - c[1]) < c[2]) cell = i; });
      }
      taps.push({ age: 0, cell, key }); if (taps.length > 8) taps.shift();
    }
    return { frame, ready: g.ready, resize, get size() { return [W, Hh]; }, words(st) { const s = shape(st); return { x: s.x, y: s.y }; }, touch };
  }

  H.cell = { stage };
})(window.Helium = window.Helium || {});
