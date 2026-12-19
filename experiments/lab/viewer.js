// Shared runtime of the cloud experiments: raw WebGL2, no libraries.
// The sample is a flat patch: x east, z south, both -1..1; y up, in the same units, exaggerated by Height x.
// Provides: camera and controls, the maps texture (R coverage, G top, B base), a tileable 3D noise texture made on the GPU
// (R Perlin-Worley, G Worley fBm, B and A two Perlin fBm), an optional baked volume (density + light), shared GLSL, and an FPS meter.
'use strict';
const Lab = (() => {
const $ = s => document.querySelector(s);
const CFG = JSON.parse($('#cfg').textContent), Q = new URLSearchParams(location.search), STILL = Q.get('still') === '1';
const qn = (k, d) => Q.has(k) ? +Q.get(k) : d;
const canvas = $('#c');
const gl = canvas.getContext('webgl2', { antialias: false, alpha: false, preserveDrawingBuffer: STILL, powerPreference: 'high-performance' });
const fail = m => { $('#err').textContent += m + '\n'; console.error(m); };
if (!gl) { fail('This page needs WebGL2.'); throw new Error('no webgl2'); }

// ---------- small matrix kit (column-major)
const M = {
  persp(fovy, asp, n, f) { const t = 1 / Math.tan(fovy / 2), o = new Float32Array(16); o[0] = t / asp; o[5] = t; o[10] = (f + n) / (n - f); o[11] = -1; o[14] = 2 * f * n / (n - f); return o; },
  look(e, c, up) {
    const z = norm(sub(e, c)), x = norm(cross(up, z)), y = cross(z, x);
    return new Float32Array([x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -dot(x, e), -dot(y, e), -dot(z, e), 1]);
  },
  mul(a, b) { const o = new Float32Array(16); for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) { let s = 0; for (let k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = s; } return o; },
  inv(m) {
    const o = new Float32Array(16), a = m, b00 = a[0] * a[5] - a[1] * a[4], b01 = a[0] * a[6] - a[2] * a[4], b02 = a[0] * a[7] - a[3] * a[4], b03 = a[1] * a[6] - a[2] * a[5],
      b04 = a[1] * a[7] - a[3] * a[5], b05 = a[2] * a[7] - a[3] * a[6], b06 = a[8] * a[13] - a[9] * a[12], b07 = a[8] * a[14] - a[10] * a[12], b08 = a[8] * a[15] - a[11] * a[12],
      b09 = a[9] * a[14] - a[10] * a[13], b10 = a[9] * a[15] - a[11] * a[13], b11 = a[10] * a[15] - a[11] * a[14];
    const d = 1 / (b00 * b11 - b01 * b10 + b02 * b09 + b03 * b08 - b04 * b07 + b05 * b06);
    o[0] = (a[5] * b11 - a[6] * b10 + a[7] * b09) * d; o[1] = (a[2] * b10 - a[1] * b11 - a[3] * b09) * d; o[2] = (a[13] * b05 - a[14] * b04 + a[15] * b03) * d; o[3] = (a[10] * b04 - a[9] * b05 - a[11] * b03) * d;
    o[4] = (a[6] * b08 - a[4] * b11 - a[7] * b07) * d; o[5] = (a[0] * b11 - a[2] * b08 + a[3] * b07) * d; o[6] = (a[14] * b02 - a[12] * b05 - a[15] * b01) * d; o[7] = (a[8] * b05 - a[10] * b02 + a[11] * b01) * d;
    o[8] = (a[4] * b10 - a[5] * b08 + a[7] * b06) * d; o[9] = (a[1] * b08 - a[0] * b10 - a[3] * b06) * d; o[10] = (a[12] * b04 - a[13] * b02 + a[15] * b00) * d; o[11] = (a[9] * b02 - a[8] * b04 - a[11] * b00) * d;
    o[12] = (a[5] * b07 - a[4] * b09 - a[6] * b06) * d; o[13] = (a[0] * b09 - a[1] * b07 + a[2] * b06) * d; o[14] = (a[13] * b01 - a[12] * b03 - a[14] * b00) * d; o[15] = (a[8] * b03 - a[9] * b01 + a[10] * b00) * d;
    return o;
  },
};
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]], dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = a => { const l = Math.hypot(...a) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };

