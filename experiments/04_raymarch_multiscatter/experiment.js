// 04 ray march, physically based lighting (Hillaire 2016; Wrenninge et al. 2013; Jendersie & d'Eon 2023)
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
RUN(`// water-droplet phase function: Henyey-Greenstein forward peak blended with Draine's function (Jendersie & d'Eon's fit, 12 um droplets)
  float mie(float c){ const float dm = 12.;
    float gH = exp(-.0990567 / (dm - 1.67154)), gD = exp(-2.20679 / (dm + 3.91029) - .428934), al = exp(3.62489 - 8.29288 / (dm + 5.52825)), w = exp(-.599085 / (dm - .641583) - .665888);
    float g2 = gD * gD, dr = (1. - g2) * (1. + al * c * c) / (4. * PI * (1. + al * (1. + 2. * g2) / 3.) * pow(1. + g2 - 2. * gD * c, 1.5));
    return min(mix(hg(c, gH), dr, w), 4.); }
  // multiple scattering as octaves: each reaches twice as deep with half the energy and a flatter phase function
  vec3 shade(vec3 p, float d, float hr, float tau, float c, vec3 f){
    float ph = mie(c), Ls = 0., a = 1., b = 1., k = 1.;
    for (int n = 0; n < 4; n++) { Ls += b * exp(-tau * a) * mix(1. / (4. * PI), ph, k); a *= .5; b *= .5; k *= .5; }
    float sky = exp(-(f.y - p.y) * uSigma * d * .3);                       // how much open sky this point sees above it
    return uSunCol * Ls + uSky * (.25 + sky); }`);
