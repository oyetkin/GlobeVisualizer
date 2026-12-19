# Cloud experiments

Six ways (and five overlays of them) to turn a flat satellite cloud sample into 3D clouds, side by side, to pick one for the VR globe.
Each experiment takes a **cloud PNG** and writes one self-contained HTML5 page (WebGL2, no libraries, about 0.4 MB).

- Write-up with pictures, references and a recommendation: [cloud_experiment_results.pdf](cloud_experiment_results.pdf)
- Live pages: <https://oyetkin.github.io/GlobeVisualizer/experiments/gallery/> (drag to orbit, scroll or pinch to zoom; frame rate top right)
- Stills: [results/](results/)

![inputs](results/inputs.png)
*The three samples (24 Jul 2024 09:00 UTC, each about 2,500 km across): Typhoon Gaemi east of Taiwan, convection over West Africa,
a front and low in the southern Indian Ocean. Rows: opacity, cloud-top height, surface.*

![sahel close-up](results/sahel_closeup.png)
*West Africa sample, low view, all six experiments (Height × 20).*

## Run

```bash
pip install numpy pillow scipy                    # already needed by the globe
./extract_sample.py BUILD_DIR --lat 22.5 --lon 124 --name typhoon      # cut a sample from a globe build (frames_w*/globe_*)
./05_baked_volume/make.py samples/typhoon.png -o typhoon.html          # one experiment, one page
./build_all.sh                                    # every experiment x every sample -> gallery/
```

Page address options: `?steps=32&scale=0.5&exag=30&az=120&el=20` (see `lab/viewer.js`).

## The cloud PNG

Grey + alpha PNG: **alpha = cloud opacity, grey = cloud-top height** (0..255 = 0..`zmax_m`). Optional text fields: `km_per_px`,
`zmax_m`, `sun_az`, `sun_el`, `name`. `NAME_ground.jpg` next to it is drawn under the clouds. A PNG without alpha also works
(brightness is used as opacity; brighter is assumed taller). Override with `--km-per-px`, `--zmax`, `--ground`.

## The experiments

| | Experiment | Idea | After |
|---|---|---|---|
| 01 | `01_heightfield` | Baseline: the top as one displaced, shaded surface (the globe today) | Gardner 1985 |
| 02 | `02_shells` | Up to 96 see-through layers slicing a baked 3D texture (density + light) | Kajiya & Kay 1989; Lengyel et al. 2001 |
| 03 | `03_raymarch_nubis` | Ray-marched procedural volume, Nubis lighting | Schneider & Vos 2015; Schneider 2017 |
| 04 | `04_raymarch_multiscatter` | Same volume, physically based light: multi-scattering octaves, Mie-fit phase function | Hillaire 2016; Wrenninge et al. 2013; Jendersie & d'Eon 2023 |
| 05 | `05_baked_volume` | Ray march through a 3D texture with density and light baked on the GPU | Schneider 2023 (Nubis Cubed); Dobashi et al. 2000; Harris & Lastra 2001 |
| 06 | `06_billboards` | Soft camera-facing sprites placed in the volume, lit from the baked light | Dobashi et al. 1998, 2000; Harris & Lastra 2001 |
| 07 | `07_baked_volume_plus_billboards` | Overlay: 05 with the sprites of 06 blended over it | 05 + 06 |
| 08 | `08_multiscatter_plus_billboards` | Overlay: 04 with the sprites of 06 blended over it | 04 + 06 |
| 09 | `09_shells_plus_billboards` | Overlay: 02 with the sprites of 06 blended over it | 02 + 06 |
| 10 | `10_baked_volume_plus_multiscatter` | Overlay: 05 cross-faded with 04 | 05 + 04 |
| 11 | `11_baked_volume_plus_shells` | Overlay: 05 with the layers of 02 blended over it | 05 + 02 |

The overlays (07 to 11) run two experiments in one page (`lab/overlay.js`) and have a **Merge** slider: 0 is the first method
alone, 1 is the second alone (`?merge=0.35` in the address).
- Second method see-through (sprites, shells: 07, 08, 09, 11): 0.5 is both at full strength; toward either end the other thins
  out. Start value 0.35.
- Second method fills the screen (10): Merge is a cross-fade of the two pictures. Start value 0.5. Between the ends the page
  pays for both ray marches.

![overlays](results/overlays_closeup.png)
*Overlays at their start values, low view. Columns: 07, 08, 09, 10, 11. Rows: West Africa, typhoon, Southern Ocean front.*

All share one cloud model (`shape()` in `lab/viewer.js`): measured coverage and top, an estimated base (deep where cloud is opaque,
a thin sheet where it is faint), a rounded vertical profile, Perlin-Worley noise that bends the outline and erodes low-coverage
cloud, and finer Worley noise at the edges. The 3D noise is generated on the GPU when the page loads.

## Files

- `lab/cloudlab.py` reads the PNG, prepares the maps (R coverage, G top, B base) and writes the page.
- `lab/viewer.js` is the shared runtime: camera, controls, noise, optional volume bake, shared GLSL, FPS meter.
- `NN_name/make.py` + `experiment.js` are one experiment each (07 to 11 have only `make.py`: they combine two others through `lab/overlay.js`). `samples/` holds the inputs, `results/` the stills and
  `make_report.py` (rebuilds the PDF), `gallery/` the built pages.

Limits: flat patch, not yet the sphere; cloud bases are estimated; samples are about 10 km per pixel, so everything finer is
procedural; frame rates on a headset still have to be measured (open a gallery page in the Quest browser).