// ---------- parameters and controls
const P = { az: qn('az', CFG.sunAz), el: qn('el', Math.max(8, CFG.sunEl)), exag: qn('exag', CFG.exag), sigma: qn('sigma', 110), erode: qn('erode', .8),
  detail: qn('detail', .5), nf: qn('nf', 3.4), scale: qn('scale', .75), expo: qn('expo', .62), spin: false };
const cam = { yaw: qn('yaw', 25) * Math.PI / 180, pitch: qn('pitch', 28) * Math.PI / 180, dist: qn('dist', 2.6), target: [0, .05, 0] };
let dirty = true, moved = true;                     // dirty: baked data is out of date;  moved: the camera changed
const ctl = $('#ctl');
function slider(key, label, min, max, step, rebake = true, fmt = v => v) {
  const l = document.createElement('label'); l.innerHTML = `<span>${label}</span><output></output><input type="range" min="${min}" max="${max}" step="${step}">`;
  const i = l.querySelector('input'), o = l.querySelector('output'); i.value = P[key]; o.textContent = fmt(+i.value);
  i.addEventListener('input', () => { P[key] = +i.value; o.textContent = fmt(P[key]); if (rebake) dirty = true; }); ctl.appendChild(l);
}
function checkbox(key, label, rebake = false) {
  const l = document.createElement('label'); l.className = 'chk'; l.innerHTML = `<input type="checkbox"><span>${label}</span>`;
  const i = l.querySelector('input'); i.checked = !!P[key]; i.addEventListener('input', () => { P[key] = i.checked; if (rebake) dirty = true; }); ctl.appendChild(l);
}
const drags = new Map(); let pinch0 = 0;
canvas.addEventListener('pointerdown', e => { canvas.setPointerCapture(e.pointerId); drags.set(e.pointerId, [e.clientX, e.clientY]); pinch0 = 0; });
canvas.addEventListener('pointerup', e => drags.delete(e.pointerId)); canvas.addEventListener('pointercancel', e => drags.delete(e.pointerId));
canvas.addEventListener('pointermove', e => {
  const d = drags.get(e.pointerId); if (!d) return;
  if (drags.size === 1) { cam.yaw -= (e.clientX - d[0]) * .006; cam.pitch = Math.min(1.5, Math.max(.03, cam.pitch + (e.clientY - d[1]) * .006)); }
  drags.set(e.pointerId, [e.clientX, e.clientY]);
  if (drags.size === 2) { const [a, b] = [...drags.values()], s = Math.hypot(a[0] - b[0], a[1] - b[1]); if (pinch0) cam.dist = Math.min(8, Math.max(.25, cam.dist * pinch0 / s)); pinch0 = s; }
  moved = true;
});
canvas.addEventListener('wheel', e => { e.preventDefault(); cam.dist = Math.min(8, Math.max(.25, cam.dist * Math.exp(e.deltaY * .0012))); moved = true; }, { passive: false });

// ---------- GL helpers
function program(vs, fs, name = '') {
  const mk = (t, src) => { const s = gl.createShader(t); gl.shaderSource(s, '#version 300 es\n' + src); gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) fail(`${name} ${t === gl.VERTEX_SHADER ? 'vertex' : 'fragment'} shader: ${gl.getShaderInfoLog(s)}`); return s; };
  const p = gl.createProgram(); gl.attachShader(p, mk(gl.VERTEX_SHADER, vs)); gl.attachShader(p, mk(gl.FRAGMENT_SHADER, fs)); gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) fail(`${name} link: ${gl.getProgramInfoLog(p)}`);
  const locs = {}; p.u = n => (n in locs ? locs[n] : (locs[n] = gl.getUniformLocation(p, n))); return p;
}
function tex2D(img, mips = true) {
  const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, img);
  if (mips) gl.generateMipmap(gl.TEXTURE_2D);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, mips ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE); return t;
}
function tex3D(w, h, d, fmt, levels = 1, wrap = gl.CLAMP_TO_EDGE) {
  const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_3D, t); gl.texStorage3D(gl.TEXTURE_3D, levels, fmt, w, h, d);
  gl.texParameteri(gl.TEXTURE_3D, gl.TEXTURE_MIN_FILTER, levels > 1 ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR); gl.texParameteri(gl.TEXTURE_3D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T, gl.TEXTURE_WRAP_R]) gl.texParameteri(gl.TEXTURE_3D, k, wrap);
  t.size = [w, h, d]; return t;
}
const tri = gl.createVertexArray();                 // a full-screen triangle needs no buffers (gl_VertexID)
const FSQ = `void main(){ gl_Position = vec4(vec2(gl_VertexID & 1, gl_VertexID >> 1) * 4. - 1., 0., 1.); }`;
const fbo = gl.createFramebuffer();
function renderLayers(tex, prog, set) {             // run a fragment shader over every layer of a 3D texture
  const [w, h, d] = tex.size; gl.bindFramebuffer(gl.FRAMEBUFFER, fbo); gl.viewport(0, 0, w, h); gl.disable(gl.BLEND); gl.useProgram(prog); gl.bindVertexArray(tri); set && set(prog);
  for (let z = 0; z < d; z++) { gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, tex, 0, z); gl.uniform1f(prog.u('uLayer'), (z + .5) / d); gl.drawArrays(gl.TRIANGLES, 0, 3); }
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
}

