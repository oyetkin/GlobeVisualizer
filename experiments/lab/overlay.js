// Overlay of two experiments in one page: Lab.parts[0] draws the scene, Lab.parts[1] is blended over it.
// Merge: 0 = the first alone, 1 = the second alone.
//  - second is sprites or shells (see-through): 0.5 = both at full strength; toward either end the other thins out
//    (the first by scaling its density, the second by scaling its density or sprite opacity).
//  - second fills the screen (a ray marcher): Merge is a cross-fade of the two pictures.
// Everything baked is shared, so both are lit from the same 3D texture where they use it.
(() => {
  const [base, over] = Lab.parts, both = (a, b) => a && b && a !== b ? `${a} / ${b}` : (a || b);
  Lab.run({
    bake: true, steps: base.steps || over.steps, stepsLabel: both(base.stepsLabel, over.stepsLabel),
    stepsMin: Math.min(base.stepsMin || 8, over.stepsMin || 8), stepsMax: Math.max(base.stepsMax || 128, over.stepsMax || 128),
    controls(lab) {
      lab.P.merge = lab.qn('merge', over.opaque ? .5 : .35); lab.slider('merge', 'Merge: first ↔ second', 0, 1, .05, false, v => v.toFixed(2));
      base.controls && base.controls(lab); over.controls && over.controls(lab);
    },
    init(lab) { base.init && base.init(lab); over.init && over.init(lab); },
    frame(lab, rebaked) {
      const gl = lab.gl, m = lab.P.merge;
      if (over.opaque) {
        if (m < 1) base.frame(lab, rebaked);
        if (m > 0) { lab.overlay = m < 1; if (m < 1) { gl.enable(gl.BLEND); gl.blendColor(0, 0, 0, m); gl.blendFunc(gl.CONSTANT_ALPHA, gl.ONE_MINUS_CONSTANT_ALPHA); }
          over.frame(lab, rebaked); lab.overlay = false; gl.disable(gl.BLEND); }
        return;
      }
      lab.sigmaScale = Math.min(1, 2 * (1 - m)); base.frame(lab, rebaked);
      if (m > 0) { lab.overlay = true; lab.spriteGain = lab.sigmaScale = Math.min(1, 2 * m); over.frame(lab, rebaked); lab.overlay = false; }
      lab.sigmaScale = 1;
    },
  });
})();
