# GlobeVisualizer

Build a spinnable 3D globe of the **whole Earth at any moment since 2021**, from real geostationary
weather-satellite data: a cloud layer with true 3D cloud tops and shadows, day/night lighting from the
real sun position, a star map placed for that instant, and a pin on the city you choose. The result is a
**single self-contained HTML file**. Open it from disk or email it, with no server and no internet needed to view it.

[![The globe for İzmir, 24 July 2024, 12:00 local time](docs/izmir_globe.jpg)](https://oyetkin.github.io/GlobeVisualizer/docs/izmir.html)

**[▶ Open the interactive globe](https://oyetkin.github.io/GlobeVisualizer/docs/izmir.html)**: spin it, zoom in on the
3D clouds, hover the stars. It's the file the example below produces, at 4096 px (10 MB with the terrain data, so give it a few
seconds to load). [`docs/izmir.html`](docs/izmir.html) is the same file; download it to open it offline.
Opened in Meta Quest Browser or in Safari on Apple Vision Pro, the same page has an **Enter VR** button
(see [In VR](#in-vr-proof-of-concept)).

**[▶ Alternate stylized page](https://oyetkin.github.io/GlobeVisualizer/docs/izmir_stylized.html)**: a lightweight version of the
same globe, made with `--stylized`. The Earth is a plain textured sphere and the clouds are two smooth see-through spheres
above it: high cloud (tops above about 6.5 km: cirrus and storm tops) and low and middle cloud, split by the measured cloud-top
height. No cloud relief, no terrain, no cloud depth; it is meant to hold full frame rate in a Quest 2 headset.

## Example: İzmir, Turkey, 24 July 2024

```bash
python3 -m pip install numpy scipy xarray netCDF4 pillow certifi h5py eccodes
./package_globe_v2.sh --build --izmir "2024-07-24 12:00"
```

The time is **local time in that city**: 12:00 in İzmir is 09:00 UTC. The first run downloads about
1 GB of satellite data, which is cached, and takes a few minutes. It produces:

```
globe_20240724T0900Z/             layers: ground, cloud opacity, cloud-top height, combined texture
earth_20240724T0900Z_izmir.html   the shareable globe (about 17 MB, everything embedded)
```

For this moment the clouds came from GOES-16, GOES-18 and Himawari-9 official products (30 % each)
and were derived for Europe, Africa and the Indian Ocean (10 %). Median cloud-top height was 5.7 km.

![3D cloud tops over Europe and the Mediterranean, height exaggerated ×20](docs/izmir_clouds_3d.jpg)

*Close-up with the star map hidden: cloud tops rise by their measured height (exaggerated ×20),
lit by the noon sun, with shadows on the ground.*

![The combined equirectangular texture for the same moment](docs/izmir_texture.jpg)

*The flat (equirectangular) map behind the globe. Midday over Europe and Africa, night over the Americas.*

## Other cities and times

```bash
./package_globe_v2.sh --build --seattle "2026-12-14 10:00"
./package_globe_v2.sh --build --new-york "2025-01-01 00:00"
./package_globe_v2.sh --build --city "Timbuktu" --local "2024-07-24 12:00"   # via OpenStreetMap
./package_globe_v2.sh --build --utc 2024-07-24T09:00                          # plain UTC, Dallas pin
```

About 200 cities are built in (`cities.py`), with time zones and Turkish spellings (`--izmir` → İzmir,
`--foca` → Foça). Others are looked up on OpenStreetMap; their time zone needs
`python3 -m pip install timezonefinder`. The globe pins and centres on that city; override with `-c NAME`
or `-p LAT,LON,LABEL`.

## Satellites

Pages get a **Satellites** switch (Layers menu, and a button on the VR panel), off at the start. It shows the ISS, Landsat 8,
Landsat 9 and the Sentinel-2 satellites in orbit at the time of the picture: each one's position at that moment, its path over
the turning Earth (the last orbit faint, the next one bright), a line down to the point beneath it, and a simple 3D model.
Heights are true to scale; the models are drawn far larger than life so they can be seen. In animations they move with the timeline.

**Go to a satellite:** double-click it (double-tap on a touch screen; in VR point at it and pinch or pull the trigger twice).
The globe is turned and moved so you sit just behind the satellite, level, flying forward; drag to look around it. While you
are there, heights are shown true to scale (Height × 1) and an animation is paused. **Leave** with the button, Esc, the VR
panel's Leave button, or two pinches in empty space.

Positions come from orbital elements (TLEs) run through the standard SGP4 model
([satellite.js](https://github.com/shashwatak/satellite-js), MIT, in `vendor/`). `satellites.py` looks the elements up when the
page is built, with no account and nothing to install: CelesTrak for the last two weeks; for earlier dates the IAU CPS
SatChecker service, then Space-Track if `SPACETRACK_USER` / `SPACETRACK_PASS` are set, then copies of CelesTrak's lists kept
by the Internet Archive. Answers are kept in `cache/tle/`. A satellite whose nearest elements are too far from the picture's
time is left out, and so is one not yet launched. If no source answers, the page is simply built without satellites;
`--no-satellites` skips the lookup, and `--tle FILE` uses your own element sets. `./satellites.py --time 2024-07-24T09:00Z`
shows what would be used. To add satellites, edit the list at the top of `satellites.py`.

How exact the positions are depends on how close in time the elements are to the picture; the build prints this for each
satellite. Elements from the same day are good to a few kilometres. The Internet Archive only saves the lists every few
days to weeks, so its elements can be two weeks off, and positions then drift along the path by tens of kilometres
(more if the satellite adjusted its orbit in between). The İzmir example pages were built from
[`docs/izmir_orbits.txt`](docs/izmir_orbits.txt): ISS elements 1.2 days from the picture, the others about 14 days.

## Cloud rendering experiments

[`experiments/`](experiments/) holds six candidate ways to draw 3D clouds from the satellite layers (height field, shells, two ray
marchers, a baked volume, billboards), each as a small program that turns a cloud PNG into a WebGL2 page, with result pictures
and a write-up: [experiments/cloud_experiment_results.pdf](experiments/cloud_experiment_results.pdf).

## Animation: the last few hours

```bash
python3 -m pip install opencv-python-headless       # once, for the cloud motion
./animate_globe.sh --city Izmir                     # the last 6 hours, one satellite time per hour
```

`animate_globe.sh` builds one globe per satellite time (by default the newest normally published, about
90 minutes ago, and every hour back from it for 6 hours), then packages them into **one page that plays them
in a loop**:

```
frames_w2048/globe_<stamp>/                          one build per time (kept; later runs reuse them)
earth_<first>-<last>_izmir_anim.html                 the animated globe (about 20 MB for 7 times)
```

- **In-between moments follow the clouds.** The packager measures how the clouds moved between each pair of
  satellite times (optical flow on the cloud opacity) and the page moves both neighbouring times along
  that motion before blending them, so clouds drift instead of fading out in one place and in at the next.
  The soft-cloud detail travels with them. The sun, day/night lighting and the star map move with the time,
  and the zenith mark stays above the city.
- **Controls.** Desktop: play/pause (or the space bar), a time slider and the speed (½× to 4×) at the top
  left; the caption shows the local time. VR: **Play** and a time slider on the bottom row of the panel.
  Everything else (layers, terrain, Height ×, soft clouds, VR) works as on a still globe.
- **What to expect.** Movement between satellite times is interpolated, not observed: weather systems that
  travel look right, but storms that grow within an hour swell smoothly instead of bursting. Europe, Africa
  and the Indian Ocean come from an hourly mosaic, so steps under 60 minutes only add detail over the
  Americas, the Pacific and East Asia (GOES and Himawari, every 10 minutes).
- **Size and time.** Each time is a full build: about 1 GB of downloads the first time (mostly Himawari)
  and a few minutes. Frames are 2048 px by default; `--width 4096` doubles the page size.

```bash
./animate_globe.sh --city Seattle --hours 3 --step 20             # last 3 hours, every 20 minutes
./animate_globe.sh --city Izmir --end "2024-07-24 12:00" --hours 12 -- --terrain-on   # a fixed span
./animate_globe.sh --city Izmir --jobs 2                          # two builds at once (needs the memory)
./package_globe_v2.sh --animate -c Izmir frames_w2048/globe_*/texture_*.jpg   # re-package existing builds
```

`--hours`, `--step` (minutes), `--end` (local time in the city), `--width`, `--jobs` and `-o` set the span and
output; anything after `--` goes to `package_globe_v2.sh` (e.g. `--terrain-on`, `--exag 30`, `--stars-off`).
A time whose data is not published yet is left out with a warning (`--strict` stops instead).

## In the page

| Control | What it does |
|---|---|
| Drag / scroll / pinch | Spin and zoom |
| Spin, Go to *city* | Auto-rotate; return to the city |
| Layers | Show or hide the options panel (starts hidden on phones; the page remembers your choice) |
| Star map, Constellations | Translucent celestial sphere for that moment; the stars above a place are those at its zenith |
| Explore stars | Mouse: hover a star for its name, designation and magnitude (5,044 stars). Touch: tap stars to label them; each label stays about 2 s, then fades, and several can show at once. On by default on phones |
| City pin | Pin with a dashed line up to the zenith |
| Clouds, 3D cloud tops, Cloud shadows | Separate cloud layer, its relief and its shadows |
| Soft clouds | On at start. For display only: cloud tops are smoothed and taper toward cloud edges, edges and tops get fine billow detail, and the light adds soft wrap-around shading, shadows cast by taller cloud onto lower cloud (baked for this moment's sun, valid at any Height ×), darker folds, warm light near the terminator and a silver lining toward the sun. Off shows the clouds as measured |
| Cloud depth | Off at start; needs 3D cloud tops. Fills each cloud between an estimated base and its measured top with see-through layers (4 on a screen; up to 2 in VR, drawn with a lighter shader and only where clouds are seen at an angle), so clouds look solid from the side, at the globe's edge and up close, and no longer like hollow sheets. Seen from straight above they change little, so the measured tops still read as before. Cloud bases are estimated, not measured: dense cloud is drawn deep, faint cloud shallow. Costs more GPU time. In VR, quality is automatic: if the headset misses its frame rate for 2 s, it steps down: 2 depth layers → 1 → depth paused → top clouds without billow noise, and back up when it keeps up again |
| Frame rate | Off at start; `?fps=1` in the address turns it on. Frames per second, milliseconds per frame and GPU milliseconds (where the browser allows timing), top left; in VR a readout above the panel (FPS button) also shows the target rate, the quality step and the render resolution |
| Run benchmark | Keeps the current view and switches features off one at a time (about 3.5 s each, ~30 s in all), then lists frame rate, frame time and GPU time for each; your settings are restored afterwards. In VR: the Benchmark button, results beside the panel. Also in the console as `globe.bench` |
| Terrain (relief) | Off at start. Raises the land by its height (ETOPO1 elevation, 10′ ≈ 18 km grid) with hill shading. The same Height × value exaggerates terrain and cloud tops, and clouds never sit below the ground, so mountains and clouds stay in proportion |
| Height × | Exaggeration of cloud heights and terrain, ×1 to ×60 |
| Enter VR | Shown in VR browsers (Meta Quest Browser, Safari on Apple Vision Pro) when the page is served over https |

### In VR (proof of concept)

The same page opens as immersive VR in Meta Quest Browser and in Safari on Apple Vision Pro (visionOS 2 or
later). WebXR needs a secure page: open it from https (e.g. GitHub Pages), or run `./start_vr.sh` on
your Mac and open the address it prints in the headset (see [VR_SETUP.md](VR_SETUP.md)). The globe
appears 1 m in front of you with the city facing you, and a control panel below it.

| Action | Quest (controllers) | Quest (hands) | Vision Pro |
|---|---|---|---|
| Turn the globe | Hold trigger and move the controller | Point at the globe, pinch and move | Pinch and move your hand |
| Resize | Both triggers and pull apart / together, or thumbstick up/down | Pinch with both hands and pull apart / together | Pinch with both hands and pull apart / together |
| Name a star | Point and click the trigger | Point and pinch quickly | Look at it and pinch quickly |
| Layers, spin, size, face the city, exit | Point at the panel and click | Point at the panel and pinch | Look at a button and pinch |

Your tracked hands are drawn as dots and lines, and a ring between thumb and index finger closes as you pinch
and turns gold while the pinch is held (the headset asks once for hand-tracking permission; add `?hands=0` to the
address to turn this off). On Quest a pointing ray comes from each hand, with a dot where it meets the panel or
the globe; on Vision Pro there is no hand ray, because a pinch acts on what you look at.

Make the globe big enough and you stand inside the star map, where the constellations are no longer mirror-reversed.

## How it works

| Data source | Purpose |
|---|---|
| NOAA GOES ABI L2 MCMIPF, band 13 (GOES-16/17/18/19) | Infrared temperature over the Americas and Pacific/Atlantic; derived clouds where no official product exists |
| NOAA GOES ABI L2 ACMF | Official cloud probability (GOES areas) |
| NOAA GOES ABI L2 ACHAF | Official cloud-top height (GOES areas) |
| NOAA Himawari-8/9 AHI L2 clouds (CMSK, CHGT) | Official cloud probability and height over Asia, Australia and the western Pacific |
| NOAA GMGSI global infrared mosaic | Infrared temperature for the whole globe; the only source for Europe, Africa and the Indian Ocean |
| NOAA GFS weather model (1°) | Surface and 2 m temperature, land mask and temperature profiles, to detect clouds and estimate their heights where no official product exists |
| NASA GIBS Blue Marble Next Generation | Daytime Earth surface |
| NASA GIBS VIIRS Black Marble 2016 | Night-side city lights |
| d3-celestial star catalog | Stars, constellations and star names |
| Built-in city table / OpenStreetMap Nominatim / timezonefinder | City coordinates and time zones |

All are public and need no account. Satellites are picked by date: GOES-East is GOES-16 until
April 2025, then GOES-19; GOES-West is GOES-17 until January 2023, then GOES-18; Himawari-8 until
December 2022, then Himawari-9.

- **Official cloud products first.** NOAA's GOES and Himawari cloud probability and cloud-top height
  are used wherever they exist. From the roughly 1 GB Himawari files only the two needed fields are
  fetched, using parallel byte-range reads of the HDF5 chunks.
- **Derived clouds elsewhere.** A pixel is cloudy when its infrared temperature is well below GFS's
  surface temperature. Over sunlit land, the cooler 2 m air temperature is used instead, so hot deserts
  don't read as cloud. Heights come from matching the infrared temperature to the GFS temperature
  profile. Against NOAA's official GOES-16 mask this agrees on 85–92 % of pixels, depending on surface
  and time of day, and derived heights are within 0.2 km (median) of the official ones.
- **Parallax correction.** Geostationary satellites see tall clouds displaced away from the
  sub-satellite point; with known heights they are moved back to where they are.
- **Viewer.** three.js: a displaced cloud shell with sun-lit relief, cloud shadows cast on the ground,
  and a star map placed using Greenwich sidereal time.

## Options

`./package_globe_v2.sh -h` and `./build_globe.py -h` list everything. Commonly used:

| Option | Effect |
|---|---|
| `-w 4096` | Smaller file for email (about 6 MB instead of 17 MB) |
| `-e N` | Default cloud-height exaggeration (20) |
| `--flat` | Single combined texture, no separate cloud layer |
| `--no-dem` | Leave out the terrain data (by default it is embedded, about 1.4 MB; downloaded once into `cache/`) |
| `--animate` | Package all the textures given (two or more times) as one animation; see [Animation](#animation-the-last-few-hours) |
| `--hard-clouds` | Leave out the soft-cloud data (about 0.9 MB) and the Soft clouds option |
| `--depth-on` | Start with Cloud depth on |
| `--no-satellites` | Leave the satellites out (no lookup of orbital elements) |
| `--tle FILE` | Take orbital elements from this file first (two- or three-line element sets, or a `cache/tle/*.json`) |
| `--stylized` | Lightweight stylized page: plain textured Earth, clouds as two smooth see-through spheres (high; low and middle) split by cloud-top height. Leaves out the terrain and soft-cloud data (about 2.6 MB smaller). Layers menu and VR panel get High clouds / Low clouds switches in place of 3D tops, Soft, Depth and Terrain. Works with `--animate` |
| `--terrain-on`, `--dem FILE` | Start with terrain shown; use another elevation netCDF |
| `--cdn` | Load three.js from jsDelivr instead of embedding it |
| `--stars-off`, `-r X` | Star map hidden at start; its radius in Earth radii |
| `--width N` (build) | Texture width, default 8192 |
| `--offline`, `--force` (build) | Use only the cache; re-render even if up to date |

## Caching and parallel builds

Downloads go to `cache/` next to the scripts (or `$GLOBE_CACHE`) and are never fetched twice;
interrupted downloads resume. Several builds can run at once in the same folder from different
terminals: files are written atomically, a per-file lock makes a second build wait for the first one's
download, and each packager uses exactly the texture its own build made. Peak memory is about 5 GB per
build at 8192 px (about 1.5 GB at `--width 4096`).

## Limitations

- **Dates from 2021 on.** The global infrared mosaic (GMGSI) and the GFS archive on AWS start in 2021.
  GOES-16 data start in 2017 and Himawari-8 cloud products in 2019.
- **No Meteosat data.** Europe, Africa and the Indian Ocean come from GMGSI plus GFS (about 8 km), coarser than
  the GOES and Himawari regions (2 km).
- **Polar caps.** Beyond about 75° latitude no geostationary satellite sees well, so clouds fade out there.
- **Mirror-reversed constellations.** The star map is seen from outside the celestial sphere, as on a
  classic celestial globe.

## Other tools in this repository

- `animate_globe.sh`: builds a series of times and packages them as one animated globe (see [Animation](#animation-the-last-few-hours)).
- `start_vr.sh`: serves `docs/` to a headset over Wi-Fi (https) or USB (see [VR_SETUP.md](VR_SETUP.md)).
- `package_globe.sh`: version 1 packager. Single texture, no star map.
- `goes_globe.html`: live viewer for NASA GIBS GeoColor imagery, or your own dropped images.
- `globe_viewer.html`: minimal viewer; drop any equirectangular texture onto it.
- `fetch_goes.sh`: command-line download of recent GOES full-disk GeoColor images.

## Credits and licences

Code: MIT licence (see `LICENSE`). Satellite and model data: NOAA/NESDIS and NOAA/NCEP (US government
works). Base maps: NASA Blue Marble and Black Marble via NASA GIBS. Star data:
[d3-celestial](https://github.com/ofrohn/d3-celestial) © Olaf Frohn, BSD-3 (`vendor/LICENSE-d3-celestial.txt`).
3D rendering: [three.js](https://threejs.org), MIT (`vendor/LICENSE-three.js.txt`). City lookups not in
the built-in table: © OpenStreetMap contributors (Nominatim).
