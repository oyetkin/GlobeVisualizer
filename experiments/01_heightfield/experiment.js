// 01 height field (baseline): the cloud top as one displaced, shaded surface; what the globe draws today.
Lab.run({
  init(lab) {
    const DOME = `// top surface sloping down to the cloud edge, so the sheet closes onto the ground side
      float dome(vec2 xz){ float ab = textureLod(uMaps, xz * .5 + .5, 3.).r, t = smoothstep(.03, .55, ab); return field(xz).y * pow(t, .6); }`;
    this.N = 384;
    this.prog = lab.program(lab.COMMON + DOME + `uniform float uN; out vec3 vP;
      void main(){ vec2 uv = vec2(float(gl_VertexID >> 1), float(gl_InstanceID + (gl_VertexID & 1))) / uN, xz = uv * 2. - 1.;
        vP = vec3(xz.x, dome(xz) + .002, xz.y); gl_Position = uVP * vec4(vP, 1.); }`,
      lab.COMMON + DOME + `in vec3 vP; out vec4 o;
      void main(){ float a = field(vP.xz).x * smoothstep(1., .9, max(abs(vP.x), abs(vP.z))); if (a < .01) discard;
        float n = texture(uNoise, vec3(vP.x, vP.y * .5, vP.z) * uNoiseF * 1.7).r;                     // billows feather the edges and bump the top
        a = clamp(a * (1. + (n - .5) * 2. * uErode * (1. - a)), 0., 1.); if (a < .01) discard;
        float e = .008, b = uDetail * .012;
        #define HH(q) (dome(q) + b * texture(uNoise, vec3((q).x, vP.y * .5, (q).y) * uNoiseF * 1.7).r)
        vec3 nrm = normalize(vec3(HH(vP.xz - vec2(e, 0.)) - HH(vP.xz + vec2(e, 0.)), 2. * e, HH(vP.xz - vec2(0., e)) - HH(vP.xz + vec2(0., e))));
        float sh = 1.;                                                                               // shadow from taller cloud toward the sun
        for (int i = 1; i <= 6; i++) { float t = .012 * float(i * i); sh = min(sh, clamp(1. - (dome(vP.xz + uSun.xz * t) - (vP.y + uSun.y * t)) / .02, 0., 1.)); }
        float wrap = clamp((dot(nrm, uSun) + .5) / 1.5, 0., 1.);
        vec3 c = uSunCol / (4. * PI) * (.12 + .8 * wrap * mix(.35, 1., sh)) + uSky * .6;
        o = vec4(tonemap(c) * a, a); }`, 'heightfield');
  },
  frame(lab) {
    const gl = lab.gl; lab.drawGround();
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.useProgram(this.prog); lab.common(this.prog);
    gl.uniform1f(this.prog.u('uN'), this.N); gl.bindVertexArray(lab.tri); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 2 * (this.N + 1), this.N); gl.disable(gl.BLEND);
  },
});