// ---------- tileable 3D noise, made once on the GPU (after Schneider's Perlin-Worley recipe)
const NOISE_FS = `precision highp float; precision highp int; uniform float uLayer; out vec4 o; const float N = 64.;
vec3 hash3(ivec3 p){ uvec3 x = uvec3(p); x = x * 1664525u + 1013904223u; x.x += x.y * x.z; x.y += x.z * x.x; x.z += x.x * x.y; x ^= x >> 16u;
  x.x += x.y * x.z; x.y += x.z * x.x; x.z += x.x * x.y; return vec3(x) * (1. / 4294967295.); }
float worley(vec3 p, int f){ p *= float(f); ivec3 c = ivec3(floor(p)); vec3 fr = fract(p); float d = 1.;
  for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) for (int k = -1; k <= 1; k++) { ivec3 q = ivec3(i, j, k);
    vec3 r = vec3(q) + hash3(((c + q) % f + f) % f + ivec3(f * 7)) - fr; d = min(d, dot(r, r)); }
  return 1. - min(sqrt(d), 1.); }
float perlin(vec3 p, int f, int sd){ p *= float(f); ivec3 c = ivec3(floor(p)); vec3 fr = fract(p), u = fr * fr * fr * (fr * (fr * 6. - 15.) + 10.); float n = 0.;
  for (int i = 0; i < 8; i++) { ivec3 q = ivec3(i & 1, (i >> 1) & 1, (i >> 2) & 1); vec3 g = normalize(hash3((c + q) % f + ivec3(f * sd)) * 2. - 1.);
    vec3 w = mix(1. - u, u, vec3(q)); n += w.x * w.y * w.z * dot(g, fr - vec3(q)); }
  return n; }
void main(){ vec3 p = vec3(gl_FragCoord.xy / N, uLayer);
  float pf = clamp((perlin(p, 4, 13) + perlin(p, 8, 13) * .5 + perlin(p, 16, 13) * .25) * .95 + .5, 0., 1.);
  float pg = clamp((perlin(p, 4, 29) + perlin(p, 8, 29) * .5 + perlin(p, 16, 29) * .25) * .95 + .5, 0., 1.);
  float w4 = worley(p, 4), w8 = worley(p, 8), w16 = worley(p, 16), w32 = worley(p, 32);
  float wf = w4 * .625 + w8 * .25 + w16 * .125, pw = wf + pf * (1. - wf);        // Perlin-Worley: remap(perlin, 0, 1, worley, 1)
  o = vec4(clamp((pw - .52) / .42, 0., 1.), w8 * .625 + w16 * .25 + w32 * .125, pg, pf); }`;
let noiseTex = null;
function makeNoise() {
  noiseTex = tex3D(64, 64, 64, gl.RGBA8, 7, gl.REPEAT); renderLayers(noiseTex, program(FSQ, NOISE_FS, 'noise'));
  gl.bindTexture(gl.TEXTURE_3D, noiseTex); gl.generateMipmap(gl.TEXTURE_3D);
}

