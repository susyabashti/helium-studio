// Bloom: the song as a flower woven from points of light.
// Sound opens at the heart and travels out through the petals, so the flower is always the last few seconds of the song.
// Every chord has its own shape, and a new one grows through the flower from the inside.
(function (H) {
  'use strict';
  const RINGS = 58, ROUND = 330, FAR = 24, FAR_ROUND = 132, KICKS = 6, STABS = 8, SPARKS = 28, THREAD = 2600;

  // Where a point of the flower is. u runs from the heart to the tips, th goes round, side is the upper or the lower layer.
  const PLACE = `
uniform vec4 uNow,uWas,uMore,uRim,uKick[${KICKS}],uStab[${STABS}]; uniform vec4 uTurn; uniform float uFront,uOpen,uVoice,uTime,uFold;
const float TAU=6.2831853;
vec2 petal(vec4 s,float n2,float u,float th,float side){ float a=s.x*th+side*s.y*u+s.w, b=n2*th-side*s.y*.7*u-s.w*1.3; return vec2(cos(a),sin(a))*s.z+vec2(cos(b),sin(b))*s.z*.22; }
vec3 place(float u,float th,float side,out float hit,out float stab,out float grown){
  grown=smoothstep(0.,1.,(uFront-u)/.34); hit=0.; stab=0.;
  for(int i=0;i<${KICKS};i++){ float d=(u-uKick[i].x)/.055; hit+=uKick[i].y*exp(-d*d); }
  for(int i=0;i<${STABS};i++){ float d=(u-uStab[i].x)/.085; stab+=uStab[i].y*exp(-d*d); }
  float reach=smoothstep(0.,.42,u)*mix(.55,1.,u)*(1.-uOpen*.93), calm=smoothstep(0.,.16,u); vec2 p=mix(petal(uWas,uMore.y,u,th,side),petal(uNow,uMore.x,u,th,side),grown)*reach;
  float r=mix(uRim.x,uRim.y*(1.-.26*uFold),pow(u,1.38))+p.x*(1.+.35*stab)*(1.-.35*max(uFold,0.))+hit*.018*calm;
  r+=uVoice*(1.-u)*(.55*sin(th*5.+uTime*3.1)+.30*sin(th*9.-uTime*4.7)+.15*sin(th*17.+uTime*6.3));
  float z=side*uRim.z*sin(3.1416*pow(u,.7))*(1.-.8*uOpen)+p.y*.62+(uRim.w+.44*uFold)*u*u+(hit*.075+stab*.05*side)*calm*(1.-uOpen);
  return vec3(cos(th)*r,sin(th)*r,z);
}`;

  const DOT_V = `#version 300 es
precision highp float;
uniform mat4 uVP; uniform vec4 uLens; uniform vec4 uLight,uGlint; uniform vec3 uA,uB,uC,uD; uniform vec4 uSpark[${SPARKS}]; uniform float uRoll,uHead,uThink,uThin; out vec3 vC; out float vS;
${PLACE}
float hash(vec2 p){ p=fract(p*vec2(.1031,.1130)); p+=dot(p,p.yx+33.33); return fract((p.x+p.y)*p.x); }
void main(){
  int n=gl_VertexID, layer=n/${RINGS * ROUND}; n-=layer*${RINGS * ROUND}; float side=layer==0?1.:-1.;
  float ring=float(n/${ROUND}), whole=floor(uRoll), u=(ring+fract(uRoll))/${RINGS.toFixed(1)}, id=ring-whole;       // points drift out slowly; the music moves through them faster
  float th=(float(n%${ROUND})+.5*mod(id,2.))/${ROUND.toFixed(1)}*TAU, hit,stab,grown; vec3 p=place(u,th,side,hit,stab,grown);
  vec4 q=uVP*vec4(p,1.); gl_Position=q;
  float edge=smoothstep(0.,.022,u)*(1.-smoothstep(.62,1.,u)), core=exp(-u*7.5);
  vec3 c=mix(side>0.?uC:uD,side>0.?uA:uB,grown);
  float seam=grown*(1.-grown)*4.*step(uFront,1.4);                                          // the edge of a new shape is lit as it passes
  vec3 l=c*(uLight.x+.95*core*uLight.y)+mix(c,vec3(.62,.72,1.),.45)*(core*.10*uLight.y+hit*uLight.z*(.22+.5*exp(-u*1.6))*smoothstep(0.,.10,u))+mix(c,vec3(.55,.95,1.),.6)*stab*uLight.w+c*seam*.8;
  float g=hash(vec2(id*7.+side,float(n%${ROUND}))), tw=smoothstep(1.-uGlint.x,1.,fract(g*7.13+uGlint.z))*smoothstep(.25,.85,u); l+=vec3(.75,.88,1.)*tw*uGlint.y;
  float size=uLens.y*mix(.0036,.0148,pow(u,.75))*(1.+.30*hit-.12*tw);
  for(int i=0;i<${SPARKS};i++){ vec4 s=uSpark[i]; if(s.z<.002) continue; float a=th-s.y; a-=TAU*floor(a/TAU+.5); float d=length(vec2(a*mix(.35,1.,u),(u-s.x)*1.15)); float e=exp(-d*d/.0011)*s.z*(side>0.?1.:.15); l+=vec3(.72,.90,1.)*e*3.4; size*=1.+.75*min(1.,e); }
  float a=th-uHead; a-=TAU*floor(a/TAU+.5); l+=vec3(1.,1.04,1.12)*uThink*exp(-a*a*(a>0.?70.:2.2))*exp(-u*8.);
  float s=size*uLens.x/q.w, blur=abs(q.w-uLens.z)*uLens.w*uLens.x/q.w; vS=max(1.4,s)+blur+1.; float share=s/(vS-1.); gl_PointSize=vS;
  float kept=(mod(id,4.)<.5&&mod(float(n%${ROUND}),2.)<.5)?1.:1.-uThin; vC=l*edge*share*share*(side>0.?1.:.72)*kept;
}`;
  const DOT_F = `#version 300 es
precision highp float; in vec3 vC; in float vS; out vec4 o;
void main(){ float d=length(gl_PointCoord-.5)*vS; o=vec4(vC*(1.-smoothstep(vS*.5-1.3,vS*.5,d)),1.); }`;

  // Beyond the petals the same points go on, faint and wide, and every kick runs out through them.
  const FIELD_V = `#version 300 es
precision highp float; uniform mat4 uVP; uniform vec4 uLens; uniform float uRoll,uDim; out vec3 vC; out float vS;
${PLACE}
void main(){
  float v=(float(gl_VertexID/${FAR_ROUND})+fract(uRoll))/${FAR.toFixed(1)}, id=float(gl_VertexID/${FAR_ROUND})-floor(uRoll), th=(float(gl_VertexID%${FAR_ROUND})+.5*mod(id,2.))/${FAR_ROUND.toFixed(1)}*TAU, w=0.;
  for(int i=0;i<${KICKS};i++){ float d=(v*2.2+.75-uKick[i].x*1.25)/.12; w+=uKick[i].z*exp(-d*d); }
  float r=1.02+3.9*v*v+.9*v; vec4 q=uVP*vec4(cos(th)*r,sin(th)*r,-.10-.35*v+w*.10,1.); gl_Position=q; float s=uLens.y*.0085*uLens.x/q.w; vS=max(1.5,s)+1.; gl_PointSize=vS;
  float share=s/(vS-1.); vC=vec3(.30,.38,.85)*(.10+.9*w)*uDim*smoothstep(0.,.12,v)*(1.-smoothstep(.45,1.,v))*share*share;
}`;

  // The melody is one thread, laid over the flower. Pitch is how far out it runs.
  const THREAD_V = `#version 300 es
precision highp float; uniform mat4 uVP; uniform vec4 uLens,uLine; uniform vec3 uInk; uniform sampler2D uPath; out vec3 vC; out float vS;
void main(){
  float k=float(gl_VertexID)/${THREAD.toFixed(1)}, th=-1.5707963+k*6.2831853; vec4 p=texture(uPath,vec2(uLine.x-k,.25)); float r=uLine.y+p.r*uLine.z, near=min(k,1.-k);
  vec4 q=uVP*vec4(cos(th)*r,sin(th)*r,.17+.05*sin(th*3.+uLine.x*6.2831853),1.); gl_Position=q; float s=uLens.y*.0125*uLens.x/q.w; vS=max(1.6,s)+1.; gl_PointSize=vS;
  vC=(uInk*p.g*.85+vec3(1.,.95,1.)*p.a*1.1)*uLine.w;
}`;

  const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) { let v = 0; for (let k = 0; k < 4; k++) v += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = v; } return o; };

  // How a chord looks. Petals: twice its third, one fewer when it has a seventh. Which way it winds: its third again, minor one way and major the other.
  // The two colours of the weave turn with the root.
  const TINT = { 0: [[.13, .09, 1.0], [.01, .34, 1.0]], 3: [[.36, .06, 1.0], [.95, .10, .50]], 5: [[.02, .22, 1.0], [.02, .72, .74]] };
  const tint = root => TINT[(root + 10) % 12] || [0, 1].map(k => { const h = ((root + 10) % 12) / 12 * 2.2 + k * .5; return [.25 + .25 * Math.sin(h * 3), .22 + .2 * Math.sin(h * 2 + 1), 1.0]; });
  const form = c => ({ n: c.third * 2 - (c.seventh ? 1 : 0), more: c.seventh || 12, twist: (c.third === 3 ? 1 : -1) * (c.seventh ? 5.4 : 4.2), wide: c.seventh ? .205 : .165, tint: tint(c.root) });

  function stage(canvas) {
    const g = H.gpu.open(canvas); if (!g) return null; const { gl } = g;
    const { hear, harmony, land, springs, stroke, clamp, mix, smooth } = H.ear, { BEATS } = H.song;
    const P = { dot: g.program(DOT_V, DOT_F), field: g.program(FIELD_V, DOT_F), thread: g.program(THREAD_V, DOT_F) };
    const calm = matchMedia('(prefers-reduced-motion: reduce)'), ease = springs(() => calm.matches), none = gl.createVertexArray();
    const path = g.texture(H.stage.PATH, 2, { wrapS: gl.REPEAT }), touches = [];
    let W = 0, Hh = 0, scene, bloom, time = 0, roll = 0;
    function resize(w, h) {
      w = Math.max(16, Math.round(w)); h = Math.max(16, Math.round(h)); if (w === W && h === Hh) return;
      if (scene) [scene, bloom].forEach(t => t.free()); W = canvas.width = w; Hh = canvas.height = h; scene = g.target(w, h); bloom = g.chain(w, h);
    }
    const shape = st => { const a = st.cw / st.ch; return { play: st.ch * Math.min(.52, .47 * a), listen: st.ch * Math.min(.40, .47 * a), x: st.cw / 2, y: st.ch * (a < 1 ? .45 : .47) }; };
    const fill = (n, list) => { const o = new Float32Array(n * 4); list.slice(0, n).forEach((v, i) => o.set(v, i * 4)); return o; };

    function frame(st, S, dt, stagePath, row) {
      if (!W) return; const now = hear(st), motion = calm.matches ? 0 : S.motion === undefined ? 1 : S.motion, k = W / st.cw, size = shape(st), live = st.live;
      const listen = ease('listen', S.phase === 'listen' ? 1 : 0, 4.4, dt), think = ease('think', S.phase === 'think' ? 1 : 0, 5, dt), hum = ease('hum', S.phase === 'hum' ? 1 : 0, 4, dt), level = ease('level', clamp(S.push || 0, 0, 1.2), 16, dt);
      const any = clamp(Object.values(now).reduce((a, t) => a + t.on, 0), 0, 1); time += dt * motion; roll += dt * motion * 2.2;

      // Shape. The front of a new chord crosses the flower in a little over a second.
      const h = harmony(st), on = now.chords.on, bud = { n: 6, more: 9, twist: 3.4, wide: .17, tint: tint(2) }, a = h ? form(h.now) : bud, b = h && h.was ? form(h.was) : bud, secs = h ? h.age * st.spb : 9, spin = time * .22;
      const swell = 1 + .10 * ease('swell', now.bass.on * Math.min(1, now.bass.env), 10, dt), wide = mix(.62, 1, on);
      const uNow = [a.n, a.twist, a.wide * wide * swell, -spin * a.n], uWas = [b.n, b.twist, b.wide * wide * swell, -spin * b.n];
      const drums = now.drums, beatOf = v => drums.on * v * live, kicks = drums.hits.filter(n => n.k === 'kick').map(n => [n.age / 1.25, beatOf(.95) * smooth(0, .05, n.age) * Math.exp(-n.age * 1.1) * mix(.35, 1, motion), beatOf(1) * Math.exp(-n.age * .7) * motion, 0]);
      for (let i = touches.length - 1; i >= 0; i--) { touches[i] += dt; if (touches[i] > 3) touches.splice(i, 1); else kicks.unshift([touches[i] / 1.25, .9 * Math.exp(-touches[i] * 1.1), Math.exp(-touches[i] * .7), 0]); }
      const strikes = new Map(); for (const n of now.piano.hits) { const q = n.age.toFixed(3); if (!strikes.has(q)) strikes.set(q, [n.age / 1.5, .8 * n.v * now.piano.on * live * smooth(0, .03, n.age) * Math.exp(-n.age * 1.5), 0, 0]); }
      // The arpeggio goes round once a bar while it drifts outward, so its notes lie on a spiral.
      const sparks = now.arp.hits.filter(n => n.age < 1.9).map(n => [.10 + n.age / 2.2 + ((n.row || 0) * .018), -Math.PI / 2 - n.b / 4 * Math.PI * 2, now.arp.on * live * n.v * smooth(0, .02, n.age) * Math.exp(-n.age * 1.7), 0]);

      const lean = ease('lean', S.phase === 'listen' ? 0 : 49, 3.6, dt, .86) * Math.PI / 180 - (st.pitch - 22 * Math.PI / 180) * .8 * (1 - listen), turn = (st.yaw + 14 * Math.PI / 180) * .9 + .16 * Math.sin(time * .13) * (1 - listen), side = .10 * Math.sin(time * .19 + 1) * (1 - listen);
      const radius = ease('radius', S.phase === 'listen' ? size.listen : size.play, 4, dt, .84) * k * (1 + .02 * level * listen), D = 4.6, n = .1, far = 40, s = radius * 2 / Hh * D, x = size.x * k / W * 2 - 1, y = 1 - size.y * k / Hh * 2;
      const pm = [s * Hh / W, 0, 0, 0, 0, s, 0, 0, -x, -y, (far + n) / (n - far), -1, 0, 0, 2 * far * n / (n - far), 0], cl = Math.cos(lean), sl = Math.sin(lean), ct = Math.cos(turn), sn = Math.sin(turn), cs = Math.cos(side), ss = Math.sin(side);
      const tilt = [1, 0, 0, 0, 0, cl, -sl, 0, 0, sl, cl, 0, 0, 0, -D, 1], spun = [ct, sn, 0, 0, -sn, ct, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], roll3 = [cs, 0, -ss, 0, 0, 1, 0, 0, ss, 0, cs, 0, 0, 0, 0, 1], vp = mul(pm, mul(tilt, mul(roll3, spun)));

      const fold = (h && on > .01 ? (h.left < .7 ? smooth(.7, 0, h.left) : 1 - land(h.age, 3.6, .46)) : 0) * on * motion * (1 - listen) * live;
      const open = ease('open', S.phase === 'listen' ? 1 : 0, 4.2, dt, .9), heart = mix(.235, .84, open), tips = mix(1.0, 1.06, open);
      const base = {
        uVP: vp, uLens: [radius * D, 1, D, .010 * (1 - listen)], uNow, uWas, uMore: [a.more, b.more, 0, 0], uRim: [heart * (1 + .03 * ease('push', now.bass.on * Math.min(1, now.bass.env), 9, dt)), tips, .10, .16], uFront: secs / .95 + (h ? 0 : 9), uFold: fold, uOpen: open, uVoice: .018 * level * listen + .003 * listen, uTime: time,
        uKick: fill(KICKS, kicks), uStab: fill(STABS, [...strikes.values()]),
      };
      g.into(scene, true); g.add(true); gl.bindVertexArray(none);
      P.field.set(Object.assign({ uRoll: roll * .35, uDim: .55 * (1 - .8 * listen) }, base)); gl.drawArrays(gl.POINTS, 0, FAR * FAR_ROUND);
      const chord = ease('chord', on * Math.min(1, now.chords.env / 2.2), 7, dt), lit = mix(.10, .34, any) + .24 * chord;
      P.dot.set(Object.assign({
        uRoll: roll, uA: a.tint[0], uB: a.tint[1], uC: b.tint[0], uD: b.tint[1], uLight: [lit * (1 + .5 * listen), mix(.8, 1, any) * (1 + .4 * chord) * (1 + 1.2 * listen), 1.0, 1.5], uThin: listen, uGlint: [.0025 + .012 * ease('tamb', now.tamb.on * Math.min(1, now.tamb.env), 18, dt) + .003 * now.drums.on, 3.2 * live, time * .55, 0],
        uSpark: fill(SPARKS, sparks), uHead: Math.PI / 2 - (S.head || 0) * Math.PI * 2 - turn, uThink: think * 2.6,
      }, base)); gl.drawArrays(gl.POINTS, 0, RINGS * ROUND * 2);
      const lead = st.tracks.lead, ld = lead ? lead.presence * lead.dim * (1 - listen) : 0, raw = lead && lead.raw ? 1 - lead.snap : 0;
      if (ld > .003) {
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, path); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, H.stage.PATH, 2, gl.RGBA, gl.FLOAT, stroke(stagePath));
        P.thread.set({ uPath: path, uVP: vp, uLens: base.uLens, uLine: [st.beat / BEATS, .56, .055 / row, ld], uInk: [.50, .23, 1.0].map((v, i) => mix(v, [.80, .84, .95][i], raw)) }); gl.drawArrays(gl.POINTS, 0, THREAD);
      }
      g.add(false); g.show(scene, bloom.run(scene, .82), { bloom: .060, bleach: .5, exposure: st.exposure * 1.15, feather: st.feather, time });
      gl.bindVertexArray(null);
    }
    return { frame, ready: g.ready, resize, get size() { return [W, Hh]; }, words(st) { const s = shape(st); return { x: s.x, y: s.y }; }, touch() { touches.push(0); if (touches.length > 3) touches.shift(); } };
  }

  H.bloom = { stage };
})(window.Helium = window.Helium || {});
