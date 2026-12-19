// 05 baked volume: density and light live in a small 3D texture; the view ray needs one texture read per step.
Lab.run({
  opaque: true, bake: true, steps: 48, stepsLabel: 'View steps', stepsMin: 6, stepsMax: 128,
  init(lab) {
    this.prog = lab.program(lab.FSQ, lab.COMMON + `out vec4 o;
      void main(){ ${lab.RAY}
        if (tb.y > tb.x) { float dt = (tb.y - tb.x) / float(uSteps), t = tb.x + dt * ign(gl_FragCoord.xy + uFrame * 5.588), T = 1., c = dot(rd, uSun); vec3 L = vec3(0.);
          for (int i = 0; i < uSteps * 2 && t < tb.y; i++) { vec3 p = ro + rd * t; vec4 v = texture(uVol, volUVW(p)); float d = v.r;
            if (d < .004) { t += dt * 1.6; continue; }                        // open air: long strides; in cloud: short steps
            float st = dt * .6;
            if (uDetail > 0.) { float e = texture(uNoise, p * uNoiseF * 3.9 + .37).g * uDetail * .6; d = clamp((d - e) / (1. - e), 0., 1.); }   // fine detail the voxels can't hold
            float Ti = exp(-d * uSigma * st); L += T * bakedLight(v, c) * (1. - Ti); T *= Ti; if (T < .01) break;
            t += st; }
          col = col * T + L; }
        o = vec4(tonemap(col), 1.); }`, 'baked volume');
  },
  frame(lab) { if (!lab.overlay) lab.gl.disable(lab.gl.BLEND); lab.fullscreen(this.prog); },
});
