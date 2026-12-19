// Overlay of two experiments: Lab.parts[0] draws the scene (a volume method), Lab.parts[1] (the billboards) is blended over it.
// Merge: 0 = the volume alone, 0.5 = both at full strength, 1 = the sprites alone. Toward either end the other one thins out:
// the volume by scaling its density, the sprites by scaling their opacity. Both are lit from the same baked light.
(() => {
  const [base, over] = Lab.parts;
  Lab.run({
    bake: true, steps: base.steps, stepsLabel: base.stepsLabel, stepsMin: base.stepsMin, stepsMax: base.stepsMax,
    controls(lab) {
      lab.P.merge = lab.qn('merge', .35); lab.slider('merge', 'Merge: volume ↔ sprites', 0, 1, .05, false, v => v.toFixed(2));
      base.controls && base.controls(lab); over.controls && over.controls(lab);
    },
    init(lab) { base.init && base.init(lab); over.init && over.init(lab); },
    frame(lab, rebaked) {
      const m = lab.P.merge;
      lab.sigmaScale = Math.min(1, 2 * (1 - m)); base.frame(lab, rebaked); lab.sigmaScale = 1;
      if (m > 0) { lab.overlay = true; lab.spriteGain = Math.min(1, 2 * m); over.frame(lab, rebaked); lab.overlay = false; }
    },
  });
})();
