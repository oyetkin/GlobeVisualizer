// 02 stacked shells: K see-through horizontal layers slice the baked volume (density + light). No ray marching.
Lab.run({
  bake: true, steps: 32, stepsLabel: 'Layers', stepsMin: 2, stepsMax: 96,
  init(lab) {
    this.prog = lab.program(lab.COMMON + `uniform float uY; out vec3 vP;
      void main(){ vec2 q = vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2. - 1.; vP = vec3(q.x, uY, q.y); gl_Position = uVP * vec4(vP, 1.); }`,
      lab.COMMON + `in vec3 vP; uniform float uDy; out vec4 o;
      void main(){ vec4 v = texture(uVol, volUVW(vP)); float d = v.r; if (d < .004) discard;
        if (uDetail > 0.) { float e = texture(uNoise, vP * uNoiseF * 3.9 + .37).g * uDetail * .6; d = clamp((d - e) / (1. - e), 0., 1.); }
        vec3 rd = normalize(vP - uCam);
        float a = 1. - exp(-d * uSigma * uDy / max(abs(rd.y), .12));          // a layer is thicker along a slanted view
        o = vec4(tonemap(bakedLight(v, dot(rd, uSun))) * a, a); }`, 'shells');
  },
  frame(lab) {
    const gl = lab.gl, K = lab.P.steps | 0, dy = lab.S.ymax / K, p = this.prog; if (!lab.overlay) lab.drawGround();   // in an overlay page the scene is already drawn
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.useProgram(p); lab.common(p); gl.uniform1f(p.u('uDy'), dy); gl.bindVertexArray(lab.tri);
    const draw = i => { gl.uniform1f(p.u('uY'), (i + .5) * dy); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); };
    const kc = Math.min(K, Math.max(0, Math.floor(lab.S.eye[1] / dy)));     // far to near: layers above the eye from the top down, then those below from the bottom up
    for (let i = K - 1; i >= kc; i--) draw(i);
    for (let i = 0; i < kc; i++) draw(i);
    gl.disable(gl.BLEND);
  },
});