// ---------- GLSL shared by every experiment
const COMMON = `precision highp float; precision highp int; precision highp sampler3D;
uniform mat4 uVP, uInvVP; uniform vec3 uCam, uSun, uSunCol, uSky; uniform vec2 uRes;
uniform float uHK, uYMax, uSigma, uErode, uDetail, uNoiseF, uHasGround, uExposure, uFrame; uniform int uSteps;
uniform sampler2D uMaps, uGround; uniform sampler3D uNoise, uVol;
const float PI = 3.14159265;
// coverage, cloud-top height and cloud-base height (world units) at a point of the patch
vec3 field(vec2 xz){ vec3 m = textureLod(uMaps, xz * .5 + .5, 0.).rgb; return vec3(m.r, m.g * uHK, m.b * uHK); }
// cloud density 0..1 (-1: no cloud anywhere near, safe to stride). The measured coverage and top, an estimated base, a rounded
// vertical profile; noise bends the outline (domain warp) and eats into the cloud where coverage is low (after Schneider's
// remap(noise, 1 - coverage, 1, 0, 1)); finer noise then frays the edges. f returns coverage, top and base at the (warped) spot
float shape(vec3 p, out vec3 f, bool detail){
  f = vec3(0.); if (textureLod(uMaps, p.xz * .5 + .5, 3.).r < .008) return -1.;
  vec4 nz = texture(uNoise, p * uNoiseF);
  f = field(p.xz + (nz.ba - .5) * uErode * .2);
  if (f.x < .02 || p.y >= f.y || p.y <= f.z) return 0.;
  float thick = max(f.y - f.z, 1e-4), hr = (p.y - f.z) / thick;
  float prof = smoothstep(0., .1, hr) * smoothstep(0., min(.5 * thick, uHK * .09), f.y - p.y);   // billows shape the top ~2 km, not the whole depth
  float cov = pow(f.x, .7) * mix(.3, 1., prof);
  float d = clamp((mix(1., nz.r, uErode) - (1. - cov)) / .3, 0., 1.) * mix(.55, 1., cov);
  if (detail && uDetail > 0. && d > 0.) { float hf = texture(uNoise, p * uNoiseF * 3.9 + .37).g; hf = mix(hf, 1. - hf, clamp(hr * 3., 0., 1.));
    float e = hf * uDetail * .6; d = clamp((d - e) / (1. - e), 0., 1.); }
  return d; }
float hg(float c, float g){ float g2 = g * g; return (1. - g2) / (4. * PI * pow(1. + g2 - 2. * g * c, 1.5)); }
// light stored in the baked volume (see bake): direct sun with a two-lobe phase function, plus the scattered-again part, plus sky
vec3 bakedLight(vec4 v, float c){ float ph = mix(hg(c, -.2), hg(c, .75), .65);
  return uSunCol * (v.g * v.g * ph + .875 * v.b * mix(1. / (4. * PI), ph, .35)) + uSky * v.a; }
float ign(vec2 px){ return fract(52.9829189 * fract(dot(px, vec2(.06711056, .00583715)))); }       // interleaved gradient noise
vec3 groundCol(vec3 p){ vec2 uv = p.xz * .5 + .5;
  vec3 g = uHasGround > .5 ? pow(texture(uGround, uv).rgb, vec3(2.2)) * 1.7 + .004 : vec3(.012, .03, .07);
  vec2 k = uSun.xz / max(uSun.y, .12) * .75, q = p.xz + k * field(p.xz).y; q = p.xz + k * field(q).y;      // shadow of the cloud sunward of here
  float a = textureLod(uMaps, q * .5 + .5, 1.5).r * step(abs(q.x), 1.) * step(abs(q.y), 1.);
  return g * (1. - .6 * a) * mix(.25, 1., clamp(uSun.y * 2.5, 0., 1.)); }
vec3 backCol(vec3 rd){ return mix(vec3(.004, .007, .016), vec3(.012, .022, .05), clamp(rd.y * .5 + .5, 0., 1.)); }
vec3 tonemap(vec3 c){ c *= uExposure; c = (c * (2.51 * c + .03)) / (c * (2.43 * c + .59) + .14); return pow(clamp(c, 0., 1.), vec3(1. / 2.2)); }
// where a ray meets the box that holds the clouds (x,z in -1..1, y in 0..uYMax): (near, far), far < near if it misses
vec2 slab(vec3 ro, vec3 rd){ vec3 i = 1. / rd, a = (vec3(-1., 0., -1.) - ro) * i, b = (vec3(1., uYMax, 1.) - ro) * i, lo = min(a, b), hi = max(a, b);
  return vec2(max(max(lo.x, lo.y), max(lo.z, 0.)), min(hi.x, min(hi.y, hi.z))); }
vec3 volUVW(vec3 p){ return vec3(p.x * .5 + .5, p.z * .5 + .5, p.y / uYMax); }
`;
// start of a full-screen fragment shader: the view ray, what lies behind the clouds, and the span to march
const RAY = `vec2 ndc = gl_FragCoord.xy / uRes * 2. - 1.; vec4 h0 = uInvVP * vec4(ndc, -1., 1.), h1 = uInvVP * vec4(ndc, 1., 1.);
  vec3 ro = h0.xyz / h0.w, rd = normalize(h1.xyz / h1.w - ro), col = backCol(rd); vec2 tb = slab(ro, rd);
  if (rd.y < 0.) { float tg = -ro.y / rd.y; vec3 g = ro + rd * tg; if (abs(g.x) <= 1. && abs(g.z) <= 1.) { col = groundCol(g); tb.y = min(tb.y, tg); } }
`;
const GROUND_FS = COMMON + `out vec4 o; void main(){ ${RAY} o = vec4(col, 1.); }`;      // ground + background only, linear colour

