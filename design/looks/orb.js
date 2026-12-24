// Orb: the song as one drop of liquid glass in a dark room.
//
// Every track is a lamp somewhere around the drop, in its helium colour, and it burns when the track plays.
// The drop has no light of its own. What you see is the lamps, bent and split into colour by a moving surface.
(function (H) {
  'use strict';
  const LAMPS = 14, WAVES = 6, FACE = 384, ROOM = 192, DUST = 2600, PUFFS = 16;

  // The surface is worked out once per frame into a cube: a slope and a height for every direction.
  // The picture then only has to look slopes up, which is what lets one pixel follow a dozen rays.
  const SURFACE = `#version 300 es
precision highp float;
uniform mat3 uFace; uniform float uFlow, uFolds, uCalm, uStill; uniform vec4 uWave[${WAVES}], uFrom[${WAVES}], uLean, uSilk; uniform vec3 uBeat; uniform vec3 uSway; uniform vec2 uPleat, uVoice;
in vec2 vT; out vec4 o;
mat3 turn(vec3 a, float t){ float c=cos(t), s=sin(t), d=1.-c; a=normalize(a); return mat3(c+a.x*a.x*d,a.x*a.y*d+a.z*s,a.x*a.z*d-a.y*s, a.x*a.y*d-a.z*s,c+a.y*a.y*d,a.y*a.z*d+a.x*s, a.x*a.z*d+a.y*s,a.y*a.z*d-a.x*s,c+a.z*a.z*d); }
// Silk: a few slow waves, each bent by the ones before it. Slopes come out exactly, with no sampling.
vec4 silk(vec3 p){
  vec3 q=p; mat3 J=mat3(1.); float f=uSilk.x, a=uSilk.y;
  for(int i=0;i<4;i++){
    float k=float(i);
    mat3 M=turn(vec3(.3+k,1.,.7-k*.6),1.1+k*1.7)*f;
    vec3 x=M*q+uSway*(1.+k*.35)+vec3(1.7,4.1,2.3)*(k+1.);
    mat3 K=M*J; vec3 c=cos(x)*a;
    J+=mat3(c*K[0],c*K[1],c*K[2]); q+=sin(x)*a; f*=1.45; a*=uSilk.w;
  }
  vec3 D=normalize(vec3(.25,1.,.35))*uSilk.z; float s=dot(q,D)+uFlow;
  vec3 G=D*J; float tight=length(G-p*dot(p,G));                                                      // where folds crowd together, the fine ones melt away
  vec3 k=vec3(1.,uPleat)*(1.-smoothstep(vec3(18.,13.,11.),vec3(46.,34.,28.),vec3(tight)));
  vec3 x=s*vec3(1.,2.,3.)+vec3(0.,1.3+uFlow*.36,2.1-uFlow*.55);                                        // pleats run along the big folds, never across
  return vec4(dot(k*vec3(1.,2.,3.),cos(x))*G,dot(k,sin(x)));
}
void main(){
  vec3 p=normalize(uFace*vec3(vT*2.-1.,1.));
  vec4 w=silk(p); float amp=uFolds;
  float middle=smoothstep(.45,.95,p.z)*uCalm;                    // the front clears to make room for words
  amp*=(1.-middle)*mix(uStill,1.,smoothstep(-.45,.55,dot(p,normalize(vec3(.12,1.,.1)))));     // calm below, restless on top
  vec3 g=w.xyz*amp; float h=w.w*amp;
  if(uBeat.x>1e-5){                                              // the beat climbs out from under the drop, one wave for every kick
    vec3 a=normalize(vec3(0.,-.93,-.36)); float c=dot(p,a), th=acos(clamp(c,-.9999,.9999)), wob=.030*sin(p.x*2.3+uFlow*.21)+.022*sin(p.x*4.7-uFlow*.17+1.);
    vec3 up=(p*c-a)/max(sqrt(1.-c*c),.05); float e=smoothstep(.12,.70,th)*(1.-smoothstep(1.15,1.95,th))*(1.-middle)*(1.-.88*smoothstep(.42,.90,abs(p.x)))*smoothstep(-.25,.30,p.z)*uBeat.x, x=(th+wob)*uBeat.z-uBeat.y;
    h+=e*(cos(x)+.18*cos(x*2.+1.)); g-=(up+vec3(.069*cos(p.x*2.3+uFlow*.21)+.103*cos(p.x*4.7-uFlow*.17+1.),0.,0.))*e*uBeat.z*(sin(x)+.36*sin(x*2.+1.));
  }
  for(int i=0;i<${WAVES};i++){                                    // rings that spread from wherever something touched it
    vec4 v=uWave[i]; if(v.y<1e-5) continue;
    vec3 a=uFrom[i].xyz; float c=dot(p,a), th=acos(clamp(c,-.9999,.9999)); vec3 up=(p*c-a)/max(sqrt(1.-c*c),.02);
    float x=(th-v.x)/v.z, e=exp(-x*x)*v.y*(1.-middle), k=v.w;
    h+=e*cos(x*k); g+=up*e*(-2.*x*cos(x*k)-k*sin(x*k))/v.z;
  }
  if(uVoice.x>1e-5){                                             // a voice shivers outward from the words to the rim
    float c=p.z, th=acos(clamp(c,-.9999,.9999)), m=smoothstep(.55,1.15,th); vec3 up=(p*c-vec3(0.,0.,1.))/max(sqrt(1.-c*c),.02);
    h+=uVoice.x*m*cos(th*15.-uVoice.y); g-=up*uVoice.x*m*15.*sin(th*15.-uVoice.y);
  }
  float d=dot(p,uLean.xyz); h+=uLean.w*(1.5*d*d-.5); g+=uLean.xyz*3.*d*uLean.w;       // the bass leans the whole drop
  o=vec4(g-p*dot(p,g),h);
}`;

  const ORB_V = `#version 300 es
precision highp float;
uniform samplerCube uSurf; uniform mat4 uVP; uniform float uSwell,uBody; in vec3 aP; out vec3 vP,vW;
void main(){ vec3 p=normalize(aP); float h=textureLod(uSurf,p,0.).w*uBody; vP=p; vW=p*(1.+h)*uSwell; gl_Position=uVP*vec4(vW,1.); }`;

  // The room: soft rectangles of light on black. at.xyz points to a lamp, side.w and up.w are its half sizes, lit.w and at.w how softly it ends each way.
  const ROOM_F = `#version 300 es
precision highp float;
uniform mat3 uFace; uniform vec4 uAt[${LAMPS}], uSide[${LAMPS}], uUp[${LAMPS}], uLit[${LAMPS}], uHoop[2], uHoopSize[2];
in vec2 vT; out vec4 o;
void main(){
  vec3 d=normalize(uFace*vec3(vT*2.-1.,1.)), c=vec3(0.);
  for(int i=0;i<${LAMPS};i++){
    float z=dot(d,uAt[i].xyz); if(z<.05) continue;
    vec2 e=vec2(dot(d,uSide[i].xyz),dot(d,uUp[i].xyz))/z, q=abs(e)-vec2(uSide[i].w,uUp[i].w);
    vec2 m=1./(1.+exp(clamp(q/vec2(uLit[i].w,uAt[i].w),-12.,12.)*3.2));
    c+=uLit[i].rgb*m.x*m.y;
  }
  // Two hoops hang behind the drop and light its whole rim: the house light, and your voice, which makes its hoop tremble.
  float t=acos(clamp(-d.z,-1.,1.)), a=atan(d.y,d.x);
  for(int i=0;i<2;i++){ vec4 s=uHoopSize[i]; float w=s.z*(.5*sin(a*3.+s.w)+.3*sin(a*5.-s.w*1.6)+.2*sin(a*9.+s.w*2.6)), q=(abs(t-uHoop[i].w-w)-s.x)/s.y; c+=uHoop[i].rgb/(1.+exp(clamp(q,-12.,12.)*3.2)); }
  o=vec4(c,1.);
}`;

  const ORB_F = `#version 300 es
precision highp float;
uniform samplerCube uSurf,uRoom; uniform sampler2D uPath; uniform vec4 uThread; uniform vec3 uThreadCol, uCam; uniform float uNow,uBump,uBack,uIor,uSplit,uMirror,uFilm,uEdge;
in vec3 vP,vW; out vec4 o;
const int RAYS=12;
// Where the glass squeezes a wide view into one pixel, look at a softer copy of the room. It keeps thin folds clean.
float soften(vec3 d){ return log2(max(length(fwidth(d))*${(192 / (Math.PI / 2)).toFixed(1)},1e-4)); }
// Colour along the spectrum, 0 red to 1 violet. The weights add up to white.
float bump(float x, float w){ x/=w; return exp(-x*x); }
vec3 hue(float x){ return vec3(bump(x-.13,.20)+.32*bump(x-1.02,.14),bump(x-.46,.19),bump(x-.80,.21)); }
// The melody hangs inside the drop as one thread, pitch for height, turning past the front as it is sung.
vec3 thread(vec3 q){
  float s=atan(q.x,q.z)/6.2831853, y=asin(clamp(q.y/uThread.x,-1.,1.)); vec4 a=texture(uPath,vec2(s+uThread.y,.25));
  float e=texture(uPath,vec2(s+uThread.y+.004,.25)).r-texture(uPath,vec2(s+uThread.y-.004,.25)).r;
  float d=abs(y-a.r*uThread.z)/sqrt(1.+pow(e*uThread.z/.0503,2.)), px=fwidth(y)*.8, w=max(.0075,min(px,.05));
  vec2 b=vec2(s*6.2831853*cos(y),y-a.r*uThread.z); float bead=exp(-dot(b,b)/3.4e-4)*1.6+exp(-dot(b,b)/4.0e-3)*.16;     // where the music is now
  return (uThreadCol*a.g*1.5+vec3(1.,.97,.95)*a.a*1.3)*exp(-d*d/(w*w))*.0095/w+mix(uThreadCol,vec3(1.),.6)*bead*uNow;
}
void main(){
  vec3 P=normalize(vP), V=normalize(uCam-vW); vec4 s=texture(uSurf,P);
  float face=max(dot(P,V),0.); s.xyz*=mix(uEdge,1.,smoothstep(.0,.62,face));      // folds flatten out toward the rim
  vec3 N=normalize(P-s.xyz*uBump); float nv=max(dot(N,V),1e-3), f=pow(1.-nv,5.);
  vec3 I=-V, R=reflect(I,N), c=vec3(0.), sum=vec3(0.);
  // One ray off the front and one through the drop for each colour, because every colour bends a little differently.
  vec3 tint=vec3(0.), off=vec3(0.), away=normalize(P-V*dot(P,V)+1e-4);
  vec3 T0=refract(I,N,1./uIor), Q0=normalize(P-T0*2.*dot(P,T0)); vec3 M0=normalize(Q0-textureLod(uSurf,Q0,0.).xyz*uBack), X0=T0+(1.-1./uIor)*M0;
  float lr=soften(R), lt=soften(X0)+.6;
  for(int i=0;i<RAYS;i++){
    float x=(float(i)+.5)/float(RAYS), n=uIor+uSplit*(x-.5); vec3 w=hue(x); sum+=w;
    off+=textureLod(uRoom,R+away*(x-.5)*uFilm,lr).rgb*w;
    vec3 T=refract(I,N,1./n), Q=normalize(P-T*2.*dot(P,T)), M=normalize(Q-textureLod(uSurf,Q,0.).xyz*uBack);
    float ci=dot(T,M), k=1.-n*n*(1.-ci*ci), out1=0.;
    if(k>0.){ float co=sqrt(k); out1=smoothstep(0.,.45,co); tint+=textureLod(uRoom,n*T+(co-n*ci)*M,lt).rgb*w*out1; }
    if(out1<1.){                                                 // too shallow to get out: once more across
      vec3 T2=reflect(T,M), Q2=normalize(Q-T2*2.*dot(Q,T2)); float c2=dot(T2,Q2), k2=1.-n*n*(1.-c2*c2);
      if(k2>0.) tint+=textureLod(uRoom,n*T2+(sqrt(k2)-n*c2)*Q2,lt+1.).rgb*w*(1.-out1)*.8;
    }
  }
  c+=off/sum*(uMirror*smoothstep(.12,.62,face)+.5*f)+tint/sum*(1.-f);
  if(uThread.w>.002){                                             // it hangs still in there, so only a little of the surface shakes it
    vec3 T=refract(I,normalize(mix(P,N,.22)),1./uIor); float b=dot(P,T), e=b*b-1.+uThread.x*uThread.x, m=smoothstep(0.,.05,e);
    if(e>0.) c+=thread(P+T*(-b-sqrt(e)))*m*uThread.w*(1.-f);
  }
  o=vec4(c,1.);
}`;

  // Focus sits on the front of the drop. The further round it curves, the softer it gets.
  const FOCUS = `#version 300 es
precision highp float; uniform sampler2D uT; uniform vec2 uMid; uniform float uRad,uSoft,uPx; uniform vec2 uAsp; in vec2 vT; out vec4 o;
void main(){
  vec2 q=(vT-uMid)*uAsp; float r=length(q)/uRad, z=sqrt(max(0.,1.-r*r)), k=uSoft*uRad*(r<1.?pow(1.-z,1.25):1.);
  if(r>1.35){ o=vec4(0.); return; }
  float px=k*uPx; if(px<.6){ o=vec4(textureLod(uT,vT,0.).rgb,1.); return; }
  float lod=max(0.,log2(px*.42)); vec3 c=vec3(0.); float s=0.;
  for(int i=0;i<28;i++){ float a=float(i)*2.39996, e=sqrt((float(i)+.5)/28.); vec2 d=vec2(cos(a),sin(a))*e*k/uAsp; float w=1.; c+=textureLod(uT,vT+d,lod).rgb*w; s+=w; }
  o=vec4(c/s,1.);
}`;

  // Fine dust along the rim, gold on one side and rose on the other. Most of it only drifts;
  // the rest is let go a little by each note of the arpeggio.
  const DUST_V = `#version 300 es
precision highp float;
uniform mat4 uVP; uniform vec2 uPuff[${PUFFS}]; uniform float uTime,uDust,uShine,uPx; in vec4 aA; in vec4 aB; out vec3 vC; out float vR;
float n(float x){ return sin(x)+.5*sin(x*2.3+1.7)+.25*sin(x*4.1+.6); }
void main(){
  float az=aA.x+.035*n(uTime*.11+aB.x*40.)+.012*n(uTime*.29+aB.y*70.), r=1.+aA.y+.010*n(uTime*.19+aB.z*60.), lit=uDust;
  int g=int(aB.w);
  if(g<${PUFFS}){ vec2 u=uPuff[g]; float t=max(u.x,0.); r+=.10*aB.x*aB.x*(1.-exp(-t*2.6))*u.y*step(0.,aA.y); lit=uDust*.45+u.y*2.2*(1.-exp(-t*45.))*exp(-t*2.8); }
  float tw=.5+.5*sin(uTime*(.9+2.6*aB.y)+aB.z*50.); lit*=.35+1.3*tw*tw*tw;
  gl_Position=uVP*vec4(cos(az)*r,sin(az)*r,aA.z,1.);
  float big=aA.w, size=max(big*.0036,1.05/uPx); gl_PointSize=min(size*uPx*2.,64.); vR=smoothstep(1.6,3.2,big);
  vec3 gold=mix(vec3(1.,.50,.16),vec3(1.,.74,.40),aB.z), rose=mix(vec3(1.,.48,.40),vec3(1.,.70,.74),aB.z);
  vC=mix(gold,rose,smoothstep(-.4,.4,cos(aA.x)))*lit*(.4+uShine)*pow(big*.0036/size,1.4)*mix(1.5,.42,vR);
}`;
  const DUST_F = `#version 300 es
precision highp float; in vec3 vC; in float vR; out vec4 o;
void main(){ float d=length(gl_PointCoord*2.-1.); if(d>1.) discard; float soft=exp(-d*d*3.5)*(1.-d*d), disc=smoothstep(1.,.78,d)*(.72+.28*d); o=vec4(vC*mix(soft*1.7,disc,vR),0.); }`;

  const mul = (a, b) => { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) { let v = 0; for (let k = 0; k < 4; k++) v += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = v; } return o; };
  const unit = v => { const l = Math.hypot(...v) || 1; return v.map(x => x / l); };
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];

  function create(canvas) {
    const g = H.gpu.open(canvas); if (!g) return null; const { gl } = g;
    const P = { surface: g.program(H.gpu.QUAD, SURFACE), room: g.program(H.gpu.QUAD, ROOM_F), orb: g.program(ORB_V, ORB_F, ['aP']), focus: g.program(H.gpu.QUAD, FOCUS), dust: g.program(DUST_V, DUST_F, ['aA', 'aB']) };

    // Two cubes: the surface, and the room around it.
    const AXES = [[[0, 0, -1], [0, -1, 0], [1, 0, 0]], [[0, 0, 1], [0, -1, 0], [-1, 0, 0]], [[1, 0, 0], [0, 0, 1], [0, 1, 0]], [[1, 0, 0], [0, 0, -1], [0, -1, 0]], [[1, 0, 0], [0, -1, 0], [0, 0, 1]], [[-1, 0, 0], [0, -1, 0], [0, 0, -1]]];
    const cube = (size, levels) => {
      const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_CUBE_MAP, t); gl.texStorage2D(gl.TEXTURE_CUBE_MAP, levels, gl.RGBA16F, size, size);
      gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MIN_FILTER, levels > 1 ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR); gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      const faces = AXES.map((a, i) => { const f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_CUBE_MAP_POSITIVE_X + i, t, 0); return { f, w: size, h: size, m: new Float32Array(a.flat()) }; });
      return { t, paint(prog, values) { for (const f of faces) g.fill(prog, f, Object.assign(values, { uFace: f.m })); if (levels > 1) { gl.bindTexture(gl.TEXTURE_CUBE_MAP, t); gl.generateMipmap(gl.TEXTURE_CUBE_MAP); } } };
    };
    const skin = cube(FACE, 1), walls = cube(ROOM, 7);

    // The drop itself: the front half is all that is ever seen.
    const body = (() => {
      const N = 150, v = [], ix = [];
      for (let y = 0; y <= N; y++) for (let x = 0; x <= N * 2; x++) { const t = y / N * 1.75, a = x / (N * 2) * Math.PI * 2; v.push(Math.sin(t) * Math.cos(a), Math.sin(t) * Math.sin(a), Math.cos(t)); }
      const W = N * 2 + 1; for (let y = 0; y < N; y++) for (let x = 0; x < N * 2; x++) { const i = y * W + x; ix.push(i, i + W, i + 1, i + 1, i + W, i + W + 1); }
      const vao = gl.createVertexArray(); gl.bindVertexArray(vao); g.buffer(new Float32Array(v)); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 0, 0); g.buffer(new Uint32Array(ix), gl.ELEMENT_ARRAY_BUFFER); gl.bindVertexArray(null);
      return { vao, n: ix.length };
    })();

    const dust = (() => {
      let seed = 7; const r = () => (seed = (seed * 16807) % 2147483647) / 2147483647, bell = () => r() + r() + r() + r() - 2;
      const v = new Float32Array(DUST * 8);
      for (let i = 0; i < DUST; i++) {
        const right = r() < .5, az = (right ? .10 : Math.PI + .04) + bell() * .46, out = r() < .6 ? -.16 * Math.pow(r(), 1.4) : -Math.log(1 - r() * .985) * .030 - .03;
        v.set([az, out, bell() * .30, .55 + .75 * r() + 4.2 * Math.pow(r(), 16), r(), r(), r(), r() < .55 ? Math.floor(r() * PUFFS) : PUFFS], i * 8);
      }
      const vao = gl.createVertexArray(); gl.bindVertexArray(vao); g.buffer(v); for (let i = 0; i < 2; i++) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 4, gl.FLOAT, false, 32, i * 16); } gl.bindVertexArray(null); return vao;
    })();
    const path = g.texture(H.stage.PATH, 2, { wrapS: gl.REPEAT });

    let W = 0, Hh = 0, scene, soft, bloom;
    function resize(w, h) {
      w = Math.max(16, Math.round(w)); h = Math.max(16, Math.round(h)); if (w === W && h === Hh) return;
      if (scene) [scene, soft, bloom].forEach(t => t.free());
      W = canvas.width = w; Hh = canvas.height = h; scene = g.target(w, h, { mips: true }); soft = g.target(w, h); bloom = g.chain(w, h);
    }

    // `m` is what the music is doing right now, already turned into lamps, waves and amounts.
    function frame(m) {
      g.add(false);
      skin.paint(P.surface, { uFlow: m.flow, uSway: m.sway, uFolds: m.folds, uCalm: m.calm, uWave: m.waves, uFrom: m.from, uLean: m.lean, uSilk: m.silk, uStill: m.still, uPleat: m.pleat, uVoice: m.voice, uBeat: m.beat });
      walls.paint(P.room, { uAt: m.at, uSide: m.side, uUp: m.up, uLit: m.lit, uHoop: m.hoops, uHoopSize: m.hoopSizes });

      const D = 7.2, k = m.radius * 2 / Hh * Math.sqrt(D * D - 1), n = .1, far = 30;       // radius in pixels of the buffer
      const x = m.x / W * 2 - 1, y = 1 - m.y / Hh * 2;
      const pm = [k * Hh / W, 0, 0, 0, 0, k, 0, 0, -x, -y, (far + n) / (n - far), -1, 0, 0, 2 * far * n / (n - far), 0], vm = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, -D, 1];
      const vp = mul(pm, vm);
      if (m.path) { gl.bindTexture(gl.TEXTURE_2D, path); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, H.stage.PATH, 2, gl.RGBA, gl.FLOAT, m.path); }
      g.into(scene, true); gl.enable(gl.CULL_FACE); gl.cullFace(gl.BACK);
      P.orb.set({ uPath: path, uThread: m.thread, uThreadCol: m.threadCol, uNow: m.now, uSurf: skin.t, uRoom: walls.t, uVP: vp, uCam: [0, 0, D], uSwell: m.swell, uBody: m.body, uBump: 1, uBack: m.back, uIor: m.ior, uSplit: m.split, uMirror: m.mirror, uEdge: m.edge, uFilm: m.film });
      gl.bindVertexArray(body.vao); gl.drawElements(gl.TRIANGLES, body.n, gl.UNSIGNED_INT, 0); gl.disable(gl.CULL_FACE);

      gl.bindTexture(gl.TEXTURE_2D, scene.t); gl.generateMipmap(gl.TEXTURE_2D);
      g.fill(P.focus, soft, { uT: scene, uMid: [m.x / W, 1 - m.y / Hh], uAsp: [W / Hh, 1], uRad: m.radius / Hh, uSoft: m.soft, uPx: Hh });
      if (m.dust > .002) { g.into(soft); g.add(true); P.dust.set({ uVP: vp, uPuff: m.puffs, uTime: m.time, uDust: m.dust, uShine: m.shine, uPx: m.radius }); gl.bindVertexArray(dust); gl.drawArrays(gl.POINTS, 0, DUST); }
      const glow = bloom.run(soft, m.spread); g.show(soft, glow, m); gl.bindVertexArray(null);
    }
    return { ready: g.ready, resize, frame, get size() { return [W, Hh]; } };
  }

  // A lamp seen from the drop. It hangs at `az` round the line of sight and `off` away from the viewer, in degrees,
  // with its long side running round the drop. w and h are half sizes, sw and sh how softly it ends each way.
  function lamp(az, off, w, h, sw, sh) {
    const a = az * Math.PI / 180, b = off * Math.PI / 180, c = Math.cos(a), s = Math.sin(a), cb = Math.cos(b), sb = Math.sin(b);
    return { at: [c * sb, s * sb, cb, sh], side: [-s, c, 0, w], up: [c * cb, s * cb, -sb, h], soft: sw };
  }

  /* ---- The staging: which lamp is which track, and what the music does to the drop ---- */

  // Lamps behind the drop are seen through it, so they appear on the far side: `at` is where the light shows on the rim.
  const RIM = {
    drums:  { at: 176, off: 143, w: .56, h: .055, sw: .36, sh: .080, rgb: [1.80, .90, .46] },
    bass:   { at: 214, off: 141, w: .30, h: .045, sw: .28, sh: .075, rgb: [1.70, .66, .36] },
    chords: { at: 330, off: 144, w: .30, h: .045, sw: .28, sh: .075, rgb: [1.60, 1.12, .42] },
    piano:  { at: 92,  off: 137, w: .55, h: .055, sw: .35, sh: .090, rgb: [.05, .40, 1.60] },
    tamb:   { at: 46,  off: 139, w: .35, h: .050, sw: .30, sh: .080, rgb: [.10, .62, 1.70] },
    arp:    { at: 6,   off: 143, w: .50, h: .055, sw: .35, sh: .080, rgb: [.06, .40, 2.00] },
    lead:   { at: 270, off: 145, w: .70, h: .075, sw: .40, sh: .090, rgb: [.50, .50, 1.80] },
  };
  const COOL = [.42, .58, 1.0];                                  // the house light: enough to see that there is glass

  function stage(canvas) {
    const orb = create(canvas); if (!orb) return null;
    const { hear, springs, clamp, mix, smooth } = H.ear;
    const flat = (a, n, k, f) => { const r = new Float32Array(n * k); a.slice(0, n).forEach((v, i) => r.set(f(v), i * k)); return r; };
    const calm = matchMedia('(prefers-reduced-motion: reduce)'), ease = springs(() => calm.matches);
    let flow = 0, time = 0, chord = 0, steps = 0, drift = 0, since = 99; const touches = [], lit = {};

    const shape = st => { const a = st.cw / st.ch; return { play: st.ch / Math.max(H.app && H.app.S.view === 'projector' ? 2.6 : 3.0, 2.52 / a), listen: st.ch / Math.max(2.62, 2.24 / a), x: st.cw / 2, y: st.ch * (a < 1 ? .46 : .475) }; };

    function frame(st, S, dt, path, row) {
      const now = hear(st), k = orb.size[0] / st.cw, size = shape(st), motion = calm.matches ? 0 : S.motion === undefined ? 1 : S.motion;
      const talking = S.phase === 'listen', thinking = S.phase === 'think', humming = S.phase === 'hum';
      const loud = clamp(Object.values(now).reduce((a, t) => a + t.on * Math.min(1, t.env), 0) / 4, 0, 1);
      time += dt * motion; flow += dt * motion * ease('pace', talking ? .35 : .55 + .55 * loud * st.live, 2, dt);

      const listen = ease('listen', talking ? 1 : 0, 4.2, dt), think = ease('think', thinking ? 1 : 0, 5, dt), level = ease('level', clamp(S.push || 0, 0, 1.2), 16, dt), hum = ease('hum', humming ? 1 : 0, 4, dt);
      const e = {}; for (const id in now) e[id] = ease('e-' + id, now[id].on * (.42 + .75 * Math.min(1.3, now[id].env)), id === 'drums' ? 26 : 13, dt);
      // A new track switches its lamp on: it flares, and the glass shivers from that side.
      for (const id in RIM) { const s = now[id].since, fresh = now[id].on > .001 && s < 4 && st.live > .5; e[id] += fresh ? 1.9 * (1 - Math.exp(-s * 9)) * Math.exp(-s * 1.5) * motion : 0; if (fresh && !lit[id] && motion) { const a = RIM[id].at * Math.PI / 180; touches.push({ at: [Math.cos(a) * .92, Math.sin(a) * .92, .39], age: 0 }); } lit[id] = fresh; }
      const any = clamp(Object.values(now).reduce((a, t) => a + t.on, 0), 0, 1);

      // Harmony turns the lamps: every chord has its own angle.
      const c = H.song.CHORDS.indexOf(H.song.chordAt(((st.beat % 16) + 16) % 16)); chord = ease('chord', now.chords.on > .05 && c >= 0 ? [0, 15, -13][c] : 0, 3.2, dt, .8);
      const turn = chord + (st.yaw * 180 / Math.PI + 14) * .9, tip = (st.pitch * 180 / Math.PI - 22) * .5;

      const lamps = [], hang = (az, off, w, h, sw, sh, rgb, g) => { if (g > .002 && lamps.length < LAMPS) lamps.push(Object.assign(lamp(az, clamp(off, 20, 172), w, h, sw, sh), { c: rgb.map(v => v * g) })); };
      const dim = 1 - .62 * listen;
      for (const id in RIM) { const r = RIM[id]; hang(r.at + 180 + turn, r.off, r.w, r.h, r.sw, r.sh, r.rgb, e[id] * .92 * dim); }
      // In front: a low, wide key light that glitters with the arpeggio, and one overhead that the piano plays.
      const key = (.42 + .26 * any + .62 * e.arp + .30 * e.tamb) * (1 - .86 * listen), over = (.34 + .20 * any) * (1 - .7 * listen);
      hang(270 + turn * .12, 64 + tip, .50, .060, .11, .045, [.03, .84, 1.75], 2.5 * key * dim);
      hang(270 + turn * .12, 66 + tip, 1.25, .040, .55, .060, [.05, .10, .95], .9 * key * dim);
      hang(84 + turn * .6, 70 - tip, .85, .16, .40, .16, [.01, .10, 1.25], 1.35 * (over + .5 * e.piano) * dim);
      hang(80 + turn * .6, 66 - tip, .20, .07, .10, .09, [.02, .85, 1.5], (.25 * any + 2.1 * e.piano) * dim);
      hang(180 + turn, 96, .60, .020, .40, .050, [.55, .60, 1.0], (.12 + .25 * e.lead) * dim);
      const white = [1.05, 1.08, 1.2], house = .15 * (1 - .35 * any) * (1 - .6 * listen), said = listen * (.62 + 1.15 * level);
      const hoops = [...COOL.map(v => v * house), .60, ...white.map(v => v * said), .66], hoopSizes = [.05, .11, 0, 0, .062 + .030 * level, .050, .10 * level * motion, time * 2.4];
      if (think > .01) hang(90 - (S.head || 0) * 360, 124, .30, .10, .22, .09, white, 4.4 * think);      // an agent at work: one lamp going round

      // One wave for every kick. The whole stack climbs by one on the beat and glides in between.
      const kick = now.drums.hits.find(n => n.k === 'kick'), thump = kick ? Math.exp(-kick.age * 7) * (1 - Math.exp(-kick.age * 60)) * now.drums.on * st.live * motion : 0;
      if (kick && kick.age < since && st.live > .5 && motion) steps++; since = kick ? kick.age : 99;
      drift += dt * motion * .10 * (1 - .7 * now.drums.on * st.live);
      const climb = (ease('steps', steps, 8.5, dt) + drift) * Math.PI * 2, rings = [];
      for (let i = touches.length - 1; i >= 0; i--) { const t = touches[i]; t.age += dt; if (t.age > 2.4) touches.splice(i, 1); else if (rings.length < WAVES) rings.push([.03 + t.age * 1.25, .022 * smooth(0, .10, t.age) * Math.exp(-t.age * 1.5), .11 + t.age * .06, 2.3, ...t.at, 0]); }

      const b = now.bass, lean = ease('lean', b.pitch === null ? 0 : (b.pitch - 44) / 9, 7, dt), push = ease('push', b.on * Math.min(1, b.env), 9, dt);
      const puffs = now.arp.hits.concat(now.tamb.hits).slice(0, PUFFS).map(n => [n.age, n.v * now.arp.on]);
      const lead = st.tracks.lead, ld = lead ? lead.presence * lead.dim : 0, raw = lead && lead.raw ? 1 - lead.snap : 0, violet = [.50, .23, 1.0], pearl = [.80, .84, .95];

      const at = Math.floor((((st.beat / 16) % 1) + 1) % 1 * H.stage.PATH), line = H.ear.stroke(path), sung = ease('sung', line[at * 4 + 2] * st.live, 14, dt);

      orb.frame({
        radius: ease('radius', talking ? size.listen : size.play, 4.2, dt, .82) * k * (1 + .012 * thump + .02 * level * listen), x: size.x * k, y: size.y * k, swell: 1, time, flow, exposure: st.exposure, feather: st.feather,
        sway: [1.4 + .30 * Math.sin(time * .13), 1.03 + .30 * Math.sin(time * .17 + 1), -1.2 + .30 * Math.sin(time * .11 + 2)], silk: [2.0, .46, 8, .62], pleat: [.45, .30], still: .12, folds: .0215 * (1 + .30 * push) * mix(1, .55, listen) * mix(1, .6, hum) * mix(1, .6, 1 - st.live), calm: Math.max(listen, .55 * hum, .35 * ld),
        voice: [.0045 * level * listen, time * 9], beat: [(.0044 + .0036 * now.drums.on + .0024 * thump) * (1 - .8 * listen), climb, 34], lean: [Math.sin(lean * .9), .25, Math.cos(lean * .9), .016 * push].map((v, i, a) => i < 3 ? v / Math.hypot(a[0], a[1], a[2]) : v), waves: flat(rings, WAVES, 4, r => r.slice(0, 4)), from: flat(rings, WAVES, 4, r => r.slice(4, 8)),
        at: flat(lamps, LAMPS, 4, l => l.at), side: flat(lamps, LAMPS, 4, l => l.side), up: flat(lamps, LAMPS, 4, l => l.up), lit: flat(lamps, LAMPS, 4, l => [...l.c, l.soft]), hoops, hoopSizes,
        body: .4, edge: .3, back: .5, ior: 1.42, split: -.26, mirror: .6, film: .12, soft: .055, spread: .8, bloom: .055,
        path: line, now: sung * (.6 + .5 * e.lead), thread: [.62, st.beat / 16, .092 / row, ld * (1 - listen)], threadCol: violet.map((v, i) => mix(v, pearl[i], raw)),
        dust: ease('dust', .10 + .42 * now.arp.on + .30 * now.tamb.on, 2.5, dt) * (1 - .7 * listen), shine: .35 + .5 * e.tamb + .4 * e.arp, puffs: flat(puffs, PUFFS, 2, p => p),
      });
    }
    return {
      frame, ready: orb.ready, resize: orb.resize, get size() { return orb.size; },
      // Where words go, and how much room they have.
      words(st) { const s = shape(st); return { x: s.x, y: s.y }; },
      touch(x, y, st) { const s = shape(st), r = s.play, dx = (x - s.x) / r, dy = (s.y - y) / r, d = Math.hypot(dx, dy); if (d < 1) touches.push({ at: [dx, dy, Math.sqrt(1 - d * d)], age: 0 }); },
    };
  }

  H.orb = { create, lamp, stage };
})(window.Helium = window.Helium || {});
