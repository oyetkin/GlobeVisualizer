# GlobeVisualizer

Build a spinnable 3D globe of the **whole Earth at any moment since 2021**, from real geostationary
weather-satellite data: a cloud layer with true 3D cloud tops and shadows, day/night lighting from the
real sun position, a star map placed for that instant, and a pin on the city you choose. The result is a
**single self-contained HTML file**. Open it from disk or email it, with no server and no internet needed to view it.

[![Hampton, Virginia, 21 August 2025, 10:00 local time, with Hurricane Erin offshore](docs/hampton_globe.jpg)](https://oyetkin.github.io/GlobeVisualizer/docs/hampton.html)

**[▶ Open the interactive globe: Hampton, Virginia, 21 August 2025, 10:00 AM EDT](https://oyetkin.github.io/GlobeVisualizer/docs/hampton.html)**, the
morning Hurricane Erin passed about 300 miles off the Virginia coast, under a tropical-storm warning. Spin it, zoom in on the
3D clouds, hover the stars. It opens playing **the next 48 hours** at 48× real time as the Earth turns (pause, scrub or change
speed in the bar). Switch on **Satellites** to see the satellites that took the pictures: click one to see **its own picture of
that day on the globe** (Landsat and Sentinel-2 scenes, Terra MODIS, Suomi NPP VIIRS, the GOES and Himawari full disks), and
double-click it to fly with it. About 23 MB, everything embedded, so give it a few seconds to load;
[`docs/hampton.html`](docs/hampton.html) is the same file to open offline. Opened in Meta Quest Browser or in Safari on Apple
Vision Pro, the same page has an **Enter VR** button (see [In VR](#in-vr-proof-of-concept)).

**[▶ Stylized page](https://oyetkin.github.io/GlobeVisualizer/docs/hampton_stylized.html)**: a lighter version of the same globe,
made with `--stylized`. The Earth is a plain textured sphere and the clouds are two smooth see-through spheres above it: high
cloud (tops above about 6.5 km: cirrus and storm tops) and low and middle cloud, split by the measured cloud-top height. No cloud
relief, no terrain, no cloud depth; it is meant to hold full frame rate in a Quest 2 headset.

The İzmir example below is published too: **[İzmir, 24 July 2024](https://oyetkin.github.io/GlobeVisualizer/docs/izmir.html)**
([stylized](https://oyetkin.github.io/GlobeVisualizer/docs/izmir_stylized.html)).

The Hampton pages were made with:

```bash
./package_globe_v2.sh --build --hampton "2025-08-21 10:00"          # the globe (Hampton is a built-in city)
./satellites.py --time 2025-08-21T14:00Z -o docs/hampton_orbits.json
./sat_images.py globe_20250821T1400Z/texture_20250821T1400Z.jpg --tle docs/hampton_orbits.json   # the satellites' pictures
./package_globe_v2.sh -c Hampton -w 4096 --tle docs/hampton_orbits.json -o docs/hampton.html \
    globe_20250821T1400Z/texture_20250821T1400Z.jpg               # (and --stylized for the other page)
```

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

Pages get a **Satellites** switch (Layers menu, and a button on the VR panel), off at the start. It shows **the satellites
whose data make the globe**, plus a few others for interest, each at its position for the moment shown, with its path over
the turning Earth (the last orbit faint, the next one bright), a line down to the point beneath it, and a simple 3D model.
Heights are true to scale; the models are drawn far larger than life so they can be seen.

| Satellite | What it gives this globe |
|---|---|
| GOES-East: GOES-16 (to 7 Apr 2025), GOES-19 (from then) | Cloud mask, cloud-top height and 10.3 µm infrared, Americas and Atlantic |
| GOES-West: GOES-17 (to 4 Jan 2023), GOES-18 (from then) | The same for the eastern Pacific |
| Himawari-8 (to 13 Dec 2022), Himawari-9 (from then) | Cloud mask and cloud-top height, Asia, Australia, western Pacific |
| Meteosat at 0°: Meteosat-11 (to 21 Mar 2023), Meteosat-10 (from then) | Infrared for Europe and Africa, through NOAA's GMGSI mosaic |
| Meteosat over the Indian Ocean: Meteosat-8 (to 1 Jun 2022), Meteosat-9 (from then) | Infrared for the Indian Ocean and Asia, through GMGSI |
| Terra | The day map: NASA's Blue Marble Next Generation (2004 MODIS mosaic) |
| Suomi NPP | City lights: NASA's Black Marble 2016 (VIIRS day/night band) |
| ISS, Landsat 8 and 9, Sentinel-2A/2B/2C | Not used for the picture; shown for interest |

Which GOES, Himawari and Meteosat are shown follows the date, the same way `build_globe.py` picks its data (the GMGSI files
themselves name the satellites they were made from, e.g. `platform: G18,G19,H-9,Meteosat9,Meteosat10` in December 2026).
Meteosat-9 and -10 are no longer held over the equator, so their paths are tall figures of eight, several degrees north and
south of the equator each day; GOES and Himawari stay almost on one point.

**Select a satellite:** click it (tap on a touch screen; in VR point at it and pinch or pull the trigger once). Its path is
drawn thick. Click empty space or press Esc to clear.

**Its picture:** a selected satellite's own picture of that moment or day is drawn on the globe (and named in a note at the top),
where one is public. The globe's cloud layer steps aside while it is shown, since the picture has the clouds as that satellite
saw them; selecting nothing brings it back. `sat_images.py` makes the pictures and `package_globe_v2.sh` embeds them:

| Satellite | Its picture on the globe | Source |
|---|---|---|
| Landsat 8, Landsat 9 | That UTC day's OLI scenes, cut to the satellite's own 185 km swath along its SGP4 ground track (so 8 and 9 are told apart) | NASA HLS L30 via NASA GIBS |
| Sentinel-2A, 2B, 2C | That day's MSI scenes, cut to each satellite's 290 km swath | NASA HLS S30 via NASA GIBS |
| Terra | MODIS true colour, all its daytime passes that day | NASA GIBS |
| Suomi NPP | VIIRS true colour, all its daytime passes that day | NASA GIBS |
| GOES-East, GOES-West | The full disk at that very moment: true colour where the sun is up (red, blue and a synthetic green), 10.3 µm infrared at night | The ABI MCMIPF file the build downloaded (NOAA, AWS) |
| Himawari | The full disk at that moment, 10.4 µm infrared | NOAA's AHI band-13 tiles (ISatSS) on AWS |
| Meteosat 0° and Indian Ocean | Their 10.8 µm infrared at that moment as NOAA's GMGSI mosaic carries it (8 km), where each is the nearest geostationary satellite | NOAA GMGSI; full-resolution Meteosat data need an EUMETSAT account |
| ISS | None: no public imager for this | |

The pictures are WebP, about 8 MB together at the default sizes (whole-day and full-disk pictures 4096 px wide, Landsat and
Sentinel-2 strips 8192 px). `--no-sat-images` leaves them out.

**Finding one with the pointer:** a satellite the mouse is over, or a VR controller or hand ray is on, gets a faint
see-through halo: that is the area where a click or pinch picks it (a little larger than the model, and never smaller than
about 3° across, so a hand ray can hold it). In VR a pinch also counts for the satellite the ray was on a moment before,
because closing the fingers pulls a hand ray off its target.

**Go to a satellite:** double-click it (double-tap; in VR pinch twice). The globe is turned and moved so you sit just behind the
satellite, level, flying forward; drag to look around it. In VR, pinch (or hold the trigger) and move your hand to go round
the satellite, and pull two hands together or apart to move away from it or back (the panel's Size − / Size + and the
thumbstick do the same): all the way out, the whole Earth floats in front of you with the satellite still in place. A **card** says what it is: launch date, instruments and resolution,
what it gives this globe, its height and position now, and where its orbit came from. Close the card with its × or Esc; in VR,
pinch the card (or point at it and pull the trigger). Click the satellite again (VR: pinch it once, or the panel's **Info card**
button) to bring the card back. While you are there, heights are shown true to scale (Height × 1) and an animation is paused;
the 48-hour playback (below) keeps going, so you can fly along. Riding a geostationary satellite, the view looks down past it
at the Earth 36,000 km below and stays tilted that way as you turn around the satellite, so the Earth never leaves the view;
scroll out to see the whole disk. **Leave** with the button, Esc, a double-click on the satellite you are riding (in VR: pinch
it twice), the VR panel's red **Leave satellite** button, or two pinches in empty space.

**What it sees now (the box):** under each low-orbit imaging satellite (Landsat 8 and 9, Sentinel-2A/2B/2C, Terra, Suomi NPP)
a box on the ground marks roughly what its imager is looking at: a square as wide as its swath (185 km, 290 km, 2,330 km and
3,060 km), turned along its track and moving with it. Only its outline is drawn, so the picture inside stays clear. The
outline is **red** where that satellite's picture of the day has data under it, and **grey** where it has none: over open sea (Landsat and Sentinel-2 record land and coasts), on the
night side (these imagers record reflected sunlight), in gaps in the archive, on a page built without the pictures, and at
any moment outside the UTC day the picture is of (so in the 48-hour playback the boxes turn grey after midnight UTC). The
geostationary satellites see a whole face of the Earth and get no box; neither does the ISS. For this the page carries a
small map of where each picture has data (about 0.2 MB in all), made by `package_globe_v2.sh` from the pictures.

**Zoom:** with satellites in the page you can zoom out until the furthest one's whole orbit is in view (the geostationary
ring is 6.6 Earth radii out; about 28 Earth radii away on a wide screen, more on a narrow one), also while riding a
satellite. In VR, Size − goes down to a globe about 6 cm across at arm's length for the same reason.

Positions come from orbital elements (TLEs) run through the standard SGP4 model
([satellite.js](https://github.com/shashwatak/satellite-js), MIT, in `vendor/`). `satellites.py` looks the elements up when the
page is built, with no account and nothing to install: CelesTrak for the last two weeks; for earlier dates the IAU CPS
SatChecker service, then Space-Track if `SPACETRACK_USER` / `SPACETRACK_PASS` are set, then copies of CelesTrak's lists kept
by the Internet Archive (stations, resource and weather lists). Answers are kept in `cache/tle/`. A satellite whose nearest
elements are too far from the picture's time is left out (ISS 10 days, other low orbits 45, geostationary 120), and so is one
not yet launched or not doing its job then; a geostationary satellite with no usable elements is still drawn, at its station
longitude on the equator, without a path, and its card says so. If no source answers, the page is simply built without the
others; `--no-satellites` skips the lookup, and `--tle FILE` uses your own element sets (text, or a JSON file `satellites.py`
saved, which keeps each set's source). `./satellites.py --time 2024-07-24T09:00Z` shows what would be used. To add satellites,
edit the list at the top of `satellites.py` (each entry has the card text and the dates it was in service).

How exact the positions are depends on how close in time the elements are to the picture; the build prints this for each
satellite. Elements from the same day are good to a few kilometres; two weeks off, positions drift along the path by tens of
kilometres. The İzmir example pages use [`docs/izmir_orbits.json`](docs/izmir_orbits.json) (log:
[`docs/izmir_orbits.txt`](docs/izmir_orbits.txt)): all twelve satellites from SatChecker, every element set within 0.2 days of
the picture.

## The next 48 hours

Still pages with cloud layers have a **Next 48 h** bar (top left; at the bottom on phones): play, a time slider over the 48 hours
after the picture, and a speed of **1×, 2×, 4×, 8×, 16×, 32× or 48× real time** (48×: a day in half an hour). The page starts
playing at 48× (add `?play=0` to the address to start paused); in VR it runs at 1×, real time, and goes back to the page's speed
when you leave VR. Seen from
space, the stars hold still and the Earth turns under them; the sun moves, so day, night, twilight and the city lights follow
it; the satellites fly their orbits, their paths redrawn as they go. The caption shows the moment shown, in the city's time.
The clouds stay as photographed: there are no pictures of the clouds after the picture's moment (for clouds that move, see
the animation below). **Go to *city*** turns the view back to the city wherever the Earth has turned. In VR the panel has the
same row: Play 48 h, a speed button that steps through the speeds, and the time slider.

To move day and night, the page carries the day map and the city lights on their own (about 1 MB more at 4096 px). New builds
save them as `daymap_<stamp>.jpg` and `lights_<stamp>.jpg`; for older builds the packager takes them from the base maps in
`cache/`. `--no-time` leaves the playback out. Animations (`--animate`) keep their own timeline instead.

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
| Satellites | Off at start. Click a satellite to select it (thick path), double-click to go there and see its card, double-click it again to leave. A red box under a low-orbit imager shows what it sees now (grey outline: no data there); see [Satellites](#satellites) |
| Next 48 h | Play, time slider and speed (1×–48× real time) for the 48 hours after the picture; see [The next 48 hours](#the-next-48-hours) |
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
| Select a satellite / go there | Click it once / twice | Pinch once / twice | Look at it, pinch once / twice |
| Riding: go round the satellite / move away | Hold trigger and move; both triggers together or apart, thumbstick, or Size − / + | Pinch and move; both hands together or apart, or Size − / + | Pinch and move; both hands, or Size − / + |
| Leave the satellite you ride | Panel: **Leave satellite**, or click the satellite twice | The same, with pinches | Look at the button or the satellite and pinch (twice on the satellite) |
| Close the satellite card | Point at the card and click | Point at the card and pinch | Look at the card and pinch |
| Play the next 48 hours | Panel: Play 48 h, speed button, time slider | The same | The same |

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
| `--tle FILE` | Take orbital elements from this file first (two- or three-line element sets, or a `cache/tle/*.json` / `docs/izmir_orbits.json`) |
| `--no-time` | Leave out the next-48-hours playback and its day/night maps |
| `--no-sat-images` | Leave out the satellites' own pictures (see [Satellites](#satellites)) |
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
- **No full-resolution Meteosat data.** Europe, Africa and the Indian Ocean come from GMGSI (which includes Meteosat
  infrared at about 8 km) plus GFS, coarser than the GOES and Himawari regions (2 km).
- **The 48-hour playback keeps the clouds still.** Only the Earth's turn, the sun, the stars and the satellites move.
- **Polar caps.** Beyond about 75° latitude no geostationary satellite sees well, so clouds fade out there.
- **Mirror-reversed constellations.** The star map is seen from outside the celestial sphere, as on a
  classic celestial globe.

## Other tools in this repository

- `sat_images.py`: makes the satellites' own pictures for a build (see [Satellites](#satellites)); needs `sgp4` and
  `opencv-python-headless` (`python3 -m pip install sgp4 opencv-python-headless`).
- `animate_globe.sh`: builds a series of times and packages them as one animated globe (see [Animation](#animation-the-last-few-hours)).
- `start_vr.sh`: serves `docs/` to a headset over Wi-Fi (https) or USB (see [VR_SETUP.md](VR_SETUP.md)).
- `package_globe.sh`: version 1 packager. Single texture, no star map.
- `goes_globe.html`: live viewer for NASA GIBS GeoColor imagery, or your own dropped images.
- `globe_viewer.html`: minimal viewer; drop any equirectangular texture onto it.
- `fetch_goes.sh`: command-line download of recent GOES full-disk GeoColor images.

## Credits and licences

Code: MIT licence (see `LICENSE`). Satellite and model data: NOAA/NESDIS and NOAA/NCEP (US government
works). Orbital elements: IAU CPS SatChecker, CelesTrak, Space-Track (18th Space Defense Squadron), as available. Satellite pictures: NASA GIBS (HLS from NASA LP DAAC; MODIS and VIIRS corrected reflectance), NOAA GOES ABI, Himawari AHI (JMA, via NOAA) and GMGSI. Base maps: NASA Blue Marble and Black Marble via NASA GIBS. Star data:
[d3-celestial](https://github.com/ofrohn/d3-celestial) © Olaf Frohn, BSD-3 (`vendor/LICENSE-d3-celestial.txt`).
3D rendering: [three.js](https://threejs.org), MIT (`vendor/LICENSE-three.js.txt`). City lookups not in
the built-in table: © OpenStreetMap contributors (Nominatim).

## Handoff notes: what changed on 21 Dec 2026 (for the next Claude working on this repo)

Written for the Fable instance that added the satellites (commits e8026a4 to c40a41d), by a Claude session in Anthropic's cloud
workspace, which can reach SatChecker, NOAA's AWS buckets and NASA GIBS but not celestrak.org.

- **Orbital elements fetched for real.** SatChecker answered this time (your run at 02:18 UTC got HTTP 503 and fell back to
  14-day-old Internet Archive lists). `docs/izmir_orbits.json` now holds element sets within 0.2 days of 2024-07-24 09:00 UTC
  for all twelve satellites; `docs/izmir_orbits.txt` is the log. Rebuild the İzmir pages with
  `./package_globe_v2.sh [--stylized] -c Izmir -w 4096 --tle docs/izmir_orbits.json <build>/texture_20240724T0900Z.jpg`.
- **`satellites.py`:** the list now includes the data satellites (GOES-16/17/18/19, Himawari-8/9, Meteosat-8/9/10/11, Terra,
  Suomi NPP), each with `used` (service dates; out-of-service ones are skipped), `slot` (station longitude for a geostationary
  satellite without elements, drawn there with no path), `info` and `role` (card text). The Archive lookup also reads
  CelesTrak's `weather` list. A JSON file given with `--tle` keeps each set's original source. Output records carry
  `launched`, `info`, `role`, `slot`; `l1`/`l2` are `null` for station-only entries.
- **`package_globe_v2.sh` page:** new models (`goes`, `himawari`, `msg`, `terra`, `npp`); click selects and draws the path as a
  screen-space ribbon (`ribMat`, clipped where the path passes behind the eye when riding); the card (`#satcard`; in VR a
  canvas plane `SAT.cardMesh`, closed by `SAT.cardHit` in `onSelStart`, and the panel's Satellites button becomes *Info card*
  while riding); paths are redrawn at most three per frame, each after about 1/120 of its orbit. GEO rides widen `cam.far` in VR.
- **Next 48 hours:** still pages reuse the animation timeline (`AN`, `#anim`, the VR time row) with `TL48`; `timeSet(ms)` moves the
  sun (subsolar-point change from the picture's moment), turns `sky`/`zen` back and turns `world` by the sidereal angle
  (added to `world.rotation.y`, so VR spin and thumbstick still work). The ground shader rebuilds `build_globe.py`'s day/night
  recipe from `uDayM`/`uNightM` when `uDyn` is 1 (any moment but the picture's). Star picking uses `starScene()` (scene
  coordinates) since the Earth can be turned on a screen too; `centreOnCity()` follows the turn.
- **`build_globe.py`** also writes `daymap_<stamp>.jpg` and `lights_<stamp>.jpg`; the packager falls back to `cache/day_N.jpg` /
  `night_N.jpg` for older builds, and `--no-time` drops the feature.
- **Tested** headless (Chrome, SwiftShader) at 1280×800 and as a 390×844 phone: selection by click and tap, double-click /
  double-tap ride, card open/close, 12 h and 30 h jumps, 48× playback, the VR card and panel drawn to canvas (a real headset
  test is still to do). All work was committed straight to `main`; no other branches exist.

### Second round, same day (21 Dec 2026, evening)

- **Hampton pages:** `docs/hampton.html` and `docs/hampton_stylized.html`, 21 Aug 2025 14:00 UTC (10:00 AM EDT), when Hurricane
  Erin was about 300 miles off the Virginia coast (its closest approach to the coast was overnight, near 09 UTC; 14 UTC keeps it
  near while in daylight). `docs/index.html` now opens the Hampton page; the İzmir pages were rebuilt with the same code.
  Orbital elements: `docs/hampton_orbits.json` (SatChecker, all within 1.3 days); log in `docs/hampton_orbits.txt`.
- **`sat_images.py`** (new): each satellite's own picture, as WebP next to the build (`satimg_<stamp>_<id>.webp` and an index
  `satimg_<stamp>.json`); see the table in [Satellites](#satellites). It imports `build_globe.py` for downloads, the GOES fixed
  grid and the GMGSI reader, and adds a sweep-y fixed grid for Himawari. GIBS's own GOES and Himawari layers only go back a
  few months, so the GEO pictures are made from NOAA's files instead.
- **Page:** selecting a satellite with a picture draws it on a sphere just above the ground (`picMesh`, black = nothing) and
  hides the cloud layer until the selection goes; the card has a Show/Hide picture button and, in VR, an "On the globe" line.
  Riding a geostationary satellite now looks down past it at the Earth, with `ctl.maxPolarAngle` 0.2 so the Earth stays in view
  while you turn, and `maxDistance` 4; `SAT.ride` computes the satellite's position first (it used to rely on the last frame).
  The 48-hour playback starts playing at 48× (`?play=0`: paused); VR switches it to 1× and back.

### Third round (22 Dec 2026): the box, zoom, leaving, and the first pages built from a world pack

A round of full-day Landsat/Sentinel-2 pictures, a coverage box and other changes (`1663d81`) was reverted (`cc47cbc`); this
round brings back three things, written afresh:

- **The box** (`SWATH`, `boxMat`, `updBox` in the page): one small mesh per low-orbit imager, placed in its vertex shader from
  the satellite's `X`/`Y`/`Z`; depth pulled toward the eye by the height exaggerated clouds can reach, so clouds don't bury it
  and a satellite in front still covers it. Red or grey comes from `sm<id>` images (1440 × 720 PNG, share of each cell of the
  picture with data) that the packager makes from the `satimg_` pictures; red needs data under the box, the picture's UTC
  day, and daylight at the satellite's ground point.
- **Zoom:** `zoomMax()` sets `ctl.maxDistance` from the furthest satellite (`SAT.far`) and the screen's shape; riding allows
  `(own radius + SAT.far) × 1.6`, with the near plane following the zoom and the ridden model growing as you back away. VR
  minimum scale 0.03 when the page has satellites.
- **Leaving:** `SAT.ride(s)` on the satellite you already ride leaves (double-click, double-tap, two pinches); the VR panel
  has a red *Leave satellite* button beside Exit VR, shown only while riding (`hide` on a `BTN` entry).
- **Pages:** built from world packs (`world_get.sh hampton_first_run`, `izmir_20240724`), the first real runs of the
  Fetch world data job; `requirements.txt` gained `sgp4` for it. Settings and element sets of the Hampton pages are
  unchanged from the previous build.
- **Tested** headless (Chrome, SwiftShader): boxes red/grey over the day, zoom limits, leaving by double-click, and in an
  emulated Quest 2 the Leave satellite button and two pinches; with Satellites off the page is pixel-identical to the
  previous code (8 views). Not yet on a real headset.

### Fourth round (22 Dec 2026): after a look in the headset

- **Riding in VR:** `SAT.S` (metres per Earth radius, 120 at the start, 0.25 to 150, `SAT.setS` moves the clip planes too)
  replaces the fixed scale; in `xrFrame` a one-hand grab premultiplies `SAT.yaw` (rotation about the anchor, where the
  satellite sits), two hands and the thumbstick change `SAT.S`, and Size − / + act on it while riding. The ridden model
  grows as you back away, as on a screen.
- **The box** is an outline only (about 3.5 px red, 2 px grey), no fill.
- **Halo and reach:** `grabR` is the pick radius for `SAT.hit` and the halo's size; halos follow `SAT.hovXR` (controller and
  hand rays, set in `xrFrame`), `SAT.hovD` (mouse) and `SAT.flash` (a press, also the only cue on Vision Pro, which has no
  ray before the pinch). `XR.satHov` remembers what each ray was on for 0.4 s; `onSelStart` keeps it as `g.sat` and
  `SAT.pick(o, d, pre)` uses it when the ray has slipped. `globeHit` now uses the holder's scale (it was wrong while riding).
