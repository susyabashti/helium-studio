// Dream: all three at once. One drop divides, and its cells divide, and theirs, for as long as the song goes on.
// The picture is a disc with room for everything inside it: each step outward is half the size of the last, so the rim is never reached.
// Near the middle there are cells of glass, further out a weave of dots, and at the rim they fall apart into pixels.
// Time runs outward. Every ring keeps the chord it was born with, and the melody bends the arms, so the disc remembers the last few bars.
(function (H) {
  'use strict';
  const RINGS = 9, SPARKS = 20, PER = 2;                          // a new drop every PER beats

  const DREAM = `#version 300 es
precision highp float;
uniform vec4 uRing[${RINGS}],uSpark[${SPARKS}],uLine,uLamp; uniform vec3 uTone[${RINGS * 4}],uWire,uInk,uMid; uniform vec2 uDrift; uniform float uAge,uOpen,uCell,uPixel,uTime,uVoice,uSpray,uTick,uGlass,uDots; uniform sampler2D uPath; out vec4 o;
const float TAU=6.2831853;
float b2(vec2 a){ a=floor(a); return fract(a.x*.5+a.y*a.y*.75); }
float bayer(vec2 a){ return b2(a*.25)*.0625+b2(a*.5)*.25+b2(a); }
float rnd(vec3 p){ p=fract(p*vec3(.1031,.1030,.0973)); p+=dot(p,p.yzx+33.33); return fract((p.x+p.y)*p.z); }
float smin(float a,float b,float k){ if(k<1e-5) return min(a,b); float h=max(k-abs(a-b),0.)/k; return min(a,b)-h*h*k*.25; }
float cut(vec2 q,float lo,float hi){
  float s=length(vec2(q.x-clamp(q.x,mix(-1.1,1.1,lo),mix(-1.1,1.1,hi)),q.y));
  vec2 v=vec2(q.x,abs(q.y))-1.; float t=clamp(atan(-v.y,-v.x),mix(-.1,1.67,lo),mix(-.1,1.67,hi)); return min(s,length(v+vec2(cos(t),sin(t))));
}
vec3 tone(int i,float a){ a=fract(a/TAU)*4.; int k=int(a); return mix(uTone[i*4+k],uTone[i*4+(k+1)%4],smoothstep(.1,.9,a-float(k))); }
// Drifting inside the disc. Things grow as they come to the middle and shrink as they leave it, and circles stay circles.
vec2 drift(vec2 z,out float s){ vec2 n=z-uDrift, d=vec2(1.-dot(uDrift,z),-(uDrift.x*z.y-uDrift.y*z.x)); float m=dot(d,d); s=(1.-dot(uDrift,uDrift))/m; return vec2(dot(n,d),n.y*d.x-n.x*d.y)/m; }

vec3 scene(vec2 z,float px,float soft_){
  float s; vec2 w=drift(z,s); px*=s; float r=length(w); if(r>.9985) return vec3(0.); float th=atan(w.y,w.x);
  r+=uVoice*(.6*sin(th*7.+uTime*5.1)+.4*sin(th*13.-uTime*7.3))*exp(-pow((r-.70)/.16,2.));
  float A=-log2(1.-r)-uOpen; int near=int(floor(A-uAge+.5)); vec3 c=vec3(0.); float best=1e3; vec4 hit=vec4(0.); float clear=1.; vec2 q=vec2(0.), face=vec2(0.), twin=vec2(0.); int who=-1; float size=1., turn=0., life=0., halfway=0.;
  for(int k=-1;k<=1;k++){
    int i=near+k; if(i<0||i>=${RINGS}) continue; vec4 R=uRing[i]; float a=uAge+float(i), e=exp2(-(a+uOpen)), rc=1.-e, g=floor(a), f=a-g, D=TAU/(R.x*exp2(g));
    float p=g<1.?smoothstep(.50,.98,f):smoothstep(.02,.50,f), born=R.y+.5*TAU/R.x*(1.-exp2(-g)), rho=uCell*e*smoothstep(-.02,.45,a)*mix(1.28,1.,g<1.?0.:p*smoothstep(1.,.5,f)), room=rc*D*mix(.5,.25,p)*.95; rho=mix(rho,min(rho,room),smoothstep(.30,.80,a)*(1.-min(1.,uOpen)))*mix(1.,uDots,smoothstep(1.6,3.4,a)); float t=th-born, j=floor(t/D+.5), b=t-j*D, del=D*.25*p, v=abs(b), wide=mix(1.,clamp(.44*D*rc/rho*mix(1.,.5,p),1.,3.2),min(1.,uOpen));
    vec2 m=vec2(r*cos(v-del)-rc,r*sin(v-del)/wide); float d=length(m)-rho; vec2 m2=vec2(r*cos(v+del)-rc,r*sin(v+del)/wide), m3=vec2(r*cos(v-D+del)-rc,r*sin(v-D+del)/wide);
    float neck=rho*1.3*pow(max(0.,4.*p*(1.-p)),.6), d2=length(m2)-rho, two=neck>1e-5?clamp(.5-.5*(d2-d)/neck,0.,1.):0., sg=b<0.?-1.:1., one=born+j*D+sg*del, other=one-2.*sg*del; d=smin(smin(d,d2,neck),length(m3)-rho,rho*1.6*smoothstep(.80,.25,a)*mix(1.,smoothstep(0.,.36,a),min(1.,uOpen)));
    c+=tone(i,th)*(.16*exp(-max(d,0.)/(rho*.30+.002))+.035*exp(-max(d,0.)/(rho*.9+.004)))*(.55+.75*R.w)*smoothstep(0.,.35,a);
    if(d<best){
      best=d; who=i; size=rho; turn=R.z; life=a; halfway=f; hit=vec4(one,mix(D*.5,D*.25,p),R.w,mix(one,other,two)); twin=vec2(other,two); q=vec2(m.x,m.y*sg)/rho;
      vec2 e1=vec2(cos(one)*q.x-sin(one)*q.y,sin(one)*q.x+cos(one)*q.y), k2=vec2(m2.x,m2.y*sg)/rho, e2=vec2(cos(other)*k2.x-sin(other)*k2.y,sin(other)*k2.x+cos(other)*k2.y); face=mix(vec2(cos(th),sin(th))*r/(rc+rho),mix(e1,e2,two),smoothstep(.62,.95,a)); clear=abs(1.-2.*smoothstep(.62,.95,a));
    }
  }
  if(who>=0){
    float a=life, lit=0., own=smoothstep(.70,.96,a), turned=hit.w-th; turned-=TAU*floor(turned/TAU+.5); vec3 t=mix((uTone[who*4]+uTone[who*4+1])*.5,tone(who,th+turned*own),smoothstep(.0,.16,r)); // the drop is one colour flowing round, a cell has its own
    for(int i=0;i<${SPARKS};i++){ if(int(uSpark[i].x)!=who) continue; vec2 e=vec2(hit.x,twin.x)-uSpark[i].y; e=smoothstep(1.06,.86,abs(e-TAU*floor(e/TAU+.5))/hit.y); lit+=uSpark[i].z*mix(e.x,e.y,twin.y); }
    float e=th-uLamp.x; e-=TAU*floor(e/TAU+.5); float lamp=uLamp.y*exp(-e*e*(e>0.?1.8:30.))*smoothstep(3.4,.8,a); float cover=smoothstep(px*.75,-px*.75,best)*smoothstep(-.02,.12,a), u=clamp(1.+best/size,0.,1.), far=smoothstep(1.4,2.7,a), glow=(.55+.75*hit.z);
    // Glass near the middle, plain light further out.
    float l=length(face), bend=smoothstep(.45,1.,mix(l,u,.5)); vec2 n=face/max(l,1e-3)*bend*.95+face*.10;
    float shine=smoothstep(.52,.60,n.y-abs(n.x)*.22)*smoothstep(.86,.76,n.y)*.85+smoothstep(.30,.9,n.y)*.05;
    vec3 body=t*(.10+.85*exp(-u*u*3.4))+mix(t,vec3(1.),.35)*.20*exp(-u*u*11.)+t*1.10*exp((u-1.)*size/(.006+size*.055)); body=body*glow+vec3(1.,1.03,1.1)*shine*clear*.42*(1.-far);
    // Channels open once a cell has come apart and heal before it divides again.
    float hi=smoothstep(.40,.70,halfway), lo=smoothstep(.76,.98,halfway), show=uGlass*smoothstep(.95,1.2,a)*smoothstep(3.2,2.6,a)*step(.01,hi-lo);
    if(show>0.){ float cs=cos(turn), sn=sin(turn); vec2 k=vec2(cs*q.x+sn*q.y,cs*q.y-sn*q.x); float wire=cut(k,lo,hi), gap=smoothstep(.13+px/size,.13-px/size,wire)*show, edge=exp(-max(wire-.13,0.)/.07)*show; body=body*(1.+.5*edge)+uWire*edge*.35; body=mix(body,uWire*(exp(-wire*wire/(.0009+px*px/size/size*.5))*1.5+.16*exp(-wire/.05)),gap); }
    vec3 dot_=t*(.75+1.5*exp(-u*u*3.))*glow; c=(mix(body,dot_,far)+mix(t,vec3(1.),.42)*lit*(.16+1.45*exp(-u*u*4.2)))*cover+c*(1.-cover)*(1.+lamp*2.)+t*.50*lit*exp(-max(best,0.)/(size*.085+.002))+vec3(.90,.95,1.1)*lamp*(cover*(.16+1.1*exp(-u*u*3.4)+1.2*exp((u-1.)*size/(.006+size*.055)))+.10*exp(-max(best,0.)/(size*.5+.004)));
  }
  // The melody runs from the heart to the rim, three times over.
  if(uLine.w>.003&&A>-.2){
    float k=uLine.x-A*${(PER / 16).toFixed(4)}, e=.05, y=texture(uPath,vec2(k,.25)).r; vec4 p=texture(uPath,vec2(k,.25)); float y2=texture(uPath,vec2(k-e*${(PER / 16).toFixed(4)},.25)).r;
    float at=uLine.y+y*uLine.z, slope=(y2-y)*uLine.z/e, v=th-at-A*-.30; v=mod(v+TAU/6.,TAU/3.)-TAU/6.; float g=exp2(-(A+uOpen)), dr=.6931*g, bank=r*(slope-.30)/max(dr,1e-3);
    float d=abs(v)*r/sqrt(1.+bank*bank), wd=max(.0045*(.35+g*1.6),px*.8), head=exp(-A*1.6); c+=(uInk*p.g*(.55+1.2*head)+vec3(1.,.97,.95)*p.a*1.2)*(exp(-d*d/(wd*wd))+.05*exp(-d/(.03*g+.004)))*uLine.w*smoothstep(-.1,.25,A)*smoothstep(6.,4.,A)*min(1.,.0045*(.35+g*1.6)/wd*1.4);
  }
  return c*smoothstep(6.6,3.4,A);
}
void main(){
  vec2 f=gl_FragCoord.xy, z=(f-uMid.xy)/uMid.z; float px=1./uMid.z, L=uPixel, D=max(3.,floor(L+.5));
  // At the rim the picture is only looked at once for every square, and each square is on or off.
  vec2 c=floor(f/D), zc=((c+.5)*D-uMid.xy)/uMid.z; float s, rr=length(drift(zc,s)), A=rr<.9985?-log2(1.-rr)-uOpen:20., b=bayer(c);
  if(A>uLamp.z+(b-.5)*1.5){
    vec3 k=vec3(0.); vec2 l=abs(f/D-c-.5);
    if(A<20.){ k=scene(zc,D*px*.42,1.); float v=max(k.r,max(k.g,k.b)), on=v*smoothstep(uLamp.z+3.4,uLamp.z+.4,A)*1.35; k=on>b*.92+.05?k/max(v,.001)*(.45+.75*min(v,1.6)):vec3(0.); }
    else if(uSpray>.002){ float e=length(zc)-1., n=rnd(vec3(c,uTick)); if(n<uSpray*exp(-e/.055)*.34){ float a=atan(zc.y,zc.x); k=tone(1,a-uRing[1].y)*(.5+.9*rnd(vec3(c.yx,uTick+3.))); } }
    float e=.5*.84, r2=.13, d=length(max(l-e+r2,0.))-r2; o=vec4(k*smoothstep(.5/D,-.5/D,d),1.); return;
  }
  o=vec4(scene(z,px,0.),1.);
}`;

  // The lens: a little of every colour is drawn out toward the rim, more when a clap or a new chord shakes it.
  const LENS = `#version 300 es
precision highp float; uniform sampler2D uT; uniform vec2 uC; uniform float uPull,uWarp; in vec2 vT; out vec4 o;
float bump(float x,float w){ x/=w; return exp(-x*x); }
void main(){
  vec2 v=vT-uC; vec3 c=vec3(0.), s=vec3(0.); float n=fract(sin(dot(gl_FragCoord.xy,vec2(12.9898,78.233)))*43758.5453);
  for(int i=0;i<12;i++){ float x=(float(i)+n)/12.; vec3 w=vec3(bump(x-.15,.24)+.25*bump(x-1.,.15),bump(x-.48,.22),bump(x-.82,.24)); c+=min(texture(uT,uC+v*(1.+uPull*(x-.48))).rgb,vec3(40.))*w; s+=w; }
  o=vec4(c/s,1.);
}`;

  function stage(canvas) {
    const g = H.gpu.open(canvas); if (!g) return null; const { gl } = g;
    const { hear, harmony, land, blow, springs, stroke, hue, clamp, mix, smooth } = H.ear, { BEATS } = H.song, TAU = Math.PI * 2;
    const P = { dream: g.program(H.gpu.QUAD, DREAM), lens: g.program(H.gpu.QUAD, LENS) };
    const calm = matchMedia('(prefers-reduced-motion: reduce)'), ease = springs(() => calm.matches), path = g.texture(H.stage.PATH, 2, { wrapS: gl.REPEAT }), taps = [], past = new Map();
    let W = 0, Hh = 0, scene, bent, bloom, time = 0, pose = { newest: 0, age: 0, open: 0, drift: [0, 0] };
    function resize(w, h) {
      w = Math.max(16, Math.round(w)); h = Math.max(16, Math.round(h)); if (w === W && h === Hh) return;
      if (scene) [scene, bent, bloom].forEach(t => t.free()); W = canvas.width = w; Hh = canvas.height = h; scene = g.target(w, h); bent = g.target(w, h); bloom = g.chain(w, h);
    }
    const shape = st => { const a = st.cw / st.ch; return { r: Math.min(st.ch * .465, st.cw * (a < 1 ? .50 : .47)), x: st.cw / 2, y: st.ch * (a < 1 ? .45 : .475) }; };
    const pack = (n, m, list) => { const o = new Float32Array(n * m); list.slice(0, n).forEach((v, i) => o.set(v, i * m)); return o; };

    function frame(st, S, dt, stagePath, row) {
      if (!W) return; const now = hear(st), motion = calm.matches ? 0 : S.motion === undefined ? 1 : S.motion, move = Math.min(1, motion), k = W / st.cw, size = shape(st), live = st.live, spb = st.spb; time += dt * motion;
      const listen = ease('listen', S.phase === 'listen' ? 1 : 0, 4.2, dt), think = ease('think', S.phase === 'think' ? 1 : 0, 5, dt), hum = ease('hum', S.phase === 'hum' ? 1 : 0, 4, dt), level = ease('level', clamp(S.push || 0, 0, 1.2), 18, dt), any = clamp(Object.values(now).reduce((a, t) => a + t.on, 0), 0, 1);
      const drums = now.drums, beatOf = v => drums.on * live * v * (1 - .6 * listen), kicks = drums.hits.filter(v => v.k === 'kick'), kick = kicks.reduce((a, v) => a + blow(v.age, 7), 0) * beatOf(1), clap = drums.hits.filter(v => v.k === 'clap').reduce((a, v) => a + blow(v.age, 6), 0) * beatOf(1);
      const chord = ease('chord', now.chords.on * Math.min(1, now.chords.env / 2.2), 8, dt), low = ease('low', now.bass.on * Math.min(1, now.bass.env), 12, dt);

      // Time, counted in divisions. Every kick pushes it on, and it glides in between.
      const push = ease('push', drums.on, 3, dt) * move, steps = beat => { const n = Math.floor(beat), f = beat - n, e = (1 - (1 + 5 * f) * Math.exp(-5 * f)) / .9596; return (n + mix(f, e, push * .85)) / PER; };
      const tau = move ? steps(st.beat) + 64 : 64.62, newest = Math.floor(tau), age = tau - newest;
      const s = st.tracks.lead ? stroke(stagePath) : null, lead = st.tracks.lead, ld = lead ? lead.presence * lead.dim * (1 - listen) : 0, raw = lead && lead.raw ? 1 - lead.snap : 0, N = H.stage.PATH, bend = beat => { if (!s) return 0; const i = ((Math.round(beat / BEATS * N) % N) + N) % N; return s[i * 4] / row * .085 * Math.min(1, s[i * 4 + 2] * 1.5); };
      const tr = st.tracks.chords, known = beat => tr && beat >= tr.birth - 1e-3 ? harmony(Object.assign({}, st, { beat })) : null, strikes = [...new Set(now.piano.hits.map(v => v.age.toFixed(3)))].map(Number);
      // A ring keeps the shape and the colours it was born with, whatever happens to the song after that.
      const rings = [], tones = [], calmly = harmony(st), look = h => h ? { m: h.now.third * 2 - (h.now.seventh ? 1 : 0), two: [h.now.root, (h.now.root + 7) % 12] } : { m: 6, two: [2, 9] };
      for (const n of past.keys()) if (n > newest || n < newest - RINGS) past.delete(n);
      for (let i = 0; i < RINGS; i++) {
        const n = newest - i, born = move ? (n - 64) * PER : st.beat; if (move && !past.has(n)) past.set(n, look(known(born + .01))); const { m, two } = move ? past.get(n) : look(calmly);
        const old = (st.beat - born) * spb, turned = strikes.filter(a => a < old - .3).reduce((a, x) => a + land(x, 13, .55), 0) * Math.PI / 2 * now.piano.on * move, share = smooth(0, .5, now.chords.on);
        rings.push([m, .52 * n + time * .05 + bend(born) * ld * move, turned + n % 2 * Math.PI / 2, (.35 * any + .45 * share) * live + .35 * chord + kick * .30 * Math.exp(-i * .5) + .18 * (1 - any)]);
        for (let q = 0; q < 4; q++) tones.push(hue(two[q % 2]));
      }
      const sparks = now.arp.hits.filter(v => v.age < 2.6).map(v => { const b = st.beat - v.age / spb, t = (move ? steps(b) : 0) + 64, c = Math.floor(t - .55); return [newest - c, (Math.round(v.b * 4) % 16) / 16 * TAU + .52 * c, now.arp.on * live * v.v * blow(v.age, 1.55), 0]; });
      // A touch lights a cell, and the light runs on to the cells that came from it.
      for (let i = taps.length - 1; i >= 0; i--) { const v = taps[i]; v.age += dt; if (v.age > 3) { taps.splice(i, 1); continue; } for (let n = 0; n < 4; n++) sparks.push([newest - v.ring + n, v.t, 1.5 * Math.pow(.75, n) * blow(v.age - n * .13, 1.8), 0]); }
      const lit = sparks.filter(v => v[0] >= 0 && v[0] < RINGS && v[2] > .01).sort((a, b) => b[2] - a[2]);
      const ticks = [...drums.hits.filter(v => v.k === 'hat').map(v => [v, drums.on * .8]), ...now.tamb.hits.map(v => [v, now.tamb.on])].sort((a, b) => a[0].age - b[0].age), tick = ticks[0], spray = tick ? tick[1] * live * tick[0].v * Math.exp(-tick[0].age * 5) : 0;

      const open = 1.55 * ease('open', S.phase === 'listen' ? 1 : S.phase === 'think' ? .55 : 0, 3.8, dt, .88), free = 1 - listen, wander = .13 * free * (.4 + .6 * any), drift = [wander * Math.sin(time * .21) * motion + st.yaw * .55 * free, wander * Math.cos(time * .17 + 1) * motion - (st.pitch - 22 * Math.PI / 180) * .55 * free], dl = Math.hypot(...drift), hold = dl > .55 ? .55 / dl : 1;
      pose = { newest, age, open, drift: drift.map(v => v * hold) };
      const h = calmly, fresh = h ? blow(h.age * spb, 3.2, .09) * now.chords.on : 0, R = size.r * (1 + .012 * kick * motion) * k, wire = (now.bass.pitch !== null ? hue(now.bass.pitch) : [.045, .15, 1]).map((v, i) => mix(ease('w' + i, v, 14, dt), 1, .14 + .5 * clap) * (.18 + 1.15 * low + 1.3 * clap));
      if (ld > .003) { gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, path); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, H.stage.PATH, 2, gl.RGBA, gl.FLOAT, s); }
      const mid = [size.x * k, Hh - size.y * k];
      g.add(false);
      g.fill(P.dream, scene, {
        uRing: pack(RINGS, 4, rings), uTone: pack(RINGS * 4, 3, tones), uSpark: pack(SPARKS, 4, lit.concat(Array(SPARKS).fill([-1, 0, 0, 0]))), uAge: age, uOpen: open, uCell: .325, uGlass: 1, uDots: .74, uDrift: pose.drift, uMid: [...mid, R], uPixel: Math.max(3, st.ch / 178) * k, uTime: time, uVoice: .020 * level * listen + .003 * listen,
        uSpray: spray * move, uTick: tick ? Math.round((st.beat - tick[0].age / spb) * 4) % 97 : 0, uLamp: [Math.PI / 2 - (S.head || 0) * TAU, think * 1.5, mix(2.9, 2.6, listen) - .80 * kick * move, 0], uWire: wire, uPath: path, uLine: [st.beat / BEATS, .52 * tau + time * .05, .085 / row * move, ld], uInk: [.55, .28, 1.0].map((v, i) => mix(v, [.80, .84, .95][i], raw)),
      });
      g.fill(P.lens, bent, { uT: scene, uC: [mid[0] / W, mid[1] / Hh], uPull: .008 + (.034 * clap + .050 * fresh + .02 * level * listen) * mix(.2, 1, move) });
      g.show(bent, bloom.run(bent, .84), { bloom: .075, bleach: .3, exposure: st.exposure * 1.15 * mix(h ? smooth(0, .3, h.age * spb) * smooth(0, .3, h.left * spb) : 1, 1, Math.max(move, 1 - now.chords.on)), feather: st.feather, time });
    }
    function touch(x, y, st) {
      const s = shape(st), z = [(x - s.x) / s.r, (s.y - y) / s.r], d = pose.drift, n = [z[0] - d[0], z[1] - d[1]], q = [1 - d[0] * z[0] - d[1] * z[1], d[1] * z[0] - d[0] * z[1]], m = q[0] * q[0] + q[1] * q[1], w = [(n[0] * q[0] + n[1] * q[1]) / m, (n[1] * q[0] - n[0] * q[1]) / m];
      taps.push({ age: 0, ring: pose.newest - Math.max(0, Math.round(-Math.log2(1 - Math.min(.97, Math.hypot(...w))) - pose.open - pose.age)), t: Math.atan2(w[1], w[0]) }); if (taps.length > 3) taps.shift();
    }
    return { frame, ready: g.ready, resize, get size() { return [W, Hh]; }, words(st) { const s = shape(st); return { x: s.x, y: s.y }; }, touch };
  }

  H.dream = { stage };
})(window.Helium = window.Helium || {});
