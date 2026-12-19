// 03 ray march, Nubis style (Schneider 2015/2017)
// shared by 03 and 04: march the view ray through the procedural volume; each sample marches on toward the sun
const MARCH = shade => `uniform int uLSteps; out vec4 o;
  float lightTau(vec3 p){ float tau = 0., s = .012; vec3 q = p;
    for (int i = 0; i < uLSteps; i++) { q += uSun * s; if (q.y > uYMax) break; vec3 g; tau += max(shape(q, g, false), 0.) * s; s *= 1.6; }
    return tau * uSigma; }
  ${shade}
  void main(){ ${Lab.RAY}
    if (tb.y > tb.x) { float dt = (tb.y - tb.x) / float(uSteps), t = tb.x + dt * ign(gl_FragCoord.xy + uFrame * 5.588), T = 1., c = dot(rd, uSun); vec3 L = vec3(0.);
      for (int i = 0; i < uSteps * 2 && t < tb.y; i++) { vec3 p = ro + rd * t, f; float d = shape(p, f, true);
        if (d < 0.) { t += dt * 2.; continue; }                               // open air: long strides; near cloud: short steps
        float st = dt * .6;
        if (d > 0.) { float hr = clamp((p.y - f.z) / max(f.y - f.z, 1e-4), 0., 1.);
          vec3 S = shade(p, d, hr, lightTau(p), c, f);
          float Ti = exp(-d * uSigma * st); L += T * S * (1. - Ti); T *= Ti; if (T < .01) break; }   // energy-conserving step (Hillaire 2016)
        t += st; }
      col = col * T + L; }
    o = vec4(tonemap(col), 1.); }`;
const RUN = shade => Lab.run({ opaque: true, steps: 64, stepsLabel: "View steps", stepsMin: 8, stepsMax: 160,
  controls(lab) { lab.P.lsteps = lab.qn("lsteps", 6); lab.slider("lsteps", "Light steps", 1, 12, 1, false); },
  init(lab) { this.prog = lab.program(lab.FSQ, lab.COMMON + MARCH(shade), "raymarch"); },
  frame(lab) { if (!lab.overlay) lab.gl.disable(lab.gl.BLEND); lab.fullscreen(this.prog, p => lab.gl.uniform1i(p.u("uLSteps"), lab.P.lsteps)); } });
RUN(`// Nubis lighting: Beer's law with a floor so dense cloud never goes black, less in-scattering at thin edges and near the
  // base ("powder" / depth and vertical probability), Henyey-Greenstein with a narrow silver-lining lobe, height-based ambient
  vec3 shade(vec3 p, float d, float hr, float tau, float c, vec3 f){
    float atten = max(exp(-tau), exp(-tau * .25) * .7);
    float depthP = .05 + pow(d, mix(.5, 2., clamp((hr - .3) / .55, 0., 1.)));
    float vertP = pow(clamp(mix(.1, 1., (hr - .07) / .07), .1, 1.), .8);
    float ph = max(hg(c, .6), .6 * hg(c, .93));
    return uSunCol * atten * depthP * vertP * ph * 1.6 + uSky * mix(.45, 1.1, hr); }`);
