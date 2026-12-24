// The stage: glass, light and a black mirror, drawn with WebGL2 and no library.
//
// Every track is a strip of glass that lies along one curve. Bent all the way round, the strips
// nest into a ring, with pitch standing up as height. Straightened out and turned to face you,
// the same strips are the tracks of a timeline. `unroll` moves between the two.
(function (H) {
  'use strict';

  const TAU = Math.PI * 2;
  const R0 = 0.8;                  // the radius the curve is measured along
  const LW = 384, LH = 8;          // light map: how bright each lane is, at each angle
  const PATH = 1024;               // samples in a drawn line

  // Local space: x right, y away from you, z up, when the ring lies flat. The needle is at the front.
  const CURVE = `
precision highp float;
uniform mat4 uVP; uniform mat3 uRing; uniform vec3 uCam, uLift;
uniform float uU, uLen, uMirror, uDry;
uniform vec2 uFog;                                   // where depth starts to dim, and how fast
uniform vec4 uRip[5];
const float R0=${R0.toFixed(4)};
void curve(float s, float d, out vec2 p, out vec2 n){
  float k=max(1.0-uU,1e-4)/R0, th=k*s*uLen, h=sin(th*.5);
  n=vec2(sin(th),-cos(th));
  p=vec2(sin(th)/k, 2.0*h*h/k - R0*(1.0-uU)) + n*d;
}
float laneScale(float d){ return uLen*mix((R0+d)/R0,1.0,uU); }
void frame(vec2 n, out vec3 W, out vec3 F){          // W runs up the strip, F faces out of it
  float b=uU*1.5707963, sb=sin(b), cb=cos(b);
  W=vec3(-n*sb,cb); F=vec3(n*cb,sb);
}
vec3 place(vec3 q, out float fade){
  vec3 w=uRing*q+uLift; fade=1.0;
  if(uMirror>.5){
    float r=length(w.xz), y=w.y, a=0.0;
    for(int i=0;i<5;i++){ vec4 h=uRip[i]; float x=(r-h.x)/h.z; a+=h.y*sin(x*3.2)*exp(-x*x); }
    w.y=-y+a*.045; w.xz*=1.0+a*.012;
    fade=uDry*exp(-max(y,0.0)*1.55);
  }
  fade*=exp(-max(distance(w,uCam)-uFog.x,0.0)*uFog.y);
  return w;
}
vec3 turn(vec3 n){ n=uRing*n; if(uMirror>.5) n.y=-n.y; return n; }
`;

  const GLASS_V = `#version 300 es
${CURVE}
in vec2 aM; in vec4 aL; in vec4 aC;                  // aL: offset, height, half height, alpha
out vec3 vN,vW; out vec4 vP; out vec3 vS;
uniform float uThick;
float se(float x){ return sign(x)*pow(abs(x),.42); }
void main(){
  vec2 p,n; curve(aM.x,aL.x,p,n); vec3 W,F; frame(n,W,F);
  float c=cos(aM.y), s=sin(aM.y);
  vec3 q=vec3(p,aL.y)+W*se(s)*aL.z+F*se(c)*uThick;
  vec3 N=normalize(W*sign(s)*pow(abs(s),1.6)/aL.z*uThick*2.+F*sign(c)*pow(abs(c),1.6));
  float fade; vec3 w=place(q,fade);
  vN=turn(N); vW=w; vS=vec3(aM.x,aC.w,se(s));
  float ends=mix(1.0, smoothstep(.5,.494,abs(aM.x)), smoothstep(.5,1.0,uU));
  vP=vec4(aL.w*ends,c,fade,0.);
  gl_Position=uVP*vec4(w,1.);
}`;
  const GLASS_F = `#version 300 es
precision highp float;
uniform sampler2D uLight; uniform vec3 uCam; uniform float uSheen,uU;
in vec3 vN,vW; in vec4 vP; in vec3 vS; out vec4 o;
vec3 lane(float i){ return texture(uLight,vec2(vS.x+.5,(i+.5)/${LH}.)).rgb; }
void main(){
  vec3 N=normalize(vN),V=normalize(uCam-vW);
  float nv=abs(dot(N,V)), f=pow(1.-nv,4.);
  vec3 R=reflect(-V,N);
  float key=pow(max(dot(R,normalize(vec3(-.35,.88,.30))),0.),40.);
  float fil=pow(max(dot(R,normalize(vec3(.85,.35,-.25))),0.),24.);
  vec3 own=lane(vS.y), a=lane(vS.y-1.), b=lane(vS.y+1.);
  float edge=smoothstep(.86,.985,abs(vS.z));                  // light leaves glass through its edges
  vec3 c=vec3(.66,.74,.90)*(f*.030+key*.085+fil*.035+edge*.0075)*uSheen;
  c+=own*(edge*.085+f*.040+.0035);
  c+=(a+b)*(edge*.018+f*.022);
  o=vec4(c*vP.x*vP.z,0.);
}`;

  // Notes. Light starts at the needle and cools as it turns away, so brightness is only a question of
  // how long ago this point passed under it. A new track is therefore written, not faded in.
  const NOTE_V = `#version 300 es
${CURVE}
in vec2 aM; in vec4 aA; in vec4 aB; in vec4 aC; in vec4 aE;
out vec3 vN,vW,vC; out vec4 vP,vE; out float vS;
void main(){
  float rad=aB.x, sc=laneScale(aA.z), hl=aA.y*sc, body=max(hl-rad,0.);
  float ax=abs(aM.x), sg=aM.x<0.?-1.:1.;
  float e=clamp((ax-.6)/.4,0.,1.), an=e*1.5707963;
  float along=ax<.6?body*(ax/.6):body+rad*sin(an);
  float s=aA.x+sg*along/sc;
  vec2 p,n; curve(s,aA.z,p,n); vec3 W,F; frame(n,W,F);
  vec3 N=W*cos(aM.y)+F*sin(aM.y), T=vec3(-n.y,n.x,0.)*sg;
  float fade; vec3 w=place(vec3(p,aA.w)+W*aB.y+N*rad*cos(an),fade);
  vN=turn(normalize(N*cos(an)+T*sin(an))); vW=w; vC=aC.rgb; vS=s;
  vP=vec4(aB.z,aB.w,aC.w,fade); vE=aE;
  gl_Position=uVP*vec4(w,1.);
}`;
  const NOTE_F = `#version 300 es
precision highp float;
uniform vec3 uCam; uniform float uTime,uNeedle,uLoop,uRest,uLive,uU;
in vec3 vN,vW,vC; in vec4 vP,vE; in float vS; out vec4 o;
void main(){
  float age=fract(uNeedle-vS)*uLoop;                   // seconds since this point was under the needle
  if(uU>.002&&abs(vS)>.5) discard;                     // a note across the seam is drawn at both ends
  float since=abs(vP.y), seen=1.-smoothstep(since-.02,since+.02,age);     // not written yet
  if(vP.y<0.) seen=1.-seen;                            // or an old take, not yet written over
  float nv=abs(dot(normalize(vN),normalize(uCam-vW)));
  float ring=age<vP.z?1.:0.;                           // organ: a Leslie you can see turning
  float spin=mix(1.,.60+.40*sin(vS*190.-uTime*13.2)+.16*sin(vS*41.+uTime*2.3),ring*vE.w);
  float cool=vE.x*(exp(-age*2.6)+.34*exp(-age*.62))*uLive;
  float hot=vE.y*exp(-age*5.5)*uLive+vP.x*1.1;
  float ahead=exp(-(uLoop-age)*3.2)*.5*uLive;          // it warms just before it arrives
  vec3 c=vC*(cool*spin+uRest*vE.z*(1.+ahead*6.)+vP.x)*(.24+.76*pow(nv,1.3));
  c+=vec3(1.,.965,.94)*hot*pow(nv,2.8)*spin;
  o=vec4(c*seen*vP.w*vE.z,0.);
}`;

  const LINE_V = `#version 300 es
${CURVE}
uniform sampler2D uPath; uniform vec4 uLine; uniform float uPhase, uRow, uFlatAxis;
in vec2 aM; out vec3 vN,vW; out vec4 vP;
vec4 at(float s){ return texture(uPath,vec2(fract(s+uPhase),uRow)); }
vec3 pos(float s, out vec3 S){
  vec2 p,n; curve(s,uLine.x,p,n); vec3 W,F; frame(n,W,F);
  vec3 ax=mix(W,vec3(n,0.),uFlatAxis); S=mix(F,vec3(0.,0.,1.),uFlatAxis);
  return vec3(p,uLine.y)+ax*at(s).r;
}
void main(){
  vec4 a=at(aM.x); vec3 S,S1,S2; float ds=.0014;
  vec3 q=pos(aM.x,S), T=normalize(pos(aM.x+ds,S1)-pos(aM.x-ds,S2)), B=normalize(cross(S,T));
  vec3 N=B*cos(aM.y)+S*sin(aM.y);
  float fade; vec3 w=place(q+N*uLine.z*(.22+.78*a.b),fade);
  vN=turn(N); vW=w; vP=vec4(a.g,a.a,fade,aM.x);
  gl_Position=uVP*vec4(w,1.);
}`;
  const LINE_F = `#version 300 es
precision highp float;
uniform vec3 uCam, uCol; uniform float uGain;
in vec3 vN,vW; in vec4 vP; out vec4 o;
void main(){
  float nv=abs(dot(normalize(vN),normalize(uCam-vW)));
  o=vec4((uCol*vP.x*(.25+.75*nv)+vec3(1.,.965,.94)*vP.y*pow(nv,2.4))*uGain*vP.z,0.);
}`;

  // The floor: black water. Each kick sends one ripple across it.
  const POOL_V = `#version 300 es
precision highp float; uniform mat4 uVP; in vec2 aM; out vec2 vQ;
void main(){ vQ=aM*7.; gl_Position=uVP*vec4(vQ.x,0.,vQ.y,1.); }`;
  const POOL_F = `#version 300 es
precision highp float;
uniform vec4 uRip[5]; uniform vec3 uRipCol,uGlow; uniform float uDry; uniform vec3 uCam;
in vec2 vQ; out vec4 o;
void main(){
  float r=length(vQ); vec3 c=vec3(0.);
  vec3 V=uCam-vec3(vQ.x,0.,vQ.y); float g=length(V.xz)/max(length(V),1e-3);      // brighter at a grazing angle
  float front=dot(vQ/max(r,1e-4),normalize(uCam.xz+vec2(0.,1e-4)));               // 1 under the needle, -1 behind
  float lit=(.16+.84*exp((front-1.)*1.5))*exp(-max(r-1.,0.)*.42);
  for(int i=0;i<5;i++){ vec4 h=uRip[i]; if(h.y>.001){ float x=(r-h.x)/h.z; c+=uRipCol*h.y*lit*(exp(-x*x*3.)+.16*exp(-pow((x+2.4)*1.1,2.))); } }
  c+=uGlow*exp(-r*r*.75);
  o=vec4(c*g*uDry,0.);
}`;

  const SPARK_V = `#version 300 es
${CURVE}
in vec4 aP; in vec4 aC; uniform float uDpr; out vec3 vC;
void main(){
  vec3 w=aP.xyz; float fade=1.;
  if(uMirror>.5){ fade=uDry*exp(-w.y*1.55); w.y=-w.y; }
  vC=aC.rgb*fade; gl_Position=uVP*vec4(w,1.);
  gl_PointSize=clamp(aP.w*uDpr*(6./gl_Position.w),1.,14.);
}`;
  const SPARK_F = `#version 300 es
precision highp float; in vec3 vC; out vec4 o;
void main(){ vec2 q=gl_PointCoord*2.-1.; float d=dot(q,q); if(d>1.) discard; o=vec4(vC*(1.-d)*(1.-d),0.); }`;

  const QUAD_V = `#version 300 es
in vec2 aM; out vec2 vT; void main(){ vT=aM*.5+.5; gl_Position=vec4(aM,0.,1.); }`;
  const DOWN_F = `#version 300 es
precision highp float; uniform sampler2D uT; uniform vec2 uTx; in vec2 vT; out vec4 o;
vec3 s(float x,float y){ return min(texture(uT,vT+vec2(x,y)*uTx).rgb,vec3(40.)); }
void main(){
  vec3 a=s(-2.,2.),b=s(0.,2.),c=s(2.,2.),d=s(-2.,0.),e=s(0.,0.),f=s(2.,0.),g=s(-2.,-2.),h=s(0.,-2.),i=s(2.,-2.);
  vec3 j=s(-1.,1.),k=s(1.,1.),l=s(-1.,-1.),m=s(1.,-1.);
  o=vec4(e*.125+(a+c+g+i)*.03125+(b+d+f+h)*.0625+(j+k+l+m)*.125,1.);
}`;
  const UP_F = `#version 300 es
precision highp float; uniform sampler2D uT; uniform vec2 uTx; uniform float uW; in vec2 vT; out vec4 o;
void main(){
  vec3 r=vec3(0.); const float w[3]=float[3](1.,2.,1.);
  for(int y=0;y<3;y++)for(int x=0;x<3;x++) r+=texture(uT,vT+vec2(float(x)-1.,float(y)-1.)*uTx).rgb*w[x]*w[y];
  o=vec4(r/16.*uW,1.);
}`;
  const LAY_F = `#version 300 es
precision highp float; uniform sampler2D uT,uB; uniform vec2 uMix; in vec2 vT; out vec4 o;
void main(){ o=vec4(texture(uT,vT).rgb*uMix.x+texture(uB,vT).rgb*uMix.y,0.); }`;
  const FINAL_F = `#version 300 es
precision highp float; uniform sampler2D uT,uB; uniform float uBloom,uExp,uSeed,uEdge; uniform vec2 uRes; in vec2 vT; out vec4 o;
float h(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
void main(){
  vec3 c=(texture(uT,vT).rgb+texture(uB,vT).rgb*uBloom)*uExp;
  vec2 e=smoothstep(0.,uEdge+1e-4,vT)*smoothstep(0.,uEdge+1e-4,1.-vT); c*=e.x*e.y;      // on a wall, the picture has no edge
  float l=max(c.r,max(c.g,c.b));
  c=mix(c,vec3(l),smoothstep(1.4,10.,l)*.6);            // very hot light bleaches toward white, as film does
  c=1.-exp(-c);
  c=mix(c*12.92,1.055*pow(max(c,1e-5),vec3(1./2.4))-.055,step(.0031308,c));
  c+=(h(vT*uRes+uSeed)+h(vT*uRes*1.31+uSeed*1.7)-1.)/255.*1.15;   // dither, so black rolls off without bands
  o=vec4(c,1.);
}`;

  const mul = (a, b) => {
    const o = new Float32Array(16);
    for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) { let v = 0; for (let k = 0; k < 4; k++) v += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = v; }
    return o;
  };

  function create(canvas, opts) {
    const gl = canvas.getContext('webgl2', { antialias: false, alpha: false, powerPreference: 'high-performance', preserveDrawingBuffer: !!(opts && opts.keep) });
    if (!gl) return null;
    if (!gl.getExtension('EXT_color_buffer_float') && !gl.getExtension('EXT_color_buffer_half_float')) return null;
    try { if (matchMedia('(color-gamut: p3)').matches) gl.drawingBufferColorSpace = 'display-p3'; } catch (e) { /* stays sRGB */ }

    const sh = (t, s) => {
      const x = gl.createShader(t); gl.shaderSource(x, s); gl.compileShader(x);
      if (!gl.getShaderParameter(x, gl.COMPILE_STATUS)) throw new Error('shader: ' + gl.getShaderInfoLog(x));
      return x;
    };
    const prog = (v, f, attrs) => {
      const p = gl.createProgram();
      gl.attachShader(p, sh(gl.VERTEX_SHADER, v)); gl.attachShader(p, sh(gl.FRAGMENT_SHADER, f));
      attrs.forEach((a, i) => gl.bindAttribLocation(p, i, a)); gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error('link: ' + gl.getProgramInfoLog(p));
      const u = {}, n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS);
      for (let i = 0; i < n; i++) { const a = gl.getActiveUniform(p, i); u[a.name.replace('[0]', '')] = gl.getUniformLocation(p, a.name); }
      return { p, u };
    };
    const P = {
      glass: prog(GLASS_V, GLASS_F, ['aM', 'aL', 'aC']), note: prog(NOTE_V, NOTE_F, ['aM', 'aA', 'aB', 'aC', 'aE']),
      line: prog(LINE_V, LINE_F, ['aM']), pool: prog(POOL_V, POOL_F, ['aM']), spark: prog(SPARK_V, SPARK_F, ['aP', 'aC']),
      down: prog(QUAD_V, DOWN_F, ['aM']), up: prog(QUAD_V, UP_F, ['aM']), lay: prog(QUAD_V, LAY_F, ['aM']), final: prog(QUAD_V, FINAL_F, ['aM']),
    };

    function tube(xs, m) {                              // `xs` along it, `m` points around it
      const v = [], ix = [], w = m + 1;
      for (const x of xs) for (let j = 0; j <= m; j++) v.push(x, j / m * TAU);
      for (let i = 0; i < xs.length - 1; i++) for (let j = 0; j < m; j++) { const a = i * w + j; ix.push(a, a + w, a + 1, a + 1, a + w, a + w + 1); }
      return { v: new Float32Array(v), ix: new Uint32Array(ix) };
    }
    const range = (n, a, b) => Array.from({ length: n + 1 }, (_, i) => a + (b - a) * i / n);
    const capsule = body => [...range(5, -1, -.6), ...range(body, -.6, .6).slice(1), ...range(5, .6, 1).slice(1)];
    const buf = (data, target = gl.ARRAY_BUFFER, use = gl.STATIC_DRAW) => { const b = gl.createBuffer(); gl.bindBuffer(target, b); gl.bufferData(target, data, use); return b; };
    function mesh(g, inst) {
      const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
      buf(g.v); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
      buf(g.ix, gl.ELEMENT_ARRAY_BUFFER);
      let ib = null;
      if (inst) {
        ib = buf(inst.max * inst.vecs * 16, gl.ARRAY_BUFFER, gl.DYNAMIC_DRAW);
        for (let i = 0; i < inst.vecs; i++) { gl.enableVertexAttribArray(i + 1); gl.vertexAttribPointer(i + 1, 4, gl.FLOAT, false, inst.vecs * 16, i * 16); gl.vertexAttribDivisor(i + 1, 1); }
      }
      gl.bindVertexArray(null);
      return { vao, n: g.ix.length, ib };
    }
    const NS = 1024, NL = 128, SP = 320;
    const M = {
      glass: mesh(tube(range(360, -.5, .5), 20), { max: 12, vecs: 2 }),
      short: mesh(tube(capsule(4), 8), { max: NS, vecs: 4 }),
      long: mesh(tube(capsule(110), 8), { max: NL, vecs: 4 }),
      line: mesh(tube(range(1100, -.5, .5), 8)),
    };
    const quad = (() => { const v = gl.createVertexArray(); gl.bindVertexArray(v); buf(new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1])); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0); gl.bindVertexArray(null); return v; })();
    const spark = (() => {
      const v = gl.createVertexArray(); gl.bindVertexArray(v); const b = buf(SP * 32, gl.ARRAY_BUFFER, gl.DYNAMIC_DRAW);
      for (let i = 0; i < 2; i++) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 4, gl.FLOAT, false, 32, i * 16); }
      gl.bindVertexArray(null); return { v, b };
    })();

    const tex = (w, h, ifmt, type, wrapS) => {
      const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); gl.texImage2D(gl.TEXTURE_2D, 0, ifmt, w, h, 0, gl.RGBA, type, null);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, wrapS || gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      return t;
    };
    const light = new Float32Array(LW * LH * 4), lightTex = tex(LW, LH, gl.RGBA16F, gl.FLOAT, gl.REPEAT);
    const path = new Float32Array(PATH * 2 * 4), pathTex = tex(PATH, 2, gl.RGBA16F, gl.FLOAT, gl.REPEAT);  // row 0 the melody, row 1 the live voice: offset, light, width, heat

    let W = 0, Hh = 0, scene = null, ms = null, msFb = null, mips = [];
    const target = (w, h) => {
      const t = tex(w, h, gl.RGBA16F, gl.HALF_FLOAT), f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); return { t, f, w, h };
    };
    function resize(w, h) {
      w = Math.max(16, Math.round(w)); h = Math.max(16, Math.round(h));
      if (w === W && h === Hh) return;
      if (scene) { [scene, ...mips].forEach(m => { gl.deleteTexture(m.t); gl.deleteFramebuffer(m.f); }); gl.deleteRenderbuffer(ms); gl.deleteFramebuffer(msFb); mips = []; }
      W = w; Hh = h; canvas.width = w; canvas.height = h; scene = target(w, h);
      const s = gl.getInternalformatParameter(gl.RENDERBUFFER, gl.RGBA16F, gl.SAMPLES), n = s && s.length ? Math.min(4, s[0]) : 0;
      ms = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, ms); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, n, gl.RGBA16F, w, h);
      msFb = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, msFb); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, ms);
      for (let i = 0, a = w >> 1, b = h >> 1; i < 7 && a > 4 && b > 4; i++, a >>= 1, b >>= 1) mips.push(target(a, b));
    }

    let view = null;
    // Where a point lands on screen, in CSS pixels: s along the curve, d across it, z up, row up the strip.
    function project(s, d, z, row) {
      if (!view) return { x: 0, y: 0 };
      const { u, len, ring, lift, vp, cw, ch } = view;
      const k = Math.max(1 - u, 1e-4) / R0, th = k * s * len, h = Math.sin(th / 2), nx = Math.sin(th), ny = -Math.cos(th), b = u * Math.PI / 2, r = row || 0;
      const q = [nx / k + nx * d - nx * Math.sin(b) * r, 2 * h * h / k - R0 * (1 - u) + ny * d - ny * Math.sin(b) * r, (z || 0) + Math.cos(b) * r];
      const w = [0, 1, 2].map(i => ring[i] * q[0] + ring[3 + i] * q[1] + ring[6 + i] * q[2] + lift[i]);
      const c = i => vp[i] * w[0] + vp[4 + i] * w[1] + vp[8 + i] * w[2] + vp[12 + i];
      return { x: (c(0) / c(3) * .5 + .5) * cw, y: (.5 - c(1) / c(3) * .5) * ch, w };
    }

    const packS = new Float32Array(NS * 16), packL = new Float32Array(NL * 16), packG = new Float32Array(12 * 8), cover = new Float32Array(LW * LH);

    function camera(f) {
      const cw = f.cw, ch = f.ch, fov = 24 * Math.PI / 180, t = 1 / Math.tan(fov / 2), D = f.visible / 2 * t / f.zoom, near = .1, far = 60;
      const cp = Math.cos(f.pitch), sp = Math.sin(f.pitch), cy = Math.cos(f.yaw), sy = Math.sin(f.yaw), T = f.target;
      const eye = [T[0] + D * cp * sy, T[1] + D * sp, T[2] + D * cp * cy];
      const z = [cp * sy, sp, cp * cy], x = [cy, 0, -sy], y = [-sp * sy, cp, -sp * cy];
      const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
      const vm = new Float32Array([x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dot(x, eye), -dot(y, eye), -dot(z, eye), 1]);
      const pm = new Float32Array([t * ch / cw, 0, 0, 0, 0, t, 0, 0, 0, 0, (far + near) / (near - far), -1, 0, 0, 2 * far * near / (near - far), 0]);
      if (f.shift) { pm[8] = -f.shift[0] * 2; pm[9] = f.shift[1] * 2; }          // slide the picture without turning the camera
      const c = Math.cos(f.stand), s = Math.sin(f.stand);
      const ring = new Float32Array([1, 0, 0, 0, s, -c, 0, c, s]);                // lying flat at 0, facing you at a quarter turn
      return { vp: mul(pm, vm), eye, ring, dist: D };
    }

    function look(f) {
      const cam = camera(f);
      view = { u: f.unroll, len: f.len, ring: cam.ring, lift: f.lift, vp: cam.vp, cw: f.cw, ch: f.ch };
      return cam;
    }

    // One frame. `f` is a plain description of what to draw; nothing here knows about music.
    function frame(f) {
      const cam = look(f);

      light.fill(0); cover.fill(0); let ns = 0, nl = 0;
      for (let i = 0; i < f.count; i++) {
        const o = i * 16, nt = f.notes, s = nt[o], hl = nt[o + 1], lane = nt[o + 15] | 0;
        const isLong = hl > .04 && nl < NL; if (!isLong && ns >= NS) continue;
        const dst = isLong ? packL : packS, k = (isLong ? nl++ : ns++) * 16;
        for (let j = 0; j < 16; j++) dst[k + j] = nt[o + j];
        dst[k + 15] = 1;
        if (nt[o + 7] < 0) continue;
        const a = Math.floor((s - hl + .5) * LW - 2), b = Math.ceil((s + hl + .5) * LW + 2), w = nt[o + 14] * (.6 + nt[o + 6]);
        for (let x = a; x <= b; x++) { const dd = Math.max(0, Math.abs((x + .5) / LW - .5 - s) - hl) * LW; cover[lane * LW + ((x % LW) + LW) % LW] += Math.exp(-dd * dd * .4) * w; }
      }
      for (const l of f.lanes) {
        const e = l.look;
        for (let x = 0; x < LW; x++) {
          const cv = Math.min(2.4, cover[l.i * LW + x]); if (!cv) continue;
          const fr = f.needle - ((x + .5) / LW - .5), age = (fr - Math.floor(fr)) * f.loop;
          if (age > l.since) continue;
          const v = cv * ((e.cool * (Math.exp(-age * 2.6) + .34 * Math.exp(-age * .62)) + e.hot * .8 * Math.exp(-age * 5.5)) * f.live + f.rest), p = (l.i * LW + x) * 4;
          light[p] += l.rgb[0] * v; light[p + 1] += l.rgb[1] * v; light[p + 2] += l.rgb[2] * v;
        }
      }
      if (f.lead) for (let x = 0; x < LW; x++) {
        const lp = (x + .5) / LW - .5 + f.phase, pi = Math.floor((lp - Math.floor(lp)) * PATH) * 4, g = (path[pi + 1] + path[pi + 3]) * f.lead.gain, p = (f.lead.lane * LW + x) * 4;
        for (let c = 0; c < 3; c++) light[p + c] += f.lead.rgb[c] * g;
      }
      gl.bindTexture(gl.TEXTURE_2D, lightTex); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, LW, LH, gl.RGBA, gl.FLOAT, light);
      gl.bindTexture(gl.TEXTURE_2D, pathTex); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, PATH, 2, gl.RGBA, gl.FLOAT, path);

      f.lanes.forEach((l, i) => packG.set([l.d, l.z, l.half, l.alpha, l.rgb[0], l.rgb[1], l.rgb[2], l.i], i * 8));
      const up = (b, d, n) => { if (n) { gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferSubData(gl.ARRAY_BUFFER, 0, d, 0, n); } };
      up(M.glass.ib, packG, f.lanes.length * 8); up(M.short.ib, packS, ns * 16); up(M.long.ib, packL, nl * 16);
      const sparks = Math.min(SP, f.sparkCount || 0); up(spark.b, f.sparks, sparks * 8);

      gl.bindFramebuffer(gl.FRAMEBUFFER, msFb); gl.viewport(0, 0, W, Hh); gl.clearColor(0, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT);
      gl.disable(gl.DEPTH_TEST); gl.disable(gl.CULL_FACE); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE);
      const bind = (unit, t) => { gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, t); };
      const use = (pr, mirror) => {
        gl.useProgram(pr.p); const u = pr.u;
        gl.uniformMatrix4fv(u.uVP, false, cam.vp);
        if (u.uRing) gl.uniformMatrix3fv(u.uRing, false, cam.ring);
        if (u.uCam) gl.uniform3fv(u.uCam, cam.eye);
        if (u.uLift) gl.uniform3fv(u.uLift, f.lift);
        if (u.uU) gl.uniform1f(u.uU, f.unroll);
        if (u.uLen) gl.uniform1f(u.uLen, f.len);
        if (u.uMirror) gl.uniform1f(u.uMirror, mirror);
        if (u.uDry) gl.uniform1f(u.uDry, f.wet);
        if (u.uFog) gl.uniform2f(u.uFog, cam.dist - 1, f.fog || 0);
        if (u.uRip) gl.uniform4fv(u.uRip, f.ripples);
        return u;
      };

      const layers = mir => {
        let u = use(P.glass, mir); bind(0, lightTex); gl.uniform1i(u.uLight, 0); gl.uniform1f(u.uSheen, f.sheen); gl.uniform1f(u.uThick, f.thick);
        if (f.lanes.length) { gl.bindVertexArray(M.glass.vao); gl.drawElementsInstanced(gl.TRIANGLES, M.glass.n, gl.UNSIGNED_INT, 0, f.lanes.length); }
        u = use(P.note, mir); gl.uniform1f(u.uTime, f.time); gl.uniform1f(u.uNeedle, f.needle); gl.uniform1f(u.uLoop, f.loop); gl.uniform1f(u.uRest, f.rest); gl.uniform1f(u.uLive, f.live);
        if (ns) { gl.bindVertexArray(M.short.vao); gl.drawElementsInstanced(gl.TRIANGLES, M.short.n, gl.UNSIGNED_INT, 0, ns); }
        if (nl) { gl.bindVertexArray(M.long.vao); gl.drawElementsInstanced(gl.TRIANGLES, M.long.n, gl.UNSIGNED_INT, 0, nl); }
        u = use(P.line, mir); bind(0, pathTex); gl.uniform1i(u.uPath, 0); gl.bindVertexArray(M.line.vao);
        for (const [ln, row, phase, axis] of [[f.lead, .25, f.phase, 0], [f.voice, .75, .5, 1]]) if (ln && ln.gain > .001) {
          gl.uniform4f(u.uLine, ln.d, ln.z, ln.rad, 0); gl.uniform1f(u.uPhase, phase); gl.uniform1f(u.uRow, row); gl.uniform1f(u.uFlatAxis, axis);
          gl.uniform3fv(u.uCol, ln.rgb); gl.uniform1f(u.uGain, ln.gain); gl.drawElements(gl.TRIANGLES, M.line.n, gl.UNSIGNED_INT, 0);
        }
        if (sparks) { u = use(P.spark, mir); gl.uniform1f(u.uDpr, W / f.cw); gl.bindVertexArray(spark.v); gl.drawArrays(gl.POINTS, 0, sparks); }
      };
      const resolve = () => {
        gl.bindFramebuffer(gl.READ_FRAMEBUFFER, msFb); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, scene.f);
        gl.blitFramebuffer(0, 0, W, Hh, 0, 0, W, Hh, gl.COLOR_BUFFER_BIT, gl.NEAREST);
      };
      const down = n => {
        gl.disable(gl.BLEND); gl.bindVertexArray(quad); gl.useProgram(P.down.p); gl.uniform1i(P.down.u.uT, 0);
        let src = scene;
        for (const m of mips.slice(0, n)) { gl.bindFramebuffer(gl.FRAMEBUFFER, m.f); gl.viewport(0, 0, m.w, m.h); bind(0, src.t); gl.uniform2f(P.down.u.uTx, 1 / src.w, 1 / src.h); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); src = m; }
      };
      const back = (n, w) => {
        gl.useProgram(P.up.p); gl.uniform1i(P.up.u.uT, 0); gl.enable(gl.BLEND);
        for (let i = n - 1; i > 0; i--) { const a = mips[i], b = mips[i - 1]; gl.bindFramebuffer(gl.FRAMEBUFFER, b.f); gl.viewport(0, 0, b.w, b.h); bind(0, a.t); gl.uniform2f(P.up.u.uTx, 1 / a.w, 1 / a.h); gl.uniform1f(P.up.u.uW, w); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); }
      };

      // Water is never a perfect mirror. The reflection is drawn alone, softened, then laid under the real thing.
      if (f.wet > .004) {
        layers(1); resolve();
        const n = Math.min(mips.length, Math.max(2, Math.round(Math.log2(Hh / 150)))), soft = .8;
        down(n); back(n, soft);
        gl.bindFramebuffer(gl.FRAMEBUFFER, msFb); gl.viewport(0, 0, W, Hh); gl.clear(gl.COLOR_BUFFER_BIT); gl.enable(gl.BLEND);
        gl.useProgram(P.lay.p); bind(0, scene.t); bind(1, mips[0].t); gl.uniform1i(P.lay.u.uT, 0); gl.uniform1i(P.lay.u.uB, 1);
        gl.uniform2f(P.lay.u.uMix, f.gloss, (1 - f.gloss) * (1 - soft) / (1 - Math.pow(soft, n))); gl.bindVertexArray(quad); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        const u = use(P.pool, 0); gl.uniform3fv(u.uRipCol, f.rippleCol); gl.uniform3fv(u.uGlow, f.glow); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
      }
      layers(0); resolve();

      // Bloom: halve seven times, then add back on the way up. This is most of what reads as neon.
      down(mips.length); back(mips.length, f.spread);
      gl.disable(gl.BLEND); gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, W, Hh);
      gl.useProgram(P.final.p); bind(0, scene.t); bind(1, mips[0].t); const u = P.final.u;
      gl.uniform1i(u.uT, 0); gl.uniform1i(u.uB, 1); gl.uniform1f(u.uBloom, f.bloom); gl.uniform1f(u.uExp, f.exposure); gl.uniform1f(u.uEdge, f.feather || 0); gl.uniform1f(u.uSeed, (f.time * 7.13) % 61); gl.uniform2f(u.uRes, W, Hh);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); gl.bindVertexArray(null);
    }

    return { gl, frame, look, resize, project, path, PATH, get size() { return [W, Hh]; } };
  }

  H.stage = { create, R0, PATH };
})(window.Helium = window.Helium || {});
