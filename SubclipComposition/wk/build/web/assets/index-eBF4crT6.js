import{y as h,am as X,A as k,a7 as d,D as N}from"./index-C7W26WUu.js";import{c as g,d as $}from"./snapcn-remotion-Bpg4y98l.js";const j=new Float32Array([-1,-1,1,-1,-1,1,1,1]),V=`#version 300 es
in vec2 a_pos;
out vec2 v_uv;
void main() {
  v_uv = vec2(a_pos.x * 0.5 + 0.5, 0.5 - a_pos.y * 0.5);
  gl_Position = vec4(a_pos, 0.0, 1.0);
}`,U={position:"absolute",inset:0,width:"100%",height:"100%"},Y={...U,pointerEvents:"none"},W=()=>X();function I(e,n,t){const r=e.createShader(t);if(!r)throw new Error("canvas-presentation: failed to create shader");if(e.shaderSource(r,n),e.compileShader(r),!e.getShaderParameter(r,e.COMPILE_STATUS)){const a=e.getShaderInfoLog(r);throw e.deleteShader(r),new Error(`canvas-presentation: failed to compile shader: ${a}`)}return r}function z(e,n){const t=e.createProgram();if(!t)throw new Error("canvas-presentation: failed to create program");const r=I(e,V,e.VERTEX_SHADER),a=I(e,n,e.FRAGMENT_SHADER);if(e.attachShader(t,r),e.attachShader(t,a),e.linkProgram(t),e.deleteShader(r),e.deleteShader(a),!e.getProgramParameter(t,e.LINK_STATUS)){const l=e.getProgramInfoLog(t);throw e.deleteProgram(t),new Error(`canvas-presentation: failed to link program: ${l}`)}return t}function Q(e){const n=e.createTexture();if(!n)throw new Error("canvas-presentation: failed to create texture");return e.bindTexture(e.TEXTURE_2D,n),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_WRAP_S,e.CLAMP_TO_EDGE),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_WRAP_T,e.CLAMP_TO_EDGE),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_MIN_FILTER,e.LINEAR),e.texParameteri(e.TEXTURE_2D,e.TEXTURE_MAG_FILTER,e.LINEAR),e.texImage2D(e.TEXTURE_2D,0,e.RGBA,1,1,0,e.RGBA,e.UNSIGNED_BYTE,new Uint8Array([0,0,0,0])),n}function q(e,n){const t=e.getContext("webgl2",{premultipliedAlpha:!0});if(!t)throw new Error("canvas-presentation: WebGL2 is unavailable");const r=z(t,n),a=t.createVertexArray();t.bindVertexArray(a);const l=t.createBuffer();t.bindBuffer(t.ARRAY_BUFFER,l),t.bufferData(t.ARRAY_BUFFER,j,t.STATIC_DRAW);const i=t.getAttribLocation(r,"a_pos");t.enableVertexAttribArray(i),t.vertexAttribPointer(i,2,t.FLOAT,!1,0,0);const u=new Map,p=o=>{const c=u.get(o);if(c!==void 0)return c;const s=t.getUniformLocation(r,o);return u.set(o,s),s},E=()=>{t.clearColor(0,0,0,0),t.clear(t.COLOR_BUFFER_BIT)},_=[];return{gl:t,uniform:p,clear:E,createTexture:()=>{const o=Q(t);return _.push(o),o},begin:(o,c)=>{t.viewport(0,0,o,c),E(),t.useProgram(r),t.bindVertexArray(a)},bindScene:(o,c,s,f)=>{t.activeTexture(t.TEXTURE0+s),t.bindTexture(t.TEXTURE_2D,c),o&&t.texImage2D(t.TEXTURE_2D,0,t.RGBA,t.RGBA,t.UNSIGNED_BYTE,o),t.uniform1i(p(f),s)},draw:()=>t.drawArrays(t.TRIANGLE_STRIP,0,4),cleanup:()=>{t.deleteProgram(r);for(const o of _)t.deleteTexture(o);t.deleteBuffer(l),t.deleteVertexArray(a),t.getExtension("WEBGL_lose_context")?.loseContext()}}}function K(e,n){return t=>{const r=q(t,e),a=r.createTexture();return{clear:r.clear,cleanup:r.cleanup,draw:({scene:l,width:i,height:u,frame:p,time:E,passedProps:_})=>{r.begin(i,u),r.bindScene(l,a,0,"u_scene"),r.gl.uniform1f(r.uniform("u_frame"),p),r.gl.uniform1f(r.uniform("u_time"),E),r.gl.uniform1f(r.uniform("u_aspect"),i/u),n?.({gl:r.gl,uniform:r.uniform,width:i,height:u,frame:p,time:E,passedProps:_}),r.draw()}}}}const y=new WeakMap;function D(e){const n=y.get(e);if(n)return n;const t=e.transferControlToOffscreen();return y.set(e,t),t}function J(e){return function(t){const r=g(),{fps:a}=$(),{delayRender:l,continueRender:i}=k(),u=d.useRef(null),p=d.useRef(null),E=d.useRef(null),_=d.useRef(null),x=d.useRef(null),T=d.useRef(null),R=d.useRef(t);R.current=t;const L=d.useRef(r);L.current=r;const b=d.useRef(r/a);return b.current=r/a,d.useLayoutEffect(()=>{const o=u.current,c=p.current;if(!o||!c)return;const s=D(o),f=s.getContext("2d");if(!f)throw new Error("canvas-presentation: failed to acquire a 2D context");const m=D(c);return E.current=s,_.current=f,x.current=m,T.current=e(m),()=>{T.current?.cleanup(),T.current=null,E.current=null,_.current=null,x.current=null}},[e]),d.useLayoutEffect(()=>{const o=u.current;if(!o)return;o.layoutSubtree=!0;const c=()=>{const s=o.firstElementChild,f=E.current,m=_.current,A=T.current;if(!s||!f||!m||!A)return;const S=o.captureElementImage(s);try{m.reset(),m.drawElementImage(S,0,0)}finally{S.close()}if(f.width===0||f.height===0){A.clear();return}A.draw({scene:f,width:f.width,height:f.height,frame:L.current,time:b.current,passedProps:R.current})};return o.addEventListener("paint",c),()=>o.removeEventListener("paint",c)},[]),d.useLayoutEffect(()=>{const o=u.current;if(!o)return;const c=new ResizeObserver(([s])=>{const f=E.current,m=x.current;if(!f||!m)return;const A=s.devicePixelContentBoxSize[0].inlineSize,S=s.devicePixelContentBoxSize[0].blockSize;f.width=A,f.height=S,m.width=A,m.height=S,o.requestPaint?.()});return c.observe(o,{box:"device-pixel-content-box"}),()=>c.disconnect()},[]),d.useLayoutEffect(()=>{const o=u.current;if(!o)return;const c=l("canvas-presentation: filter paint"),s=()=>i(c);return o.addEventListener("paint",s,{once:!0}),o.requestPaint?.(),()=>{o.removeEventListener("paint",s),i(c)}}),h.jsxs(N,{children:[h.jsx("canvas",{ref:u,style:U,children:t.children}),h.jsx("canvas",{ref:p,style:Y})]})}}function Z({shader:e,fallback:n}){const t=J(e);return function(a){return W()?h.jsx(t,{...a}):h.jsx(n,{...a})}}const v={durationInFrames:18,delay:0,gain:1,afterglow:1,phosphor:"#d8ecff"},P=.6,w=.82,F=.0055,O=.004,M=.3,B=2.6,G=.06,ee=`#version 300 es
precision highp float;

uniform sampler2D u_scene;
uniform vec2 u_resolution;
uniform float u_aspect;
uniform float u_progress;
uniform float u_gain;
uniform float u_afterglow;
uniform vec3 u_phosphor;

in vec2 v_uv;
out vec4 outColor;

const int TAPS = 32;
const int COLUMN_TAPS = 8;
const float GOLDEN = 0.6180339887;
const float COLLAPSE_END = ${P.toFixed(4)};
const float PINCH_END = ${w.toFixed(4)};
const float MIN_SQUASH = ${F.toFixed(5)};
const float MIN_PINCH = ${O.toFixed(5)};
const float CONCENTRATION = ${M.toFixed(4)};
const float DECAY_CURVE = ${B.toFixed(4)};
const float BLACKOUT_IN = ${G.toFixed(4)};

void main() {
  float p = u_progress;

  if (p <= 0.0) {
    outColor = texture(u_scene, v_uv);
    return;
  }
  if (p >= 1.0) {
    outColor = vec4(0.0, 0.0, 0.0, 1.0);
    return;
  }

  float collapse = clamp(p / COLLAPSE_END, 0.0, 1.0);
  float pinch = clamp((p - COLLAPSE_END) / (PINCH_END - COLLAPSE_END), 0.0, 1.0);
  float decayed = clamp((p - PINCH_END) / (1.0 - PINCH_END), 0.0, 1.0);

  vec2 scale = vec2(pow(MIN_PINCH, pinch), pow(MIN_SQUASH, collapse));
  vec2 centered = (v_uv - 0.5) / scale + 0.5;
  vec2 span = 1.0 / (scale * u_resolution);

  vec3 sum = vec3(0.0);
  for (int i = 0; i < TAPS; i++) {
    float fi = float(i);
    vec2 at = centered + vec2(
      (fract(fi * GOLDEN + 0.5) - 0.5) * span.x,
      ((fi + 0.5) / float(TAPS) - 0.5) * span.y
    );
    vec2 inside = step(vec2(0.0), at) * step(at, vec2(1.0));
    sum += texture(u_scene, at).rgb * inside.x * inside.y;
  }

  float concentrate = pow(1.0 / (scale.x * scale.y), CONCENTRATION);
  vec3 light =
    (sum / float(TAPS)) * (1.0 + (concentrate - 1.0) * max(u_gain, 0.0));

  float glow = max(u_afterglow, 0.0);
  float bleed = smoothstep(0.2, 0.8, collapse) * (1.0 - pinch) * glow;

  if (bleed > 0.0) {
    vec3 column = vec3(0.0);
    float cx = clamp(centered.x, 0.0, 1.0);
    for (int i = 0; i < COLUMN_TAPS; i++) {
      column +=
        texture(u_scene, vec2(cx, (float(i) + 0.5) / float(COLUMN_TAPS))).rgb;
    }
    column /= float(COLUMN_TAPS);

    float dy = v_uv.y - 0.5;
    float reach = 0.02 + 0.03 * collapse;
    light +=
      column *
      mix(vec3(1.0), u_phosphor, 0.65) *
      exp(-(dy * dy) / (reach * reach)) *
      bleed *
      0.9;
  }

  if (pinch > 0.0) {
    vec2 d = (v_uv - 0.5) * vec2(u_aspect, 1.0);
    float radius = max(0.045 * glow, 0.0005);
    light +=
      u_phosphor *
      exp(-dot(d, d) / (radius * radius)) *
      smoothstep(0.0, 0.5, pinch) *
      1.15;
  }

  light *= pow(max(1.0 - decayed, 0.0001), DECAY_CURVE);

  float blackout = smoothstep(0.0, BLACKOUT_IN, p);
  outColor = vec4(
    clamp(light, 0.0, 1.0),
    mix(texture(u_scene, v_uv).a, 1.0, blackout)
  );
}`,C=(e,n,t)=>Math.min(t,Math.max(n,e));function te(e){const n=e.replace("#",""),t=n.length===3?n.split("").map(a=>a+a).join(""):n,r=Number.parseInt(t,16);return Number.isNaN(r)?[1,1,1]:[(r>>16&255)/255,(r>>8&255)/255,(r&255)/255]}function H(e,n){const{durationInFrames:t=v.durationInFrames,delay:r=v.delay}=e;return C((n-r)/Math.max(1,t),0,1)}const re=K(ee,({gl:e,uniform:n,width:t,height:r,frame:a,passedProps:l})=>{const{gain:i=v.gain,afterglow:u=v.afterglow,phosphor:p=v.phosphor}=l;e.uniform1f(n("u_progress"),H(l,a)),e.uniform2f(n("u_resolution"),t,r),e.uniform1f(n("u_gain"),i),e.uniform1f(n("u_afterglow"),u),e.uniform3fv(n("u_phosphor"),te(p))}),ne=e=>{const n=g(),{children:t,gain:r=v.gain,afterglow:a=v.afterglow,phosphor:l=v.phosphor}=e,i=H(e,n),u=C(i/P,0,1),p=C((i-P)/(w-P),0,1),E=C((i-w)/(1-w),0,1),_=F**u,x=O**p,T=(1/(_*x))**M,R=(1-E)**B;return h.jsxs(N,{children:[h.jsx(N,{style:{background:"#000000",opacity:C(i/G,0,1)}}),h.jsx(N,{style:{scale:`${x} ${_}`,filter:`brightness(${1+(T-1)*Math.max(r,0)})`,opacity:R},children:t}),h.jsx(N,{style:{background:`radial-gradient(circle at 50% 50%, ${l} 0%, transparent 55%)`,opacity:C(p*a,0,1)*R}})]})},ce=Z({shader:re,fallback:ne});export{ce as TvPowerOff};
