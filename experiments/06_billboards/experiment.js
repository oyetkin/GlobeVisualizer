// 06 particle billboards: soft camera-facing sprites where the baked volume has cloud, lit from its baked light, drawn back to front.
Lab.run({
  bake: true,
  controls(lab) { lab.P.pstride = lab.qn('pstride', 2); lab.slider('pstride', 'Sprite spacing', 2, 5, 1, true, v => v + ' voxels'); },
  init(lab) {
    const gl = lab.gl;
    this.prog = lab.program(lab.COMMON + `layout(location=0) in vec4 aP; layout(location=1) in float aA; uniform vec3 uRight, uUp; out vec2 vQ; out vec4 vC; out vec3 vW;
      void main(){ vec2 q = vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2. - 1.; vQ = q; vW = aP.xyz + (uRight * q.x + uUp * q.y) * aP.w;
        vC = vec4(tonemap(bakedLight(texture(uVol, volUVW(aP.xyz)), dot(normalize(aP.xyz - uCam), uSun))), aA); gl_Position = uVP * vec4(vW, 1.); }`,
      lab.COMMON + `in vec2 vQ; in vec4 vC; in vec3 vW; uniform float uGain; out vec4 o;
      void main(){ float r2 = dot(vQ, vQ); if (r2 > 1.) discard;
        float a = vC.a * exp(-3. * r2) * (1. - r2);
        if (uDetail > 0.) { float e = texture(uNoise, vW * uNoiseF * 3.9 + .37).g * uDetail * .7; a = clamp((a - e * .5) / (1. - e * .5), 0., 1.); }
        a *= uGain; o = vec4(vC.rgb * a, a); }`, 'billboards');
    this.vao = gl.createVertexArray(); this.buf = gl.createBuffer(); gl.bindVertexArray(this.vao); gl.bindBuffer(gl.ARRAY_BUFFER, this.buf);
    gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 4, gl.FLOAT, false, 20, 0); gl.vertexAttribDivisor(0, 1);
    gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 1, gl.FLOAT, false, 20, 16); gl.vertexAttribDivisor(1, 1); gl.bindVertexArray(null);
    this.n = 0; this.sorted = null;
  },
  scatter(lab) {                 // read the baked density back and put a sprite in every occupied cell of a coarser lattice
    const gl = lab.gl, [W, H, D] = lab.VOL, px = new Uint8Array(W * H * 4), sx = lab.P.pstride | 0, cell = 2 / W * sx;
    const sy = Math.max(1, Math.round(cell * .6 / (lab.S.ymax / D))), out = []; let seed = 12345;
    const rnd = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296);
    gl.bindFramebuffer(gl.FRAMEBUFFER, lab.fbo);
    for (let k = sy >> 1; k < D; k += sy) {
      gl.framebufferTextureLayer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, lab.densTex, 0, k); gl.readPixels(0, 0, W, H, gl.RGBA, gl.UNSIGNED_BYTE, px);
      for (let j = sx >> 1; j < H; j += sx) for (let i = sx >> 1; i < W; i += sx) {
        const d = px[(j * W + i) * 4] / 255; if (d < .06) continue;
        const r = cell * (1.25 + .5 * rnd());
        out.push((i + .5 + (rnd() - .5) * sx) / W * 2 - 1, (k + .5 + (rnd() - .5) * sy) / D * lab.S.ymax, (j + .5 + (rnd() - .5) * sx) / H * 2 - 1, r, 1 - Math.exp(-d * lab.P.sigma * r * .55));
      }
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    this.pts = new Float32Array(out); this.n = out.length / 5; this.sorted = new Float32Array(out.length); this.order = new Uint32Array(this.n); this.key = new Float32Array(this.n);
  },
  frame(lab, rebaked) {
    const gl = lab.gl, S = lab.S, p = this.prog; if (rebaked || !this.pts) this.scatter(lab);
    const f = [lab.cam.target[0] - S.eye[0], lab.cam.target[1] - S.eye[1], lab.cam.target[2] - S.eye[2]], fl = Math.hypot(...f); f[0] /= fl; f[1] /= fl; f[2] /= fl;
    const rl = Math.hypot(f[2], f[0]) || 1, right = [-f[2] / rl, 0, f[0] / rl], up = [right[1] * f[2] - right[2] * f[1], right[2] * f[0] - right[0] * f[2], right[0] * f[1] - right[1] * f[0]];
    if (rebaked || lab.moved || !this.ready) {                              // back to front along the view direction
      const { pts, key, order, sorted, n } = this;
      for (let i = 0; i < n; i++) { order[i] = i; key[i] = pts[i * 5] * f[0] + pts[i * 5 + 1] * f[1] + pts[i * 5 + 2] * f[2]; }
      order.sort((a, b) => key[b] - key[a]);
      for (let i = 0; i < n; i++) sorted.set(pts.subarray(order[i] * 5, order[i] * 5 + 5), i * 5);
      gl.bindBuffer(gl.ARRAY_BUFFER, this.buf); gl.bufferData(gl.ARRAY_BUFFER, sorted, gl.DYNAMIC_DRAW); this.ready = true;
    }
    if (!lab.overlay) lab.drawGround();                                     // in an overlay page the other experiment has drawn the scene
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.useProgram(p); lab.common(p); gl.uniform1f(p.u('uGain'), lab.spriteGain ?? 1);
    gl.uniform3fv(p.u('uRight'), right); gl.uniform3f(p.u('uUp'), -up[0], -up[1], -up[2]);
    gl.bindVertexArray(this.vao); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, this.n); gl.bindVertexArray(null); gl.disable(gl.BLEND);
    document.querySelector('#cap span').dataset.n = this.n;
  },
});
