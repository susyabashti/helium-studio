// Pixel: the song as a sky in pixel art, where one loop of the music is one day.
// A minor chord is night, a major seventh is dawn, a plain major chord is the last golden hour. On every new chord the moon or sun changes
// shape, and the new light runs outward from it, pixel by pixel. The picture has seven colours at a time. Everything between them is dither.
(function (H) {
  'use strict';
  const STARS = 40, LINKS = 16, KICKS = 4, SWELLS = 6, BARS = 48;

  // The drawing, one texel for every pixel of the picture: how bright, how far the new light has come, how large the pixel is.
  const SCENE = `#version 300 es
precision highp float;
uniform vec4 uGrid,uDisc,uAir[2],uWave,uLine,uHead; uniform vec3 uKick[${KICKS}],uStar[${STARS}],uClap; uniform vec4 uLink[${LINKS}],uKeys; uniform vec2 uSwell[${SWELLS}]; uniform float uTrace[${LINKS}],uBars[${BARS}],uFront,uTime,uListen,uFlap,uBirds,uBass,uShift; uniform sampler2D uPath; out vec4 o;
uint mixed(uint v){ uint s=v*747796405u+2891336453u, w=((s>>((s>>28u)+4u))^s)*277803737u; return (w>>22u)^w; }
float rnd(int a,int b,int k){ return float(mixed(uint(a+8192)+mixed(uint(b+8192)+mixed(uint(k)))))/4294967295.; }
float noise(vec2 p,int k){ vec2 i=floor(p), f=p-i; f=f*f*(3.-2.*f); ivec2 c=ivec2(i); return mix(mix(rnd(c.x,c.y,k),rnd(c.x+1,c.y,k),f.x),mix(rnd(c.x,c.y+1,k),rnd(c.x+1,c.y+1,k),f.x),f.y); }
// A bank of clouds: four rows of round heads, one in front of the other, each lit from where the disc stands. x is light, y is whether there is cloud.
vec2 bank(vec2 p,float slide,float foot,float tall,float size,int k,vec2 to,vec2 clear){
  vec2 c=vec2(0.); if(p.y<foot||p.y>foot+tall*1.5+size) return c;
  for(int j=0;j<4;j++){
    float e=float(j), w=size*(1.12-.14*e), at=floor(p.x/w+e*.37), top=-1., n=0., mid=0.;
    for(int i=-1;i<=1;i++){
      int m=int(at)+i; float x=(float(m)+.5+(rnd(m,j,k)-.5)*.6-e*.37)*w, much=smoothstep(.26,.80,noise(vec2(x*2.3,1.5),k+9))*smoothstep(clear.x,clear.y,abs(x-slide)), r=w*mix(.62,.92,rnd(m,j,k+1))*min(1.,much*2.6), d=p.x-x;
      if(abs(d)<r){ float t=foot+tall*much*(1.-.26*e)*(.72+.5*rnd(m,j,k+2))-r*.45+sqrt(r*r-d*d); if(t>top){ top=t; n=d/r; mid=(top-sqrt(r*r-d*d)-p.y)/r; } }
    }
    if(p.y<top){ float l=max(dot(vec2(n,sqrt(1.-n*n)),to),0.); c=vec2((.25*l+.95*l*l)*exp(-(top-p.y)/(size*.30))+.10*exp(-(top-p.y)/(size*.08)),1.); c.x*=smoothstep(1.5,-.2,mid); }
  }
  return c;
}
float ridge(float x){ float h=0., a=.5; for(int i=0;i<4;i++){ h+=a*abs(fract(x+rnd(i,3,9))*2.-1.); x=x*2.13+3.7; a*=.5; } return h; }
void main(){
  ivec2 id=ivec2(gl_FragCoord.xy); vec2 cell=vec2(id)-uGrid.yz; float px=uGrid.w; vec2 p=(cell+.5)*px;                    // the horizon is at zero, one is the height of the picture
  vec2 sun=uDisc.xy; float r=length(p-sun), R=uDisc.z, come=uFront-r, dither=rnd(id.x,id.y,5); int s=come>(dither-.5)*.16?1:0; vec4 air=uAir[s]; float v=0., grow=0., open=1.-uListen;
  for(int i=0;i<${KICKS};i++){ float d=(r-uKick[i].x)/.030; grow+=uKick[i].y*exp(-d*d); }
  if(cell.y>=0.){
    // Air: light around the disc and along the horizon.
    float far=max(0.,r-R), ring=air.x*(.58*exp(-far/.036)+.30*exp(-far/.15)), low=air.y*(.62*exp(-p.y/.050)*(.6+.4*exp(-p.x*p.x*2.2))+.34*exp(-p.y/.22)*exp(-p.x*p.x*1.5));
    v=max(0.,1.-(1.-min(ring,1.))*(1.-min(low,1.))-.035)*.84; v+=grow*.17*smoothstep(1.,.25,r);
    // Stars, a few to each part of the sky.
    int S=11; ivec2 g=ivec2(floor((cell+vec2(floor(uShift*.15/px),0.))/float(S))); vec2 in_=cell+vec2(floor(uShift*.15/px),0.)-vec2(g*S); float a=rnd(g.x,g.y,1);
    if(a>.42&&int(in_.x)==int(rnd(g.x,g.y,2)*float(S))&&int(in_.y)==int(rnd(g.x,g.y,3)*float(S))) v=max(v,air.z*(a>.93?.95:a>.75?.62:.38)*(.72+.28*sin(uTime*(.6+a)+a*40.))*smoothstep(.02,.16,p.y));
    // The moon, or the sun.
    if(r<R){
      vec2 q=(p-sun)/R; float shade=length(q-vec2(-.52,.30)*uDisc.w)-1.; float crater=0.;                              // the shadow slides away as the moon becomes the sun
      crater=max(smoothstep(.25,.20,length(q-vec2(.52,-.30))),max(smoothstep(.17,.13,length(q-vec2(.20,-.66))),smoothstep(.12,.09,length(q-vec2(.72,.18)))));
      float moon=.88-.24*crater-.12*(1.-q.x), day=mix(.50,1.,smoothstep(-1.05,.65,q.y+.12*q.x)); v=shade<0.&&uDisc.w<2.5?.075+.05*air.x:mix(moon,day,uAir[1].w);
    }
    // Birds cross in front of the sun and beat their wings with the tambourine.
    if(uBirds>.0) for(int i=0;i<7;i++){ float e=float(i); vec2 b=cell-floor(vec2(-.62+uBirds*1.24-abs(e-3.)*.030-rnd(i,1,4)*.014,sun.y+.055+(e-3.)*.021+.010*sin(uTime*1.3+e*1.7))/px); int w=int(abs(b.x)), h=int(b.y), up=(int(uFlap)+i)%2==0?1:-1; if((w==0&&h==0)||(w==1&&h==(up>0?1:0))||(w==2&&h==(up>0?1:-1))) v=0.; }
    // A few long thin clouds drift across the disc, then three banks of high ones stand to the sides, far ones small and slow.
    float veil=noise(vec2(p.x*3.1+uTime*.022,floor(p.y/px/2.)*.37),61)*smoothstep(R*1.9,R*.6,abs(p.x-sun.x))*smoothstep(.035,.0,abs(p.y-sun.y+R*.30)-R*.22)*smoothstep(.03,.06,p.y); if(veil>.56) v=min(v,.30+.17*uAir[1].w);
    vec2 to=normalize(sun-p+1e-4);
    for(int i=0;i<3;i++){
      float e=float(i), slide=uShift*(.25+.35*e)+uTime*(.0022+.0030*e)+e*7.3; vec2 c=bank(vec2(p.x+slide,p.y),slide,.004+.004*e,uWave.x*(.215-.055*e),.074+.026*e,20+i*9,to,vec2(R*.75+.07*e,R+.24+.08*e)); if(c.y<=0.) continue;
      float glow=uClap.z*exp(-dot(p-uClap.xy,p-uClap.xy)/.030); v=.045+.030*e*air.w+c.x*air.w*(1.04-.16*e)*exp(-far*.75)+glow*(.26+.80*c.x)+low*.16*(1.-e*.4);
    }
    float hill=(.120*ridge(p.x*1.15+uShift*.8+.31)+.012)*smoothstep(.34,.98,abs(p.x)); if(p.y<hill) v=p.y>hill-px*1.02?.20*air.x*exp(-far*1.2):0.;
  } else {
    // The sea. Each row is a wave, and rows come closer together toward the horizon.
    float d=-p.y, z=.030/(d+.018), row=floor(d/px), x=p.x-sun.x*.9, wob=(noise(vec2(p.x*z*9.+uTime*.35,row*.9),41)-.5);
    float trail=exp(-pow(abs(x)/(R*(.42+d*3.6)+.01),2.)), chop=noise(vec2(p.x*(10.+46.*z)+row*3.1,row*.71+uTime*1.15),42);
    v=air.y*.62*exp(-d/.030)+air.y*.10*exp(-d/.16)+uBass*.16*exp(-d/.09)*(.4+.6*chop);
    float keys=0.; for(int i=0;i<4;i++){ float k=(d-(.022+.052*float(i)))/.016; keys+=uKeys[i]*exp(-k*k); }
    float lit=(air.x*.95+keys*.8)*trail*(1.-.45*smoothstep(0.,.30,d)); v+=lit*smoothstep(.40,.62,chop+keys*.12);
    for(int i=0;i<${SWELLS};i++){ float k=(d-uSwell[i].x-wob*.016*(1.+d*8.))/(.0035+.020*uSwell[i].x); v+=uSwell[i].y*exp(-k*k)*(.35+.65*chop)*(.35+.65*exp(-x*x*2.4)); }
    for(int i=0;i<${KICKS};i++) v+=uKick[i].y*.05*exp(-pow((r-uKick[i].x)/.05,2.)); v=max(0.,v-.03)*smoothstep(-uGrid.z*px-.02,-uGrid.z*px+.20,p.y);
  }
  // The arpeggio draws a constellation: dotted lines from note to note.
  for(int i=0;i<${LINKS};i++){ vec4 k=uLink[i]; if(k.x==k.z&&k.y==k.w) continue; vec2 a=k.xy, b=k.zw, e=b-a, q=cell-a; float t=clamp(dot(q,e)/dot(e,e),0.,1.); float on=uStar[i].z; if(length(q-e*t)<.62&&int(max(abs(q.x),abs(q.y)))%2==0) v=max(v,uTrace[i]*.56); }
  // The melody is a trail across the sky, thin and fading behind its head.
  if(uLine.w>.003){
    float k=uLine.x+(p.x-uHead.x)/uHead.y, y=texture(uPath,vec2(k,.25)).r*uLine.z+uLine.y, e=uHead.z; vec4 a=texture(uPath,vec2(k,.25)); float up=(texture(uPath,vec2(k+.003,.25)).r-texture(uPath,vec2(k-.003,.25)).r)*uLine.z/(.006*uHead.y);
    float dist=abs(p.y-y)/px/sqrt(1.+min(up*up,9.)), old=(uHead.x-p.x)/uGrid.x; float ink=uLine.w*max(a.g*(1.-.45*old),a.a)*smoothstep(1.,.7,old); if(p.x<=uHead.x&&dist<mix(1.05,.58,smoothstep(0.,.22,old))+a.a*.35) v=v>.58?mix(v,.26,min(1.,ink*1.2)):max(v,ink);
    vec2 b=abs(cell-floor(vec2(uHead.x,uHead.w)/px)); if(b.x+b.y<2.5) v=max(v,uLine.w*uHead.z);
  }
  // Sparks: a plus sign, larger the harder the note.
  for(int i=0;i<${STARS};i++){ if(uStar[i].z<.02) continue; vec2 b=abs(cell-uStar[i].xy); float n=uStar[i].z*4.2, l=max(b.x,b.y); if(min(b.x,b.y)<.5&&l<=n) v=max(v,min(1.,uStar[i].z*1.5)*(1.-l/(n+1.))); }
  // Your voice stands on the horizon as columns of light, newest in the middle.
  if(uListen>.004||uWave.w>.004){
    v*=mix(1.,.22,uListen); int k=int(floor(abs(cell.x+.5)/4.)); bool gap=int(floor(abs(cell.x+.5)))%4==3; float h=k<${BARS}?uBars[k]:0., y=p.y>0.?p.y:-p.y*1.25;
    if(!gap&&k<${BARS}) v=max(v,uListen*step(y,h)*(p.y>0.?mix(1.,.55,y/max(h,.001)):.34*(1.-y/max(h,.001)))*smoothstep(${BARS}.,8.,float(k)));
    float w=abs(p.x-uWave.y), tail=p.x<uWave.y?exp(-w/.34):exp(-w/.012); v+=uWave.w*(tail*exp(-abs(p.y)/(.004+.012*tail))*1.1+.30*exp(-w/.10)*exp(-abs(p.y)/.06)+.22*exp(-abs(p.y)/.004));
  }
  float edge=(r-uFront)/.045; o=vec4(v,float(s),1.+.26*grow-.72*exp(-edge*edge)*step(.001,uFront)*step(uFront,1.6),1.);
}`;

  // The wall: every pixel is a small square lamp with a dark gap around it.
  const WALL = `#version 300 es
precision highp float; uniform sampler2D uT; uniform vec3 uRamp[14],uCell; uniform float uGain; out vec4 o;
float b2(vec2 a){ a=floor(a); return fract(a.x*.5+a.y*a.y*.75); }
float bayer(vec2 a){ return b2(a*.25)*.0625+b2(a*.5)*.25+b2(a); }
void main(){
  vec2 f=(gl_FragCoord.xy-uCell.yz)/uCell.x, c=floor(f), l=abs(f-c-.5); vec4 a=texelFetch(uT,ivec2(c),0);
  int i=int(clamp(floor(clamp(a.x,0.,1.)*6.+bayer(c)*.985),0.,6.)); vec3 k=uRamp[(a.y>.5?7:0)+i]; if(i==0){ o=vec4(0.,0.,0.,1.); return; }
  float s=.5*clamp(mix(.74,.90,float(i)/6.)*a.z,.12,1.), e=min(.16,s), px=.5/uCell.x; vec2 q=max(l-s+e,0.); float d=length(q)-e+min(max(l.x,l.y)-s+e,0.);
  o=vec4(k*uGain*smoothstep(px,-px,d)*(1.10-.35*dot(l,l)*4.),1.);
}`;

  // Seven colours for each time of day, from black to almost white. Kept as light, so the film at the end gives these very colours back.
  const light = hex => [16, 8, 0].map(s => { const v = (parseInt(hex, 16) >> s & 255) / 255, l = v <= .04045 ? v / 12.92 : Math.pow((v + .055) / 1.055, 2.4); return -Math.log(1 - Math.min(.965, l)); });
  const DAY = {
    night: { ramp: ['000000', '0b1030', '172a66', '2c4fb4', '5f8be4', 'adc6f7', 'f6f9ff'], y: .365, r: .118, shade: 1, air: [.50, .20, 1, .42], sun: 0 },
    dawn: { ramp: ['000000', '1d0b33', '541a63', 'b03374', 'f5656f', 'ffb48c', 'fff4e2'], y: .050, r: .190, shade: 3, air: [.66, .74, .22, .95], sun: 1 },
    gold: { ramp: ['000000', '21101c', '64222c', 'c24c2c', 'f79d3a', 'ffdb8a', 'fffbe9'], y: .215, r: .185, shade: 3, air: [.74, .56, .08, 1], sun: 1 },
  };
  for (const k in DAY) DAY[k].light = DAY[k].ramp.map(light);
  const time = c => DAY[c.third === 3 ? 'night' : c.seventh === 11 ? 'dawn' : 'gold'];

  function stage(canvas) {
    const g = H.gpu.open(canvas); if (!g) return null; const { gl } = g;
    const { hear, harmony, land, springs, stroke, clamp, mix, smooth } = H.ear, { BEATS } = H.song;
    const P = { scene: g.program(H.gpu.QUAD, SCENE), wall: g.program(H.gpu.QUAD, WALL) };
    const calm = matchMedia('(prefers-reduced-motion: reduce)'), ease = springs(() => calm.matches), path = g.texture(H.stage.PATH, 2, { wrapS: gl.REPEAT }), taps = [], bars = new Float32Array(BARS);
    let W = 0, Hh = 0, scene, bloom, drawing = null, cols = 0, rows = 0, clock = 2, tick = 0;
    function resize(w, h) {
      w = Math.max(16, Math.round(w)); h = Math.max(16, Math.round(h)); if (w === W && h === Hh) return;
      if (scene) [scene, bloom].forEach(t => t.free()); W = canvas.width = w; Hh = canvas.height = h; scene = g.target(w, h); bloom = g.chain(w, h);
    }
    const pack = (n, m, list) => { const o = new Float32Array(n * m); list.slice(0, n).forEach((v, i) => o.set(v, i * m)); return o; };
    const dice = (a, b) => { const x = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return x - Math.floor(x); };

    function frame(st, S, dt, stagePath, row) {
      if (!W) return; const now = hear(st), motion = calm.matches ? 0 : S.motion === undefined ? 1 : S.motion, move = Math.min(1, motion), k = W / st.cw, live = st.live, spb = st.spb; clock += dt * motion;
      // The grid. Pixels are whole pixels of the display, so every edge is sharp.
      const size = Math.max(2, Math.round(Math.max(3, st.ch / 178) * k)), C = Math.ceil(W / size) + 1, R = Math.ceil(Hh / size) + 1; if (C !== cols || R !== rows) { if (drawing) drawing.free(); drawing = g.target(C, R); gl.bindTexture(gl.TEXTURE_2D, drawing.t); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST); cols = C; rows = R; }
      const px = size / Hh, wide = W / Hh, mid = Math.floor(W / 2 / size), sea = Math.round((wide < 1 ? .33 : .295) / px), off = [Math.floor(W / 2 - mid * size), 0], toCell = (x, y) => [Math.floor(x / px), Math.floor(y / px)];

      const listen = ease('listen', S.phase === 'listen' ? 1 : 0, 4.6, dt), think = ease('think', S.phase === 'think' ? 1 : 0, 5, dt), level = ease('level', clamp(S.push || 0, 0, 1.2), 26, dt), any = clamp(Object.values(now).reduce((a, t) => a + t.on, 0), 0, 1);
      tick += dt; while (tick > .034) { tick -= .034; if (move) for (let i = BARS - 1; i > 0; i--) bars[i] = bars[i - 1]; bars[0] = level; } if (!move) bars.fill(level * .6);

      // What time it is. The disc springs from one shape to the next, and the light follows from there.
      const h = harmony(st), on = now.chords.on, a = h ? time(h.now) : DAY.night, b = h ? time(h.was) : a, secs = h ? h.age * spb : 9, go = h ? h.age / h.now.d : .5, t = mix(1, land(secs, 9, .56), move), fit = Math.min(1, wide / .95);
      const drift = d => d === DAY.dawn ? .075 : d === DAY.gold ? -.075 : .022, val = (f, u) => mix(DAY.night[f], u[f], smooth(0, .5, on)), y = mix(val('y', b) + drift(b) * .9 * on, val('y', a) + drift(a) * go * on * move, t) - .52 * listen * (1 - think), big = mix(val('r', b), val('r', a), t) * mix(.72, 1, fit), shade = mix(val('shade', b), val('shade', a), clamp(t, 0, 1.2));
      const drums = now.drums, beatOf = v => drums.on * live * v, kicks = drums.hits.filter(v => v.k === 'kick'), kick = kicks.reduce((s, v) => s + Math.exp(-v.age * 8) * smooth(0, .03, v.age), 0) * beatOf(1), chord = ease('chord', on * Math.min(1, now.chords.env / 2.2), 8, dt), low = ease('low', now.bass.on * Math.min(1, now.bass.env), 12, dt);
      const light = u => { const v = u.air.map((x, i) => mix(DAY.night.air[i], x, smooth(0, .5, on))); return [v[0] * (.62 + .22 * any * live + .26 * chord + .22 * kick * move), v[1] * (.55 + .20 * any + .30 * chord + .14 * low), v[2], mix(v[3] * (.62 + .5 * chord), u.sun, 0)]; };
      const x = -st.yaw * .10, disc = [x, y, big * (1 + .045 * kick * motion), shade];
      const air = [...light(b), ...light(a)]; const sun = mix(b.sun, a.sun, clamp(t, 0, 1)) * smooth(0, .5, on);

      const rings = [...kicks.slice(0, KICKS).map(v => [big + v.age * .62, beatOf(1) * Math.exp(-v.age * 2.1) * smooth(0, .04, v.age) * mix(.3, 1, move), 0]), ...taps.map(v => [big + v.age * .62, 1.2 * Math.exp(-v.age * 2.1), 0])].sort((p, q) => q[1] - p[1]);
      for (let i = taps.length - 1; i >= 0; i--) { taps[i].age += dt; if (taps[i].age > 2.5) taps.splice(i, 1); }
      const clap = drums.hits.find(v => v.k === 'clap'), side = clap ? (Math.round(clap.b) % 4 === 1 ? -1 : 1) : 1, flash = clap ? [side * wide * (.30 + .10 * dice(clap.b, 1)), .075 + .05 * dice(clap.b, 2), beatOf(.95) * Math.exp(-clap.age * 6) * smooth(0, .02, clap.age)] : [0, 0, 0];
      // The arpeggio walks across the sky once a bar. Pitch lifts its stars.
      const arc = Math.min(wide * .43, .70), notes = now.arp.hits.filter(v => v.age < 2.1).slice(0, LINKS + 1), spot = v => { const u = ((v.b % 4) + .5) / 4 * 2 - 1; return toCell(u * arc, .425 + .115 * (1 - u * u) * (wide < 1 ? .6 : 1) + (v.row || 0) * .042); };
      const stars = [], links = [], trace = new Float32Array(LINKS); notes.slice(0, LINKS).forEach((v, i) => { const p = spot(v), e = now.arp.on * live * v.v * Math.exp(-v.age * 2.5) * smooth(0, .02, v.age); stars.push([...p, e]); trace[i] = now.arp.on * live * Math.exp(-v.age * 1.1) * smooth(0, .05, v.age) * smooth(2.1, 1.7, v.age); const n = notes[i + 1]; links.push(n && n.b % 4 < v.b % 4 ? [...p, ...spot(n)] : [0, 0, 0, 0]); });
      while (stars.length < LINKS) { stars.push([0, 0, 0]); links.push([0, 0, 0, 0]); }
      // Hats and tambourine set off a few stars at a time, never the same ones twice in a row.
      const shine = [...drums.hits.filter(v => v.k === 'hat').slice(0, 2).map(v => [v, drums.on * .8]), ...now.tamb.hits.slice(0, 4).map(v => [v, now.tamb.on])];
      shine.forEach(([v, w]) => { const n = Math.round((st.beat - v.age / spb) * 4); for (let i = 0; i < 4; i++) { const e = w * live * v.v * Math.exp(-v.age * 5) * smooth(0, .03, v.age) * (.5 + .5 * dice(n, i + 9)); if (e > .02) stars.push([...toCell((dice(n, i) * 2 - 1) * wide * .49, .16 + .50 * dice(n, i + 4)), e * (1 - .8 * listen)]); } });
      // Every bass note sends one wave in from the horizon.
      const swells = now.bass.hits.slice(0, SWELLS).map(v => { const u = 1 - Math.exp(-v.age * 1.1); return [.004 + .30 * u * u, now.bass.on * live * v.v * .62 * smooth(0, .06, v.age) * Math.exp(-v.age * 1.25) * mix(.4, 1, move)]; });
      const keys = [0, 1, 2, 3].map(i => clamp(now.piano.hits.reduce((s, v) => Math.abs((v.row || 0) + 1.5 - i) < .5 ? s + v.v * Math.exp(-v.age * 4.2) * smooth(0, .025, v.age) : s, 0) * now.piano.on * live, 0, 1.2));

      const lead = st.tracks.lead, ld = lead ? lead.presence * lead.dim * (1 - listen) : 0, headX = Math.min(.30, wide * .30), step = .085 * BEATS; let headY = 0, hot = 0;
      if (ld > .003) { const s = stroke(stagePath), N = H.stage.PATH, i = ((Math.floor(st.beat / BEATS * N) - 2) % N + N) % N; headY = .30 + s[i * 4] * .030 / row; hot = Math.min(1, s[i * 4 + 2] * 1.2); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, path); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, H.stage.PATH, 2, gl.RGBA, gl.FLOAT, s); }
      const flock = h && a.sun && on > .3 ? clamp(go * 1.05, 0, 1) * move : 0, flap = now.tamb.on > .2 && now.tamb.hits[0] ? Math.round((st.beat - now.tamb.hits[0].age / spb) * 2) : Math.floor(st.beat);

      g.add(false);
      g.fill(P.scene, drawing, {
        uGrid: [headX + wide / 2, mid, sea, px], uDisc: disc, uAir: air.map((v, i) => i % 4 === 3 ? v * (1 - listen) : i % 4 === 2 ? v * (.35 + .65 * (1 - .5 * listen)) : v * (1 - .55 * listen)), uKick: pack(KICKS, 3, rings), uStar: pack(STARS, 3, stars), uLink: pack(LINKS, 4, links), uTrace: trace, uClap: flash, uKeys: keys, uSwell: pack(SWELLS, 2, swells),
        uBars: bars.map((v, i) => .004 + .20 * v * (.45 + .55 * dice(i, 3)) * (1 - i / BARS * .6)), uFront: h ? mix(9, secs * 1.85, move) : 9, uTime: clock, uListen: listen, uFlap: flap, uBirds: flock, uBass: low, uShift: st.yaw * .35,
        uWave: [1 + .25 * chord, ((S.head || 0) * 1.3 - .65) * wide, 0, think], uPath: path, uLine: [st.beat / BEATS, .30, .030 / row, ld], uHead: [headX, step, hot, headY],
      });
      const seen = mix(h ? smooth(0, .3, secs) * smooth(0, .3, h.left * spb) : 1, 1, Math.max(move, 1 - on));
      g.fill(P.wall, scene, { uT: drawing, uRamp: [...b.light, ...a.light].flat(), uCell: [size, ...off], uGain: 1.0 });
      g.show(scene, bloom.run(scene, .86), { bloom: .085, bleach: .25, exposure: st.exposure * 1.05 * seen, feather: st.feather, time: clock });
    }
    return { frame, ready: g.ready, resize, get size() { return [W, Hh]; }, words(st) { return { x: st.cw / 2, y: st.ch * (st.cw < st.ch ? .40 : .42) }; }, touch() { taps.push({ age: 0 }); if (taps.length > 3) taps.shift(); } };
  }

  H.pixel = { stage };
})(window.Helium = window.Helium || {});
