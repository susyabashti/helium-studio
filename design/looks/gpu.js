// The few pieces of WebGL2 the new looks share: targets, programs, bloom and the last pass to the screen.
(function (H) {
  'use strict';

  const QUAD = `#version 300 es
out vec2 vT;
void main(){ vec2 p=vec2(gl_VertexID==1?3.:-1.,gl_VertexID==2?3.:-1.); vT=p*.5+.5; gl_Position=vec4(p,0.,1.); }`;

  const DOWN = `#version 300 es
precision highp float; uniform sampler2D uT; uniform vec2 uTx; in vec2 vT; out vec4 o;
vec3 s(float x,float y){ return clamp(texture(uT,vT+vec2(x,y)*uTx).rgb,vec3(0.),vec3(60.)); }
void main(){
  vec3 a=s(-2.,2.),b=s(0.,2.),c=s(2.,2.),d=s(-2.,0.),e=s(0.,0.),f=s(2.,0.),g=s(-2.,-2.),h=s(0.,-2.),i=s(2.,-2.);
  vec3 j=s(-1.,1.),k=s(1.,1.),l=s(-1.,-1.),m=s(1.,-1.);
  o=vec4(e*.125+(a+c+g+i)*.03125+(b+d+f+h)*.0625+(j+k+l+m)*.125,1.);
}`;
  const UP = `#version 300 es
precision highp float; uniform sampler2D uT; uniform vec2 uTx; uniform float uW; in vec2 vT; out vec4 o;
void main(){
  vec3 r=vec3(0.); const float w[3]=float[3](1.,2.,1.);
  for(int y=0;y<3;y++)for(int x=0;x<3;x++) r+=texture(uT,vT+vec2(float(x)-1.,float(y)-1.)*uTx).rgb*w[x]*w[y];
  o=vec4(r/16.*uW,1.);
}`;
  // Film: very hot light bleaches toward white, blacks stay black, and a little noise keeps the falloff free of bands.
  const FILM = `#version 300 es
precision highp float; uniform sampler2D uT,uB; uniform float uBloom,uExp,uSeed,uEdge,uBleach; uniform vec2 uRes; in vec2 vT; out vec4 o;
float h(vec2 p){ p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
void main(){
  vec3 c=(texture(uT,vT).rgb+texture(uB,vT).rgb*uBloom)*uExp;
  vec2 e=smoothstep(0.,uEdge+1e-4,vT)*smoothstep(0.,uEdge+1e-4,1.-vT); c*=e.x*e.y;
  float l=max(c.r,max(c.g,c.b));
  c=mix(c,vec3(l),smoothstep(1.4,10.,l)*uBleach);
  c=1.-exp(-c);
  c=mix(c*12.92,1.055*pow(max(c,1e-5),vec3(1./2.4))-.055,step(.0031308,c));
  c+=(h(vT*uRes+uSeed)+h(vT*uRes*1.31+uSeed*1.7)-1.)/255.*1.15;
  o=vec4(c,1.);
}`;

  function open(canvas) {
    const gl = canvas.getContext('webgl2', { antialias: false, alpha: false, powerPreference: 'high-performance' });
    if (!gl || !gl.getExtension('EXT_color_buffer_float') && !gl.getExtension('EXT_color_buffer_half_float')) return null;
    try { if (matchMedia('(color-gamut: p3)').matches) gl.drawingBufferColorSpace = 'display-p3'; } catch (e) { /* stays sRGB */ }

    // Programs are handed to the driver all at once and only asked about when first used, so a look can be prepared while another plays.
    const later = gl.getExtension('KHR_parallel_shader_compile'), made = [];
    const ready = () => !later || made.every(p => gl.getProgramParameter(p, later.COMPLETION_STATUS_KHR));
    function program(vs, fs, attrs) {
      const p = gl.createProgram(), parts = [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]].map(([type, src]) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); gl.attachShader(p, s); return s; });
      (attrs || []).forEach((a, i) => gl.bindAttribLocation(p, i, a)); gl.linkProgram(p); made.push(p); let at = null;
      const meet = () => {
        if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error('shader: ' + parts.map(s => gl.getShaderInfoLog(s)).join(' ') + gl.getProgramInfoLog(p));
        at = {}; for (let i = 0, n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i < n; i++) { const a = gl.getActiveUniform(p, i); at[a.name.replace('[0]', '')] = [gl.getUniformLocation(p, a.name), a.type]; }
      };
      // `set` takes plain numbers and arrays, so a pass can be written as one object.
      const set = values => {
        if (!at) meet(); gl.useProgram(p); let unit = 0;
        for (const k in values) {
          const u = at[k], v = values[k]; if (!u) continue;
          switch (u[1]) {
            case gl.FLOAT: v.length ? gl.uniform1fv(u[0], v) : gl.uniform1f(u[0], v); break;
            case gl.FLOAT_VEC2: gl.uniform2fv(u[0], v); break;
            case gl.FLOAT_VEC3: gl.uniform3fv(u[0], v); break;
            case gl.FLOAT_VEC4: gl.uniform4fv(u[0], v); break;
            case gl.FLOAT_MAT3: gl.uniformMatrix3fv(u[0], false, v); break;
            case gl.FLOAT_MAT4: gl.uniformMatrix4fv(u[0], false, v); break;
            case gl.INT: gl.uniform1i(u[0], v); break;
            case gl.SAMPLER_2D: gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, v.t || v); gl.uniform1i(u[0], unit++); break;
            case gl.SAMPLER_CUBE: gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_CUBE_MAP, v.t || v); gl.uniform1i(u[0], unit++); break;
          }
        }
      };
      return { p, set };
    }

    function texture(w, h, o = {}) {
      const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texStorage2D(gl.TEXTURE_2D, o.mips ? 1 + Math.floor(Math.log2(Math.max(w, h))) : 1, o.format || gl.RGBA16F, w, h);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, o.mips ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, o.wrapS || gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, o.wrapT || gl.CLAMP_TO_EDGE);
      return t;
    }
    function target(w, h, o = {}) {
      const t = texture(w, h, o), f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
      return { t, f, w, h, free() { gl.deleteTexture(t); gl.deleteFramebuffer(f); } };
    }
    // Smooth edges for real geometry: draw into `f`, then `resolve` into a plain target.
    function smooth(w, h) {
      const s = gl.getInternalformatParameter(gl.RENDERBUFFER, gl.RGBA16F, gl.SAMPLES), n = s && s.length ? Math.min(4, s[0]) : 0;
      const b = gl.createRenderbuffer(), f = gl.createFramebuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, b); gl.renderbufferStorageMultisample(gl.RENDERBUFFER, n, gl.RGBA16F, w, h);
      gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, b);
      return { f, w, h, resolve(to) { gl.bindFramebuffer(gl.READ_FRAMEBUFFER, f); gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, to.f); gl.blitFramebuffer(0, 0, w, h, 0, 0, w, h, gl.COLOR_BUFFER_BIT, gl.NEAREST); }, free() { gl.deleteRenderbuffer(b); gl.deleteFramebuffer(f); } };
    }
    const into = (to, clear) => { gl.bindFramebuffer(gl.FRAMEBUFFER, to ? to.f : null); gl.viewport(0, 0, to ? to.w : canvas.width, to ? to.h : canvas.height); if (clear) { gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT); } };
    const add = on => { if (on) { gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE); } else gl.disable(gl.BLEND); };

    const none = gl.createVertexArray();
    const fill = (prog, to, values) => { into(to); prog.set(values); gl.bindVertexArray(none); gl.drawArrays(gl.TRIANGLES, 0, 3); };
    const buffer = (data, kind = gl.ARRAY_BUFFER, use = gl.STATIC_DRAW) => { const b = gl.createBuffer(); gl.bindBuffer(kind, b); gl.bufferData(kind, data, use); return b; };

    const down = program(QUAD, DOWN), up = program(QUAD, UP), film = program(QUAD, FILM);
    // Bloom: halve again and again, then add back on the way up.
    function chain(w, h) {
      const m = []; for (let i = 0, a = w >> 1, b = h >> 1; i < 7 && a > 4 && b > 4; i++, a >>= 1, b >>= 1) m.push(target(a, b));
      return {
        m, free() { m.forEach(t => t.free()); },
        run(src, spread, n = m.length) {
          add(false); let s = src; for (let i = 0; i < n; i++) { fill(down, m[i], { uT: s, uTx: [1 / s.w, 1 / s.h] }); s = m[i]; }
          add(true); for (let i = n - 1; i > 0; i--) fill(up, m[i - 1], { uT: m[i], uTx: [1 / m[i].w, 1 / m[i].h], uW: spread });
          add(false); return m[0];
        },
      };
    }
    const show = (src, glow, o) => { add(false); fill(film, null, { uT: src, uB: glow, uBloom: o.bloom, uExp: o.exposure, uEdge: o.feather || 0, uBleach: o.bleach === undefined ? .6 : o.bleach, uSeed: (o.time * 7.13) % 61, uRes: [canvas.width, canvas.height] }); };

    return { gl, canvas, ready, program, texture, target, smooth, chain, fill, into, add, buffer, show, QUAD };
  }

  H.gpu = { open, QUAD };
})(window.Helium = window.Helium || {});