// ---------- baked volume: density, then light (after Dobashi 2000 / Harris & Lastra 2001: light the volume once, then just draw it)
const VOL = [qn('vol', 192), qn('vol', 192), qn('volh', 48)];
let densTex = null, volTex = null, bakeD = null, bakeL = null, bakeMs = 0;
function bake() {
  if (!densTex) {
    densTex = tex3D(...VOL, gl.R8); volTex = tex3D(...VOL, gl.RGBA8);
    bakeD = program(FSQ, COMMON + `uniform float uLayer; uniform vec2 uVolRes; out vec4 o;
      void main(){ vec2 uv = gl_FragCoord.xy / uVolRes; vec3 p = vec3(uv.x * 2. - 1., uLayer * uYMax, uv.y * 2. - 1.); vec3 f; o = vec4(max(shape(p, f, false), 0.)); }`, 'bake density');
    // R density, G sqrt(sun transmittance), B the same light after more scattering (Wrenninge's octaves: longer reach, weaker), A open sky above
    bakeL = program(FSQ, COMMON + `uniform float uLayer; uniform vec2 uVolRes; uniform sampler3D uDens; out vec4 o;
      float dens(vec3 p){ return texture(uDens, volUVW(p)).r; }
      void main(){ vec2 uv = gl_FragCoord.xy / uVolRes; vec3 p = vec3(uv.x * 2. - 1., uLayer * uYMax, uv.y * 2. - 1.);
        float s = min((uYMax - p.y) / max(uSun.y, .05), 1.4) / 20., tau = 0.;
        for (int i = 0; i < 20; i++) tau += dens(p + uSun * (s * (float(i) + .5)));
        tau *= s * uSigma;
        float u = (uYMax - p.y) / 6., tu = 0.; for (int i = 0; i < 6; i++) tu += dens(p + vec3(0., u * (float(i) + .5), 0.)); tu *= u * uSigma;
        float ms = (.5 * exp(-.5 * tau) + .25 * exp(-.25 * tau) + .125 * exp(-.125 * tau)) / .875;
        o = vec4(dens(p), sqrt(exp(-tau)), ms, exp(-.3 * tu)); }`, 'bake light');
  }
  const t0 = performance.now(), set = p => { common(p); gl.uniform2f(p.u('uVolRes'), VOL[0], VOL[1]); };
  renderLayers(densTex, bakeD, set);
  renderLayers(volTex, bakeL, p => { set(p); gl.activeTexture(gl.TEXTURE4); gl.bindTexture(gl.TEXTURE_3D, densTex); gl.uniform1i(p.u('uDens'), 4); });
  if (STILL) gl.finish(); bakeMs = performance.now() - t0;
}

