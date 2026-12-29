// The light of the ring, for everything that lies flat: strips of glass, notes that glow in them, and the haze around it all.
// The numbers are those of the stage (prototype/js/stage.js), so an instrument looks the same here as on the ring.
(function (H) {
  'use strict';
  const COLUMNS = 1024, ROWS = 16;

  const HEAD = `#version 300 es
precision highp float;
uniform vec4 uView; uniform vec2 uRes; uniform float uDpr, uPpb, uSx, uPos, uSpb, uPace, uLive, uRest, uTime; uniform vec2 uRing;
// Seconds since the needle was at a beat. While a part goes round, it was there one round ago.
float ago(float s){
  float a=uPos-s; if(uRing.y>0.&&s>=uRing.x&&s<uRing.x+uRing.y) a=mod(a,uRing.y);
  return a<0.?1e4:a*uSpb*uPace;
}
float soon(float s){ float a=s-uPos; if(uRing.y>0.&&s>=uRing.x&&s<uRing.x+uRing.y) a=mod(a,uRing.y); return a<0.?0.:exp(-a*uSpb*uPace*3.2)*.5*uLive; }
float inside(float x){ return smoothstep(-.5,.5,x-uView.x)*smoothstep(-.5,.5,uView.x+uView.z-x); }
`;
  const CORNER = `
const vec2 Q[4]=vec2[4](vec2(0.,0.),vec2(1.,0.),vec2(0.,1.),vec2(1.,1.));
vec4 at(vec2 p){ return vec4(p.x/uRes.x*2.-1.,1.-p.y/uRes.y*2.,0.,1.); }
`;

  // A strip of glass. Light leaves it through its edges, and only there.
  const GLASS_V = `${HEAD}${CORNER}
in vec4 aA, aB, aC; out vec2 vP; flat out vec4 vA, vB, vC;
void main(){ vP=aA.xy-2.+Q[gl_VertexID]*(aA.zw+4.); vA=aA; vB=aB; vC=aC; gl_Position=at(vP); }`;
  const GLASS_F = `${HEAD}
uniform sampler2D uLight; uniform float uBox; in vec2 vP; flat in vec4 vA, vB, vC; out vec4 o;
void main(){
  float r=min(vC.w,min(vA.z,vA.w)*.5); vec2 h=vA.zw*.5, q=abs(vP-vA.xy-h)-h+r;
  float d=length(max(q,0.))+min(max(q.x,q.y),0.)-r, in_=clamp(.5-d*uDpr,0.,1.);
  float ends=smoothstep(-4.2,-.7,q.x-r), edge=smoothstep(-4.2,-.7,d)*(1.-ends*(1.-uBox)*step(d,q.x-r+.5)), s=(vP.x-uView.x+uSx)/uPpb, age=ago(s);
  float cover=min(texture(uLight,vec2((vP.x-uView.x)/uView.z,(vC.x+.5)/${ROWS}.)).r,2.4);
  float lit=cover*((2.8*(exp(-age*2.6)+.34*exp(-age*.62))+1.5*exp(-age*5.5))*uLive+uRest)+vC.z;
  float up=1.-(vP.y-vA.y)/vA.w;
  vec3 c=vec3(.66,.74,.90)*(edge*.0080+.0010*up*uBox)+vB.rgb*(edge*.016+.0040*(.4+up))*uBox+vB.rgb*lit*(edge*.085+mix(.0035,.0070,uBox));
  c+=vec3(1.)*vC.y*(edge*.5+.006);
  o=vec4(c*vB.a*in_*inside(vP.x),0.);
}`;

  // A note. How bright it is depends only on how long ago the needle passed this point of it.
  const NOTE_V = `${HEAD}${CORNER}
in vec4 aA, aB, aC, aD; out vec2 vP; flat out vec4 vA, vB, vC, vD;
void main(){
  float m=max(aB.x,aD.y)+1.5; vec2 lo=min(aA.xy,aA.zw)-m, hi=max(aA.xy,aA.zw)+m;
  vP=mix(lo,hi,Q[gl_VertexID]); vA=aA; vB=aB; vC=aC; vD=aD; gl_Position=at(vP);
}`;
  const NOTE_F = `${HEAD}
in vec2 vP; flat in vec4 vA, vB, vC, vD; out vec4 o;
void main(){
  vec2 a=vP-vA.xy, b=vA.zw-vA.xy; float k=clamp(dot(a,b)/max(dot(b,b),1e-6),0.,1.), d=length(a-b*k), r=vB.x;
  float cover=clamp((r-d)*uDpr+.5,0.,1.); if(cover<=0.) discard;
  float nv=sqrt(max(1.-d*d/(r*r),0.)), s=(vP.x-uView.x+uSx)/uPpb, age=ago(s), hit=ago(vD.x);
  float organ=age<200.?vD.z*smoothstep(8.,26.,uPpb):0.;                 // a Leslie you can see turning
  float spin=mix(1.,.60+.40*sin(s*11.9-uTime*13.2)+.16*sin(s*2.6+uTime*2.3),organ*uLive);
  float flash=vB.w*exp(-hit*7.5)*uLive+vD.w;
  float cool=vB.y*(exp(-age*2.6)+.34*exp(-age*.62))*uLive, hot=vB.z*exp(-age*5.5)*uLive+flash*1.1;
  vec3 c=vC.rgb*(cool*spin+uRest*(1.+soon(s)*6.)+flash)*(.24+.76*pow(nv,1.3))+vec3(1.,.965,.94)*hot*pow(nv,2.8)*spin;
  o=vec4(c*vC.a*cover*inside(vP.x),0.);
}`;

  function create(canvas) {
    let g = null; try { g = H.gpu.open(canvas); } catch (e) { return null; } if (!g) return null;
    const { gl } = g, size = 16, glass = g.program(GLASS_V, GLASS_F, ['aA', 'aB', 'aC']), note = g.program(NOTE_V, NOTE_F, ['aA', 'aB', 'aC', 'aD']);
    const list = (vecs) => { let data = new Float32Array(vecs * 4 * 512), n = 0, kept = 0; const vao = gl.createVertexArray(), b = gl.createBuffer(); gl.bindVertexArray(vao); gl.bindBuffer(gl.ARRAY_BUFFER, b); for (let i = 0; i < vecs; i++) { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, 4, gl.FLOAT, false, vecs * 16, i * 16); gl.vertexAttribDivisor(i, 1); } gl.bindVertexArray(null);
      return { clear() { n = 0; }, add(...v) { if ((n + 1) * vecs * 4 > data.length) { const more = new Float32Array(data.length * 2); more.set(data); data = more; } data.set(v, n++ * vecs * 4); }, send() { gl.bindBuffer(gl.ARRAY_BUFFER, b); if (kept < data.length) { gl.bufferData(gl.ARRAY_BUFFER, data.byteLength, gl.DYNAMIC_DRAW); kept = data.length; } if (n) gl.bufferSubData(gl.ARRAY_BUFFER, 0, data, 0, n * vecs * 4); }, draw() { if (n) { gl.bindVertexArray(vao); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, n); } }, get n() { return n; } }; };
    const panes = list(3), notes = list(4), map = new Float32Array(COLUMNS * ROWS * 4), light = g.texture(COLUMNS, ROWS); let scene = null, chain = null, cw = 1, ch = 1, k = 1;
    return {
      size,
      resize(w, h) { cw = w; ch = h; k = Math.min(devicePixelRatio || 1, 2, Math.sqrt(4.4e6 / (w * h))); const W = Math.max(16, Math.round(w * k)), Hh = Math.max(16, Math.round(h * k)); if (canvas.width === W && canvas.height === Hh && scene) return; canvas.width = W; canvas.height = Hh; if (scene) { scene.free(); chain.free(); } scene = g.target(W, Hh); chain = g.chain(W, Hh); },
      begin() { panes.clear(); notes.clear(); map.fill(0); },
      /** A strip of glass: where, what colour, how bright, its row in the light map, how white its edge is, extra light, and how round. */
      pane: (x, y, w, h, rgb, a, row, on = 0, extra = 0, round = 7) => panes.add(x, y, w, h, rgb[0], rgb[1], rgb[2], a, row, on, extra, round),
      /** A note from one point to another: how thick, how it burns, what colour, how bright, when it is struck, whether it turns, extra light. */
      note: (x0, y0, x1, y1, r, look, rgb, a, beat, organ = 0, extra = 0) => notes.add(x0, y0, x1, y1, r, look[0], look[1], look[2], rgb[0], rgb[1], rgb[2], a, beat, 0, organ, extra),
      /** What a note gives to its glass. */
      shed(row, from, to, v) { const o = row * COLUMNS; for (let x = Math.max(0, Math.floor(from * COLUMNS - 3)), z = Math.min(COLUMNS - 1, Math.ceil(to * COLUMNS + 3)); x <= z; x++) { const d = Math.max(0, from * COLUMNS - x, x - to * COLUMNS); map[(o + x) * 4] += Math.exp(-d * d * .16) * v; } },
      end() { panes.send(); notes.send(); gl.bindTexture(gl.TEXTURE_2D, light); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, COLUMNS, ROWS, gl.RGBA, gl.FLOAT, map); },
      frame(o) {
        const u = { uView: o.view, uRes: [cw, ch], uDpr: k, uPpb: o.ppb, uSx: o.sx, uPos: o.pos, uSpb: o.spb, uPace: o.pace, uLive: o.live, uRest: o.rest, uTime: o.time % 1000, uRing: o.ring };
        g.into(scene, true); g.add(true); gl.blendEquation(gl.FUNC_ADD); glass.set({ ...u, uLight: light, uBox: o.box === undefined ? 1 : o.box }); panes.draw();
        gl.blendEquation(gl.MAX); note.set(u); notes.draw(); gl.blendEquation(gl.FUNC_ADD);                         // lines that cross don't add up to white
        g.show(scene, chain.run(scene, .80), { bloom: o.bloom || .16, exposure: o.exposure, time: o.time });
      },
    };
  }

  H.light = { create };
})(window.Helium = window.Helium || {});