// ---------- per-frame state and the uniforms every shader shares
const S = { vp: null, ivp: null, eye: [0, 0, 0], sun: [0, 1, 0], hk: 0, ymax: 0, frame: 0 };
function update() {
  const w = Math.max(2, Math.round(canvas.clientWidth * Math.min(devicePixelRatio || 1, 1.5) * P.scale)), h = Math.max(2, Math.round(canvas.clientHeight * Math.min(devicePixelRatio || 1, 1.5) * P.scale));
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
  const cp = Math.cos(cam.pitch); S.eye = [cam.target[0] + cam.dist * cp * Math.sin(cam.yaw), cam.target[1] + cam.dist * Math.sin(cam.pitch), cam.target[2] + cam.dist * cp * Math.cos(cam.yaw)];
  S.vp = M.mul(M.persp(40 * Math.PI / 180, w / h, .02, 30), M.look(S.eye, cam.target, [0, 1, 0])); S.ivp = M.inv(S.vp);
  const a = P.az * Math.PI / 180, e = P.el * Math.PI / 180; S.sun = [Math.sin(a) * Math.cos(e), Math.sin(e), -Math.cos(a) * Math.cos(e)];
  S.hk = CFG.zmaxKm * P.exag * 2 / CFG.widthKm; S.ymax = S.hk * CFG.maxTop * 1.04 + 1e-3;
}
let mapsTex = null, groundTex = null;
function common(p) {
  gl.uniformMatrix4fv(p.u('uVP'), false, S.vp); gl.uniformMatrix4fv(p.u('uInvVP'), false, S.ivp); gl.uniform3fv(p.u('uCam'), S.eye); gl.uniform3fv(p.u('uSun'), S.sun);
  const low = Math.min(1, Math.max(0, P.el / 25)), k = 4 * Math.PI * 1.05;                 // warmer, weaker sun near the horizon
  gl.uniform3f(p.u('uSunCol'), k, k * (.72 + .24 * low), k * (.5 + .4 * low)); gl.uniform3f(p.u('uSky'), .13, .19, .31);
  gl.uniform2f(p.u('uRes'), canvas.width, canvas.height);
  gl.uniform1f(p.u('uHK'), S.hk); gl.uniform1f(p.u('uYMax'), S.ymax); gl.uniform1f(p.u('uSigma'), P.sigma * lab.sigmaScale); gl.uniform1f(p.u('uErode'), P.erode); gl.uniform1f(p.u('uDetail'), P.detail);
  gl.uniform1f(p.u('uNoiseF'), P.nf); gl.uniform1f(p.u('uHasGround'), groundTex ? 1 : 0); gl.uniform1f(p.u('uExposure'), P.expo); gl.uniform1f(p.u('uFrame'), STILL ? 0 : S.frame % 64);
  gl.uniform1i(p.u('uSteps'), P.steps | 0);
  gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, mapsTex); gl.uniform1i(p.u('uMaps'), 0);
  gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, groundTex || mapsTex); gl.uniform1i(p.u('uGround'), 1);
  gl.activeTexture(gl.TEXTURE2); gl.bindTexture(gl.TEXTURE_3D, noiseTex); gl.uniform1i(p.u('uNoise'), 2);
  gl.activeTexture(gl.TEXTURE3); gl.bindTexture(gl.TEXTURE_3D, volTex || noiseTex); gl.uniform1i(p.u('uVol'), 3);
}
function fullscreen(prog, set) { gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, canvas.width, canvas.height); gl.useProgram(prog); common(prog); set && set(prog); gl.bindVertexArray(tri); gl.drawArrays(gl.TRIANGLES, 0, 3); }
let groundProg = null;
// for the mesh experiments: ground and background first (tone-mapped), then they blend their clouds over it in display colours
function drawGround() { groundProg ||= program(FSQ, GROUND_FS.replace('o = vec4(col, 1.)', 'o = vec4(tonemap(col), 1.)'), 'ground'); gl.disable(gl.BLEND); fullscreen(groundProg); }

// ---------- frame rate (and GPU time where the browser allows timer queries)
const TQ = gl.getExtension('EXT_disjoint_timer_query_webgl2'), F = { n: 0, t0: 0, fps: 0, ms: 0, gpu: null, pend: [], sum: 0, cnt: 0 };
function meter(t, draw) {
  let q = null; if (TQ && F.pend.length < 4) { q = gl.createQuery(); gl.beginQuery(TQ.TIME_ELAPSED_EXT, q); }
  draw(); if (q) { gl.endQuery(TQ.TIME_ELAPSED_EXT); F.pend.push(q); }
  while (F.pend.length && gl.getQueryParameter(F.pend[0], gl.QUERY_RESULT_AVAILABLE)) { const q0 = F.pend.shift(), ns = gl.getQueryParameter(q0, gl.QUERY_RESULT); gl.deleteQuery(q0);
    if (!gl.getParameter(TQ.GPU_DISJOINT_EXT)) { F.sum += ns / 1e6; F.cnt++; } }
  F.n++; if (!F.t0) { F.t0 = t; F.n = 0; return; }
  if (t - F.t0 < 500) return;
  F.fps = F.n * 1000 / (t - F.t0); F.ms = (t - F.t0) / F.n; F.gpu = F.cnt ? F.sum / F.cnt : null; F.n = 0; F.t0 = t; F.sum = F.cnt = 0;
  $('#fps').textContent = `${F.fps.toFixed(0)} fps · ${F.ms.toFixed(1)} ms` + (F.gpu != null ? ` · GPU ${F.gpu.toFixed(1)} ms` : '') + `\n${canvas.width}×${canvas.height}` + (lab.exp.bake ? ` · bake ${bakeMs.toFixed(0)} ms` : '');
}

// ---------- run an experiment: { steps: default or null, bake: true to use the baked volume, controls(lab), init(lab), frame(lab) }
const lab = { gl, CFG, P, S, cam, STILL, COMMON, RAY, FSQ, program, tex2D, tex3D, fullscreen, common, drawGround, slider, checkbox, tri, fail, qn, exp: null,
  get moved() { return moved; }, get volTex() { return volTex; }, get densTex() { return densTex; }, VOL, fbo };
async function run(exp) {
  lab.exp = exp; P.steps = qn('steps', exp.steps || 0);
  for (const im of [$('#maps'), $('#ground')]) if (im.getAttribute('src')) await im.decode().catch(() => {});
  gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
  mapsTex = tex2D($('#maps')); if (CFG.hasGround) groundTex = tex2D($('#ground'));
  makeNoise();
  slider('az', 'Sun direction', 0, 360, 1, true, v => v + '°'); slider('el', 'Sun height', 3, 90, 1, true, v => v + '°');
  slider('exag', 'Height ×', 1, 60, 1); slider('sigma', 'Density', 10, 300, 5); slider('erode', 'Billows', 0, 1, .05); slider('detail', 'Fine detail', 0, 1, .05, false);
  slider('nf', 'Billow size', 1, 6, .1, true, v => (CFG.widthKm / 2 / v / 4).toFixed(0) + ' km');
  if (exp.steps) slider('steps', exp.stepsLabel || 'Steps', exp.stepsMin || 8, exp.stepsMax || 128, 1, false);
  exp.controls && exp.controls(lab);
  slider('scale', 'Resolution', .25, 1, .05, false, v => Math.round(v * 100) + '%'); checkbox('spin', 'Turn slowly');
  update(); exp.init && exp.init(lab);
  const draw = () => { update(); if (exp.bake && dirty) bake(); exp.frame(lab, dirty); dirty = false; moved = false; S.frame++; };
  if (STILL) { draw(); gl.finish(); window.labReady = true; window.labDraw = () => { moved = dirty = true; draw(); const px = new Uint8Array(4), t = performance.now(); moved = true; draw(); gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, px); return performance.now() - t; }; return; }
  const loop = t => { if (P.spin) { cam.yaw += .002; moved = true; } meter(t, draw); requestAnimationFrame(loop); };
  requestAnimationFrame(loop);
}
// while lab.capture is set, experiments are collected in lab.parts instead of started, so an overlay page can combine them
lab.parts = []; lab.capture = false; lab.sigmaScale = 1; lab.overlay = false;
lab.run = e => lab.capture ? lab.parts.push(e) : run(e).catch(err => fail(String(err && err.stack || err)));
return lab;
})();
