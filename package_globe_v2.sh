#!/usr/bin/env bash
# package_globe_v2.sh - ONE self-contained, shareable HTML5 globe, version 2:
#   * translucent star map (celestial sphere) floating above the Earth, ON by default,
#     toggled with checkboxes; stars are placed for the texture's date/time, so the stars
#     directly above any place are the ones at its zenith at that moment
#   * a pin on a chosen city, with a zenith line up to the star map
# Everything is embedded: texture (base64 JPEG), three.js + OrbitControls (base64 ES modules),
# star catalog (d3-celestial, mag <= 6, BSD licence). No network, no server needed to view.
#
# Usage:
#   ./package_globe_v2.sh [options] [TEXTURE.jpg]
#     TEXTURE.jpg          equirectangular texture (default: newest globe_*/texture_*.jpg here)
#   -o, --out FILE        output html (default: earth_<stamp>_<city>.html)
#   -c, --city NAME       city to pin (default: the city the build was made for, e.g. --seattle; else
#                         Dallas). ~200 built-in cities (cities.py), others via OpenStreetMap
#   -p, --pin LAT,LON[,LABEL]  pin exact coordinates instead (decimal degrees, N/E positive)
#   -z, --tz ZONE         IANA time zone for the caption (e.g. Europe/Istanbul); built-in cities
#                         know theirs, others use timezonefinder if installed
#   -r, --star-radius X   star-map radius in Earth radii (default 1.6)
#       --stars-off       start with the star map hidden (checkbox still available)
#   -e, --exag N          3D cloud height exaggeration (default 20; slider in the page)
#       --flat            ignore the separate cloud layers; use the single combined texture
#       --cdn             load three.js from cdn.jsdelivr.net instead of embedding it (needs internet to view)
#       --no-dem          leave out the terrain (elevation) data; by default it is embedded so the page can
#                         raise the land by its height (Terrain checkbox, off until switched on)
#       --dem FILE        use this elevation netCDF instead of the default ETOPO1 10' grid (downloaded once
#                         from GitHub into cache/ next to this script, or $GLOBE_CACHE)
#       --terrain-on      start the page with terrain shown
#       --depth-on        start with 'Cloud depth' (stacked see-through cloud layers) switched on
#       --stylized        lightweight, stylized page: a plain textured Earth with the clouds as two smooth see-through
#                         spheres above it (high cloud: cirrus and storm tops; low and middle cloud), split by the
#                         measured cloud-top height. No relief, no terrain data, no soft-cloud data; light enough for
#                         a Quest 2 at full frame rate. Default output name ends in _stylized.html
#       --no-time         leave out the "next 48 hours" playback (it embeds the day map and city lights separately,
#                         about 3-4 MB more at full width, so day and night can move)
#       --no-satellites   leave out the satellites (the weather satellites whose data make the globe, Terra and Suomi NPP
#                         for the base maps, and the ISS, Landsat 8/9, Sentinel-2). By default satellites.py looks up their
#                         orbital elements for the time of the picture (CelesTrak; for past dates SatChecker, then the Internet
#                         Archive) and the page gets a Satellites switch: paths, simple 3D models, double-click one to go there.
#                         If no source answers, the page is built without them. --no-satellite works too
#       --tle FILE        take the orbital elements from this text file (two- or three-line element sets) first
#       --no-sat-images   leave out the satellites' own pictures (made by sat_images.py: satimg_<stamp>_*.webp next to the
#                         texture), which the page shows on the globe when a satellite is selected
#       --hard-clouds     skip the display softening of the clouds (rounded tops, baked cloud self-shadow and
#                         folds); by default it is baked in and the page has a 'Soft clouds' checkbox
#   -t, --title TEXT      caption title   (default from the YYYYMMDDTHHMMZ stamp in the name)
#   -s, --sub TEXT        caption subtitle
#   -w, --width N         downscale texture to N px wide before embedding (e.g. 4096 for email)
#   -q, --quality N       JPEG quality when re-encoding (default 88)
#   -b, --build ARGS..    run ./build_globe.py ARGS first, then package its texture (must be last)
#       --animate         package ALL the textures given (2 or more builds, any order) as one animation that
#                         plays them in a loop, with in-between frames interpolated along the cloud motion;
#                         see animate_globe.sh, which builds the frames and calls this. Default width 2048
# Examples:
#   ./package_globe_v2.sh --build --dallas "2023-12-17 21:00"
#   ./package_globe_v2.sh --build --seattle "2026-12-14 10:00"     # any major city, its local time
#   ./package_globe_v2.sh -c "Izmir" -w 4096 globe_20231218T0300Z/texture_20231218T0300Z.jpg
#   ./package_globe_v2.sh -p "38.67,26.76,Foça"
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENDOR="$HERE/vendor"; THREE_VER=0.160.0; CEL_VER=0.7.35
TEX=""; OUT=""; TITLE=""; SUB=""; WIDTH=""; QUALITY=88; CITY=""; PIN=""; STAR_R=1.6; STARS_ON=1; TZ_NAME=""; EXAG=20; FLAT=0; CDN=0; DEM=auto; TERRAIN_ON=0; SOFT=1; DEPTH_ON=0; STYL=0; SATS=1; TLE=""; TIME48=1; SATIMG=1
BUILD=(); DOBUILD=0; ANIM=0; FRAMES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--out) OUT="$2"; shift 2;;
    -c|--city) CITY="$2"; shift 2;;
    -p|--pin) PIN="$2"; shift 2;;
    -z|--tz) TZ_NAME="$2"; shift 2;;
    -r|--star-radius) STAR_R="$2"; shift 2;;
    --stars-off) STARS_ON=0; shift;;
    -e|--exag) EXAG="$2"; shift 2;;
    --flat) FLAT=1; shift;;
    --cdn) CDN=1; shift;;
    --no-dem) DEM=none; shift;;
    --dem) DEM="$2"; shift 2;;
    --terrain-on) TERRAIN_ON=1; shift;;
    --hard-clouds) SOFT=0; shift;;
    --stylized) STYL=1; SOFT=0; DEM=none; shift;;
    --no-satellites|--no-satellite) SATS=0; shift;;
    --no-time) TIME48=0; shift;;
    --no-sat-images) SATIMG=0; shift;;
    --tle) TLE="$2"; shift 2;;
    --animate) ANIM=1; shift;;
    --depth-on) DEPTH_ON=1; shift;;
    -t|--title) TITLE="$2"; shift 2;;
    -s|--sub) SUB="$2"; shift 2;;
    -w|--width) WIDTH="$2"; shift 2;;
    -q|--quality) QUALITY="$2"; shift 2;;
    -b|--build) shift; DOBUILD=1; BUILD=("$@"); break;;
    -h|--help) sed -n '2,53p' "$0"; exit 0;;
    *) TEX="$1"; FRAMES+=("$1"); shift;;
  esac
done

GLOBE_RESULT_FILE=""
if [[ $DOBUILD -eq 1 ]]; then
  # the build reports exactly which texture it made (and for which city), so parallel builds in the
  # same folder never pick up each other's output
  GLOBE_RESULT_FILE=$(mktemp "${TMPDIR:-/tmp}/globe_result.XXXXXX")
  trap 'rm -f "$GLOBE_RESULT_FILE"' EXIT
  echo ">> python3 build_globe.py ${BUILD[*]-}"
  GLOBE_RESULT="$GLOBE_RESULT_FILE" python3 "$HERE/build_globe.py" ${BUILD[@]+"${BUILD[@]}"}
  TEX=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["texture"])' "$GLOBE_RESULT_FILE")
fi

if [[ -z "$TEX" ]]; then
  TEX=$(ls -t globe_*/texture_*.jpg 2>/dev/null | head -1 || true)
  [[ -n "$TEX" ]] || { echo "no texture given and none found in ./globe_*/ - run with --build or pass a file" >&2; exit 1; }
fi
[[ -f "$TEX" ]] || { echo "texture not found: $TEX" >&2; exit 1; }
GLOBE_FRAMES=""
if [[ $ANIM -eq 1 ]]; then
  [[ ${#FRAMES[@]} -ge 2 ]] || { echo "--animate needs two or more textures (one per time)" >&2; exit 1; }
  for f in "${FRAMES[@]}"; do [[ -f "$f" ]] || { echo "texture not found: $f" >&2; exit 1; }; done
  # frames in time order; the newest one is the 'main' frame (caption, star map reference)
  GLOBE_FRAMES=$(python3 -c '
import re, sys
seen = {}
for f in sys.argv[1:]:
    m = re.search(r"\d{8}T\d{4}Z", f)
    if not m: sys.exit("--animate: no YYYYMMDDTHHMMZ stamp in the name of " + f)
    seen.setdefault(m.group(0), f)
if len(seen) < 2: sys.exit("--animate needs textures from two or more different times")
print("\n".join(seen[k] for k in sorted(seen)))' "${FRAMES[@]}")
  TEX=$(printf '%s\n' "$GLOBE_FRAMES" | tail -1)
  WIDTH=${WIDTH:-2048}
fi

# vendored assets; fetched from the npm CDN only if missing
mkdir -p "$VENDOR"
fetch() { [[ -s "$VENDOR/$1" ]] || { echo ">> fetching $2"; curl -fsSL -o "$VENDOR/$1" "$2"; }; }
fetch three.module.min.js "https://cdn.jsdelivr.net/npm/three@$THREE_VER/build/three.module.min.js"
fetch OrbitControls.js    "https://cdn.jsdelivr.net/npm/three@$THREE_VER/examples/jsm/controls/OrbitControls.js"
fetch satellite.min.js    "https://cdn.jsdelivr.net/npm/satellite.js@5.0.0/dist/satellite.min.js"
if ! grep -q '"v":2' "$VENDOR/sky.json" 2>/dev/null; then
  TMP=$(mktemp -d)
  for f in stars.6.json constellations.lines.json constellations.json starnames.json; do
    echo ">> fetching d3-celestial $f"
    curl -fsSL -o "$TMP/$f" "https://cdn.jsdelivr.net/npm/d3-celestial@$CEL_VER/data/$f"
  done
  CEL_DIR="$TMP" SKY_OUT="$VENDOR/sky.json" python3 - <<'PY'
import json, os
d = os.environ["CEL_DIR"]; L = lambda f: json.load(open(os.path.join(d, f), encoding="utf-8"))
stars, lines, cons, names = L("stars.6.json"), L("constellations.lines.json"), L("constellations.json"), L("starnames.json")
gen = {f["id"]: f["properties"].get("gen", f["properties"]["name"]) for f in cons["features"]}
r = lambda x, n=3: round(float(x), n)
def desig(sid):
    n = names.get(str(sid), {}); g = gen.get(n.get("c", ""), "")
    if n.get("bayer"): return f"{n['bayer']} {g}".strip()
    if n.get("flam"): return f"{n['flam']} {g}".strip()
    if n.get("hd"): return n["hd"].replace("\u2009", " ")
    return f"HIP {sid}"
S = [[r(f["geometry"]["coordinates"][0]), r(f["geometry"]["coordinates"][1]), r(f["properties"]["mag"], 2),
      r(f["properties"].get("bv") or 0.6, 2), names.get(str(f["id"]), {}).get("name", ""), desig(f["id"])] for f in stars["features"]]
N = [[s[0], s[1], s[4]] for s in S if s[2] < 1.6 and s[4]]
C = [[[[r(a), r(b)] for a, b in seg] for seg in f["geometry"]["coordinates"]] for f in lines["features"]]
K = [[r(f["geometry"]["coordinates"][0]), r(f["geometry"]["coordinates"][1]), f["properties"]["name"], int(f["properties"]["rank"])]
     for f in cons["features"]]
json.dump({"v": 2, "src": "d3-celestial (c) Olaf Frohn, BSD-3", "stars": S, "names": N, "lines": C, "cons": K},
          open(os.environ["SKY_OUT"] + f".tmp{os.getpid()}", "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
os.replace(os.environ["SKY_OUT"] + f".tmp{os.getpid()}", os.environ["SKY_OUT"])
print(f">> sky.json: {len(S)} stars ({sum(1 for s in S if s[4])} with proper names), {len(C)} constellation figures")
PY
  rm -rf "$TMP"
fi

STAMP=$(basename "$TEX" | grep -oE '[0-9]{8}T[0-9]{4}Z' || true)

GLOBE_KIT="$HERE" GLOBE_BUILD_RESULT="$GLOBE_RESULT_FILE" GLOBE_DEM="$DEM" GLOBE_TERRAIN_ON="$TERRAIN_ON" GLOBE_SOFT="$SOFT" GLOBE_FRAMES="$GLOBE_FRAMES" GLOBE_DEPTH_ON="$DEPTH_ON" GLOBE_STYLIZED="$STYL" GLOBE_SATS="$SATS" GLOBE_TLE="$TLE" GLOBE_TIME48="$TIME48" GLOBE_SATIMG="$SATIMG" python3 - "$TEX" "$OUT" "$VENDOR" "$STAMP" "$TITLE" "$SUB" "$WIDTH" "$QUALITY" "$CITY" "$PIN" "$STAR_R" "$STARS_ON" "$TZ_NAME" "$EXAG" "$FLAT" "$CDN" <<'PY'
import base64, datetime as dt, html, io, json, os, re, sys, unicodedata, urllib.parse, urllib.request
from pathlib import Path
tex, out, vendor, stamp, title, sub, width, quality, city, pin, star_r, stars_on, tz_name, exag, flat, cdn = sys.argv[1:17]
vendor = Path(vendor)

# ---------------------------------------------------------------- pin location
sys.path.insert(0, os.environ["GLOBE_KIT"])
import cities
norm = cities.norm
build_city = None
if os.environ.get("GLOBE_BUILD_RESULT") and os.path.getsize(os.environ["GLOBE_BUILD_RESULT"]) > 0:
    build_city = json.load(open(os.environ["GLOBE_BUILD_RESULT"], encoding="utf-8")).get("city")   # city of THIS build
elif stamp:
    mp = Path(tex).parent / f"layers_{stamp}.json"
    if mp.exists():
        build_city = json.loads(mp.read_text()).get("city")
if pin:
    parts = [p.strip() for p in pin.split(",")]
    lat, lon = float(parts[0]), float(parts[1]); label = ",".join(parts[2:]) or f"{lat:.2f}, {lon:.2f}"
    city_tz = None
elif not city and build_city:
    label, lat, lon, city_tz = build_city["label"], build_city["lat"], build_city["lon"], build_city["tz"]
else:
    try:
        c = cities.lookup(city or "Dallas")
    except LookupError as e:
        sys.exit(f"{e}; use --pin LAT,LON,LABEL")
    label, lat, lon, city_tz = c["label"], c["lat"], c["lon"], c["tz"]
    if c["source"] != "built-in":
        print(f">> {city}: {c['source']}")
print(f">> pin: {label} ({lat:.4f}, {lon:.4f})")

# ---------------------------------------------------------------- textures
def jpeg_bytes(path, grey=False):
    raw = Path(path).read_bytes()
    if width or raw[:3] != b"\xff\xd8\xff":
        from PIL import Image
        Image.MAX_IMAGE_PIXELS = None
        im = Image.open(io.BytesIO(raw)).convert("L" if grey else "RGB")
        if width and im.width > int(width):
            w = int(width); im = im.resize((w, w // 2), Image.LANCZOS)
        b = io.BytesIO(); im.save(b, "JPEG", quality=int(quality)); raw = b.getvalue()
    return raw

layers = None
if stamp and flat != "1":
    d = Path(tex).parent
    cand = {"ground": d / f"ground_{stamp}.jpg", "alpha": d / f"cloudalpha_{stamp}.jpg",
            "height": d / f"cloudheight_{stamp}.png", "meta": d / f"layers_{stamp}.json"}
    if all(v.exists() for v in cand.values()):
        layers = cand
        lmeta = json.loads(cand["meta"].read_text())
        print(f">> 3D cloud layers found ({', '.join(f'{k} {v}%' for k, v in lmeta.get('sources', {}).items())})")
    else:
        print(">> no separate cloud layers next to the texture (older build?) - using the combined texture")
if layers:
    raw = jpeg_bytes(layers["ground"])
    alpha_raw = jpeg_bytes(layers["alpha"], grey=True)
    height_raw = layers["height"].read_bytes()
else:
    raw = jpeg_bytes(tex)
    alpha_raw = height_raw = None

# ---------------------------------------------------------------- terrain (DEM)
# Default: ETOPO1 ice-surface topography at 10 arc-minutes (NOAA, public domain), as published by Fatiando a Terra
# (CC-BY 4.0) on GitHub; downloaded once into cache/ (or $GLOBE_CACHE) and checked against its published SHA-256.
DEM_URL = "https://github.com/fatiando-data/earth-topography-10arcmin/releases/download/v1/earth-topography-10arcmin.nc"
DEM_SHA256 = "e45628a3f559ec600a4003587a2b575402d22986651ee48806930aa909af4cf6"
DEM_CREDIT = "Terrain: ETOPO1 (NOAA), 10′ grid by Fatiando a Terra (CC-BY 4.0)."
dem_opt, dem_b64, dem_cfg, dem_credit = os.environ.get("GLOBE_DEM", "auto"), "", None, ""
if dem_opt != "none" and not layers:
    print(">> terrain needs the separate cloud layers (not a --flat or older build) - leaving it out")
elif dem_opt != "none":
    import hashlib, zlib
    try:
        import numpy as np, h5py
    except ImportError:
        sys.exit("the terrain data needs numpy and h5py (python3 -m pip install numpy h5py), or pass --no-dem")
    if dem_opt == "auto":
        dem_path = Path(os.environ.get("GLOBE_CACHE") or Path(os.environ["GLOBE_KIT"]) / "cache") / "earth-topography-10arcmin.nc"
        if not dem_path.exists():
            print(f">> fetching terrain data (2.7 MB): {DEM_URL}")
            dem_path.parent.mkdir(parents=True, exist_ok=True)
            try:
                import ssl
                try:
                    data = urllib.request.urlopen(DEM_URL, timeout=120).read()
                except urllib.error.URLError as e:     # python.org Python on macOS ships without root certificates:
                    if not isinstance(e.reason, ssl.SSLCertVerificationError):   # retry with certifi's bundle
                        raise
                    import certifi
                    data = urllib.request.urlopen(DEM_URL, timeout=120,
                                                  context=ssl.create_default_context(cafile=certifi.where())).read()
            except Exception as e:
                sys.exit(f"could not download the terrain data ({e}); pass --no-dem to build without it")
            if hashlib.sha256(data).hexdigest() != DEM_SHA256:
                sys.exit("the downloaded terrain data has the wrong checksum; pass --no-dem to build without it")
            tmp = dem_path.with_suffix(f".tmp{os.getpid()}"); tmp.write_bytes(data); os.replace(tmp, dem_path)
        dem_credit = DEM_CREDIT
    else:
        dem_path = Path(dem_opt)
        if not dem_path.exists():
            sys.exit(f"--dem file not found: {dem_path}")
        dem_credit = f"Terrain: {dem_path.name}."
    with h5py.File(dem_path, "r") as f:
        pick = lambda *names: next(f[n] for n in names if n in f)
        zv = pick("topography", "z", "elevation", "height", "Band1")
        z = zv[:].astype(np.float32)
        fill = zv.attrs.get("_FillValue")
        if fill is not None: z[z == np.asarray(fill).ravel()[0]] = np.nan
        la = pick("latitude", "lat", "y")[:].astype(np.float64); lo = pick("longitude", "lon", "x")[:].astype(np.float64)
    if la[0] > la[-1]: la, z = la[::-1], z[::-1]
    if abs((lo[-1] - lo[0]) - 360) < 1e-6 * 360 or abs(lo[-1] - lo[0] - 360) < abs(lo[1] - lo[0]) / 2:
        lo, z = lo[:-1], z[:, :-1]                                        # drop the repeated 180° column
    z = np.nan_to_num(np.clip(z, 0, None))                                # land and ice surface; sea level for oceans
    W, H = 2048, 1024                                                     # cell centres; row 0 = south (texture v = 0)
    lats = -90 + (np.arange(H) + .5) * 180 / H; lons = -180 + (np.arange(W) + .5) * 360 / W
    fy = np.clip((lats - la[0]) / (la[1] - la[0]), 0, len(la) - 1.000001)
    fx = ((lons - lo[0]) % 360) / (lo[1] - lo[0])
    y0 = np.floor(fy).astype(int); ty = (fy - y0)[:, None]
    x0 = np.floor(fx).astype(int); tx = (fx - x0)[None, :]
    nx = z.shape[1]; xa, xb = x0 % nx, (x0 + 1) % nx
    r0, r1 = z[y0], z[np.minimum(y0 + 1, len(la) - 1)]
    g = (r0[:, xa] * (1 - tx) + r0[:, xb] * tx) * (1 - ty) + (r1[:, xa] * (1 - tx) + r1[:, xb] * tx) * ty
    u16 = np.round(g).clip(0, 65535).astype("<u2")
    dem_b64 = base64.b64encode(zlib.compress(u16.tobytes(), 9)).decode()
    dem_cfg = {"w": W, "h": H, "max": max(1, int(u16.max()))}
    print(f">> terrain: {W}x{H}, highest {dem_cfg['max']} m, {len(dem_b64) / 1e6:.1f} MB embedded ({dem_path.name})")

# ---------------------------------------------------------------- soft clouds (display only)
# The satellites give cloud opacity and cloud-top height per pixel. For display, the heights are smoothed
# (opacity-weighted, so gaps don't drag tops down) and tapered toward cloud edges, giving rounded tops instead
# of walls. Two lighting terms are baked for this moment's sun, in real units so they hold at any Height x:
#   horizon toward the sun (tan): a cloud point is in the shadow of taller cloud when Height x * tan > tan(sun elevation)
#   cavity (m): how far a point sits below its surroundings, for darker folds
def soft_clouds(alpha_bytes, height_bytes, sun_latlon, zmax, W=2048, H=1024):
    import numpy as np
    from PIL import Image
    from scipy import ndimage as ndi
    R_E = 6371000.0
    a_hi = Image.open(io.BytesIO(alpha_bytes)).convert("L")
    h_hi = Image.open(io.BytesIO(height_bytes)).convert("L").resize(a_hi.size, Image.BILINEAR)
    A_hi = np.asarray(a_hi, np.float32) / 255
    Hm_hi = np.asarray(h_hi, np.float32) / 255 * zmax
    down = lambda x, w, h: np.asarray(Image.fromarray(x.astype(np.float32), "F").resize((w, h), Image.BOX), np.float32)
    A = np.clip(down(A_hi, W, H), 0, 1)
    h = down(Hm_hi * A_hi, W, H) / np.maximum(A, 1e-4)                  # opacity-weighted mean height per cell
    g = lambda x, sg: ndi.gaussian_filter(x, sg, mode=("nearest", "wrap"))
    hw = g(h * A, 1.6) / np.maximum(g(A, 1.6), 1e-4)
    ab = g(A, 2.2); t = np.clip((ab - .03) / (.55 - .03), 0, 1); t = t * t * (3 - 2 * t)
    hs = np.minimum(hw * t ** .6, zmax)                                  # domes sloping down to the cloud edge
    lat = np.radians(90 - (np.arange(H) + .5) * 180 / H)[:, None]; lon = np.radians(-180 + (np.arange(W) + .5) * 360 / W)[None, :]
    sl, so = np.radians(sun_latlon[0]), np.radians(sun_latlon[1])
    S = np.array([np.cos(sl) * np.cos(so), np.cos(sl) * np.sin(so), np.sin(sl)])
    se = -np.sin(lon) * S[0] + np.cos(lon) * S[1]
    sn = -np.sin(lat) * np.cos(lon) * S[0] - np.sin(lat) * np.sin(lon) * S[1] + np.cos(lat) * S[2]
    su = np.cos(lat) * np.cos(lon) * S[0] + np.cos(lat) * np.sin(lon) * S[1] + np.sin(lat) * S[2]
    nrm = np.hypot(se, sn) + 1e-9; de, dn = se / nrm, sn / nrm
    clat = np.maximum(np.cos(lat), .05)
    rows0 = np.arange(H, dtype=np.float32)[:, None] + 0 * de; cols0 = np.arange(W, dtype=np.float32)[None, :] + 0 * de
    hor = np.zeros((H, W), np.float32)
    for dpx in np.geomspace(.7, 36, 20):                                 # ~14 km .. ~700 km toward the sun
        d = dpx * 2 * np.pi / W
        rows = np.clip(rows0 - d * dn / np.pi * H, 0, H - 1)
        cols = (cols0 + d * de / clat / (2 * np.pi) * W) % W
        smp = ndi.map_coordinates(hs, [rows, cols], order=1, mode="nearest")
        hor = np.maximum(hor, (smp - hs) / (d * R_E))
    hor[su < -.05] = 0
    cav = np.clip(g(hs, 4.0) - hs, 0, None)
    png = lambda arr, mode: (lambda b: (Image.fromarray(arr, mode).save(b, "PNG", compress_level=9), b.getvalue())[1])(io.BytesIO())
    shape = png(np.round(255 * hs / zmax).astype(np.uint8), "L")
    q = lambda x, step: np.clip(np.round(down(255 * np.sqrt(np.clip(x, 0, 1)), W // 2, H // 2) / step) * step, 0, 255).astype(np.uint8)
    light = np.dstack([np.zeros((H // 2, W // 2), np.uint8), q(hor / .3, 4), q(cav / 6000, 8)])
    return shape, png(light, "RGB")

soft_shape = soft_light = None
if layers and os.environ.get("GLOBE_SOFT", "1") == "1":
    try:
        import scipy  # noqa: F401
    except ImportError:
        sys.exit("soft clouds need scipy (python3 -m pip install scipy), or pass --hard-clouds")
    soft_shape, soft_light = soft_clouds(alpha_raw, height_raw, lmeta["sun"], lmeta.get("height_max_m", 20000))
    print(f">> soft clouds: shape {len(soft_shape) / 1e6:.2f} MB + light {len(soft_light) / 1e6:.2f} MB")

# ---------------------------------------------------------------- animation frames (--animate)
# Each frame: ground, cloud opacity, cloud-top height (half width; it is ~10 km data), soft-cloud shape and light
# (baked with that frame's own sun). Between consecutive frames: a cloud-motion field (optical flow on the cloud
# opacity, wrapped across the date line) so the page can interpolate along the motion instead of cross-fading.
frame_list = [f for f in os.environ.get("GLOBE_FRAMES", "").splitlines() if f.strip()]
frames_cfg, frame_imgs = None, ""
if len(frame_list) >= 2:
    if not layers:
        sys.exit("--animate needs builds with separate cloud layers (not --flat or older builds)")
    import numpy as np
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None
    try:
        import cv2
    except ImportError:
        sys.exit("animations need OpenCV for the cloud motion: python3 -m pip install opencv-python-headless")
    FW, FH = 1024, 512
    hw = max(1024, (int(width) if width else 4096) // 2)
    def small_png(b):
        im = Image.open(io.BytesIO(b)).convert("L")
        if im.width > hw: im = im.resize((hw, hw // 2), Image.BILINEAR)
        o = io.BytesIO(); im.save(o, "PNG", compress_level=9); return o.getvalue()
    def flow(a, b):
        pad = 64
        A, B = (cv2.GaussianBlur(np.hstack([x[:, -pad:], x, x[:, :pad]]), (0, 0), 1.2) for x in (a, b))
        f = cv2.calcOpticalFlowFarneback(A, B, None, 0.5, 5, 31, 5, 7, 1.5, cv2.OPTFLOW_FARNEBACK_GAUSSIAN)[:, pad:-pad]
        du = cv2.GaussianBlur(np.ascontiguousarray(f[..., 0]), (0, 0), 3) / FW         # texture u per step (east)
        dv = -cv2.GaussianBlur(np.ascontiguousarray(f[..., 1]), (0, 0), 3) / FH        # texture v per step (north)
        k = max(float(np.percentile(np.abs(np.concatenate([du.ravel(), dv.ravel()])), 99.9)), 1e-5) * 2.02
        rgb = np.dstack([(du / k + .5) * 255, (dv / k + .5) * 255, np.zeros_like(du)]).round().clip(0, 255).astype(np.uint8)
        o = io.BytesIO(); Image.fromarray(rgb, "RGB").save(o, "PNG", compress_level=9)
        return o.getvalue(), k, float(np.percentile(np.hypot(du * FW, dv * FH), 99))
    fr = []
    for i, tp in enumerate(frame_list):
        st = re.search(r"\d{8}T\d{4}Z", Path(tp).name).group(0); d = Path(tp).parent
        c = {"ground": d / f"ground_{st}.jpg", "alpha": d / f"cloudalpha_{st}.jpg",
             "height": d / f"cloudheight_{st}.png", "meta": d / f"layers_{st}.json"}
        miss = [k for k, v in c.items() if not v.exists()]
        if miss:
            sys.exit(f"--animate: {d} has no {', '.join(miss)} (needs a build with cloud layers)")
        meta = json.loads(c["meta"].read_text())
        if meta.get("height_max_m", 20000) != lmeta.get("height_max_m", 20000):
            print(f">> warning: {st} uses a different height scale; heights may jump")
        if st == stamp:                                   # the main (newest) frame is already loaded
            g, a_, h_, ss, sl = raw, alpha_raw, height_raw, soft_shape, soft_light
        else:
            g, a_, h_ = jpeg_bytes(c["ground"]), jpeg_bytes(c["alpha"], grey=True), c["height"].read_bytes()
            ss, sl = (soft_clouds(a_, h_, meta["sun"], meta.get("height_max_m", 20000)) if soft_shape else (None, None))
        t_ = dt.datetime.strptime(st, "%Y%m%dT%H%MZ").replace(tzinfo=dt.timezone.utc)
        m = np.asarray(Image.open(io.BytesIO(a_)).convert("L").resize((FW, FH), Image.BOX), np.uint8)
        fr.append({"stamp": st, "iso": t_.strftime("%Y-%m-%dT%H:%M:00Z"), "t": t_, "sun": meta["sun"],
                   "ground": g, "alpha": a_, "height": small_png(h_), "soft": ss, "light": sl, "m": m})
        print(f">> frame {i + 1}/{len(frame_list)}: {st}  ({', '.join(f'{k} {v}%' for k, v in meta.get('sources', {}).items())})")
    height_raw = fr[-1]["height"]                         # main frame embedded at the same size as the others
    b64 = lambda kind, data: f"data:image/{kind};base64," + base64.b64encode(data).decode()
    frames_cfg, parts = [], []
    for i, f in enumerate(fr):
        e = {"iso": f["iso"], "sun": f["sun"]}
        if i < len(fr) - 1:
            png, k, p99 = flow(f["m"], fr[i + 1]["m"]); e["flowK"] = k
            parts.append(f'<img id="f{i}m" hidden alt="" src="{b64("png", png)}">')
            print(f">> motion {f['stamp']} -> {fr[i + 1]['stamp']}: 99% of cloud moves under {p99 * 39.1:.0f} km")
            parts += [f'<img id="f{i}{k_}" hidden alt="" src="{b64(kind, f[key])}">' for k_, kind, key in
                      (("g", "jpeg", "ground"), ("a", "jpeg", "alpha"), ("h", "png", "height"))]
            if f["soft"]:
                parts += [f'<img id="f{i}s" hidden alt="" src="{b64("png", f["soft"])}">', f'<img id="f{i}l" hidden alt="" src="{b64("png", f["light"])}">']
        frames_cfg.append(e)
    frame_imgs = "\n".join(parts)
    print(f">> animation: {len(fr)} frames, {fr[0]['stamp']} .. {fr[-1]['stamp']}, {len(frame_imgs) / 1e6:.1f} MB of extra frames")

iso = None
tz = tz_name or city_tz
if not tz:
    try:
        from timezonefinder import TimezoneFinder
        tz = TimezoneFinder().timezone_at(lat=lat, lng=lon)
    except Exception:
        tz = None
if not tz:
    print(">> no time zone known for this place - caption shows UTC only "
          "(pass --tz Area/City, or: python3 -m pip install timezonefinder)")
if stamp:
    from zoneinfo import ZoneInfo
    t = dt.datetime.strptime(stamp, "%Y%m%dT%H%MZ").replace(tzinfo=dt.timezone.utc)
    iso = t.strftime("%Y-%m-%dT%H:%M:00Z")
    utc = f"{t.day} {t:%b %Y, %H:%M} UTC"
    if tz:
        lt = t.astimezone(ZoneInfo(tz))
        hr = lt.strftime("%I").lstrip("0")
        title = title or f"{label} · {lt.day} {lt:%b %Y}, {hr}:{lt:%M %p %Z}"
        sub = sub or (f"{utc} · 3D cloud tops from NOAA satellites + GFS · stars placed for this moment" if layers
                      else f"{utc} · geostationary IR clouds · stars placed for this moment")
        if frames_cfg and not sys.argv[6]:                  # animation, and no -s/--sub given
            t0 = dt.datetime.strptime(frames_cfg[0]["iso"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc).astimezone(ZoneInfo(tz))
            sub = (f"{len(frames_cfg)} satellite times, {t0:%H:%M}–{lt:%H:%M} {lt:%Z} · in-between moments interpolated along "
                   "the cloud motion · 3D cloud tops from NOAA satellites + GFS · stars placed for each moment")
    else:
        title = title or f"{label} · {utc}"
        sub = sub or "geostationary IR clouds · stars placed for this moment"
    print(f">> caption: {title}  |  {sub}")
title = title or label; sub = sub or ""
# "next 48 hours" playback (still pages with cloud layers): the day map and the city lights on their own, so the page can move
# day and night. From the build (daymap_/lights_ files), or for older builds from the GIBS maps in the cache.
day_raw = lights_raw = None
if layers and not frames_cfg and os.environ.get("GLOBE_TIME48") != "0":
    try:
        import numpy as np
        from PIL import Image
        Image.MAX_IMAGE_PIXELS = None
        d = Path(tex).parent; dm, lm = d / f"daymap_{stamp}.jpg", d / f"lights_{stamp}.jpg"
        gw = Image.open(layers["ground"]).width; gw = min(gw, int(width)) if width else gw
        dw = gw // 2 if os.environ.get("GLOBE_STYLIZED") == "1" else gw
        def biggest(tag):
            hits = []
            for cd in {Path(os.environ.get("GLOBE_CACHE") or Path(os.environ["GLOBE_KIT"]) / "cache"), d.parent / "cache", Path(os.environ["GLOBE_KIT"]) / "cache"}:
                if cd.is_dir(): hits += [(int(m.group(1)), cd / f.name) for f in cd.iterdir() if (m := re.fullmatch(rf"{tag}_(\d+)\.jpg", f.name))]
            return max(hits)[1] if hits else None
        dsrc = dm if dm.exists() else biggest("day")
        nsrc = lm if lm.exists() else biggest("night")
        if dsrc and nsrc:
            im = Image.open(dsrc).convert("RGB")
            if im.width != dw: im = im.resize((dw, dw // 2), Image.LANCZOS)
            b = io.BytesIO(); im.save(b, "JPEG", quality=min(int(quality), 85)); day_raw = b.getvalue()
            li = Image.open(nsrc)
            if nsrc != lm:                                   # the raw night map: the same curve as build_globe.py's ground
                nl = np.clip((np.asarray(li.convert("RGB").resize((gw // 2, gw // 4), Image.BILINEAR), np.float32).mean(axis=2) / 255 - 0.08) / 0.92, 0, 1) ** 1.6
                li = Image.fromarray((nl * 255 + 0.5).astype(np.uint8))
            else: li = li.convert("L")
            if li.width != gw // 2: li = li.resize((gw // 2, gw // 4), Image.BILINEAR)
            b = io.BytesIO(); li.save(b, "JPEG", quality=85); lights_raw = b.getvalue()
            print(f">> 48-hour playback: day map {dw} px ({len(day_raw) / 1e6:.1f} MB) and city lights ({len(lights_raw) / 1e6:.1f} MB) from {dsrc.parent}")
        else:
            print(">> 48-hour playback: no separate day map / city lights found; the playback moves stars and satellites, not day and night")
    except Exception as e:
        print(f">> 48-hour playback: day/night maps skipped ({e})")
if not out:
    span = f"{frames_cfg[0]['iso'][:16].replace('-', '').replace(':', '')}Z-{stamp}" if frames_cfg else (stamp or 'globe')
    out = f"earth_{span}_{re.sub(r'[^A-Za-z0-9]+', '_', norm(label) or 'pin')}{'_anim' if frames_cfg else ''}{'_stylized' if os.environ.get('GLOBE_STYLIZED') == '1' else ''}.html"

cfg = {"iso": iso, "lat": lat, "lon": lon, "label": label, "starR": float(star_r), "starsOn": stars_on == "1",
       "layers": bool(layers), "exag": float(exag),
       "sun": lmeta["sun"] if layers else None, "zmax": lmeta.get("height_max_m", 20000) if layers else 20000,
       "dem": dem_cfg, "terrainOn": os.environ.get("GLOBE_TERRAIN_ON") == "1", "soft": bool(soft_shape), "frames": frames_cfg, "tz": tz, "depthOn": os.environ.get("GLOBE_DEPTH_ON") == "1",
       "stylized": bool(layers) and os.environ.get("GLOBE_STYLIZED") == "1",
       "time48": os.environ.get("GLOBE_TIME48") != "0" and not frames_cfg and bool(iso), "daynight": bool(day_raw)}
# satellites: orbital elements for the time of the picture (the middle of an animation); never a reason for the build to fail
sats = []
if os.environ.get("GLOBE_SATS") != "0" and (iso or frames_cfg):
    try:
        import datetime as _dt
        sys.path.insert(0, os.environ["GLOBE_KIT"]); import satellites
        ts = [_dt.datetime.strptime(f["iso"], "%Y-%m-%dT%H:%M:%SZ") for f in frames_cfg] if frames_cfg else [_dt.datetime.strptime(iso, "%Y-%m-%dT%H:%M:%SZ")]
        mid = (ts[0] + (ts[-1] - ts[0]) / 2).replace(tzinfo=_dt.timezone.utc)
        sats = satellites.get_tles(mid, os.environ.get("GLOBE_CACHE") or Path(os.environ["GLOBE_KIT"]) / "cache", os.environ.get("GLOBE_TLE") or None)
        print(">> satellites: " + (", ".join((f"{s_['name']} ({s_['src']}, {s_['age_days']:.1f} days from the picture)" if s_["l1"] else f"{s_['name']} (at its station)") for s_ in sats) or "none found; the page is built without them"))
    except Exception as e:
        print(f">> satellites: skipped ({e})")
cfg["sats"] = sats
# the satellites' own pictures (sat_images.py), shown on the globe when one is selected
sat_imgs = ""
if sats and os.environ.get("GLOBE_SATIMG") != "0" and stamp and not frames_cfg:
    ixp = Path(tex).parent / f"satimg_{stamp}.json"
    if ixp.exists():
        ix = json.loads(ixp.read_text()); n = 0; tot = 0
        for s_ in sats:
            e = ix.get(str(s_["id"]))
            if not e or not (Path(tex).parent / e["file"]).exists(): continue
            b = (Path(tex).parent / e["file"]).read_bytes(); tot += len(b); n += 1
            s_["img"] = {"desc": e["desc"], "source": e["source"]}
            mime = "image/webp" if e["file"].endswith(".webp") else "image/jpeg"
            sat_imgs += f'<img id="si{s_["id"]}" hidden alt="" src="data:{mime};base64,{base64.b64encode(b).decode()}">\n'
            if s_["kind"] in ("landsat", "sentinel2", "terra", "npp"):
                # where this picture has data, as a small map (1440 x 720, share of each cell with data): the page colours
                # the box under the satellite from it, without having to decode the big picture
                try:
                    import numpy as _np
                    from PIL import Image as _Im
                    _has = _np.asarray(_Im.open(io.BytesIO(b)).convert("RGB")).max(2) > 10
                    _m = _Im.fromarray(_has.astype(_np.uint8) * 255).resize((1440, 720), _Im.BOX); _bio = io.BytesIO(); _m.save(_bio, "PNG", optimize=True)
                    sat_imgs += f'<img id="sm{s_["id"]}" hidden alt="" src="data:image/png;base64,{base64.b64encode(_bio.getvalue()).decode()}">\n'
                except Exception as e_:
                    print(f"   (no coverage map for {s_['name']}: {e_})")
        print(f">> satellite pictures: {n} ({tot / 1e6:.1f} MB) from {ixp.name}")
    else:
        print(f">> satellite pictures: none ({ixp.name} not found; make them with sat_images.py)")
sky = (vendor / "sky.json").read_text(encoding="utf-8")
js = lambda p: "data:text/javascript;base64," + base64.b64encode(p.read_bytes()).decode()
safe = lambda s: s.replace("</", "<\\/")

page = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>__TITLE__</title>
<style>
html,body{margin:0;height:100%;background:#02040a;color:#d6e2f0;font:15px/1.5 system-ui,sans-serif;overflow:hidden}
#c{position:fixed;inset:0;width:100%;height:100%;display:block;touch-action:none}
#cap{position:fixed;left:16px;right:16px;bottom:14px;pointer-events:none;text-shadow:0 1px 4px #000}
#cap h1{font:600 clamp(22px,4vw,34px)/1.05 system-ui,sans-serif;margin:0 0 4px;color:#fff}
#cap small{color:#7f93a8}
#ui{position:fixed;top:12px;right:12px;display:flex;flex-direction:column;align-items:flex-end;gap:8px}
#anim{position:fixed;top:12px;left:12px;display:flex;align-items:center;gap:10px;background:rgba(8,16,30,.8);padding:7px 12px;border-radius:12px;font:500 14px system-ui,sans-serif;color:#fff;z-index:3}
#anim[hidden]{display:none}#anim input{width:min(34vw,380px);accent-color:#4fb3e8}#anim #tlab{min-width:4.6em;font-variant-numeric:tabular-nums}
#fps{position:fixed;top:12px;left:12px;background:rgba(8,16,30,.8);padding:5px 10px;border-radius:10px;font:600 14px ui-monospace,Menlo,monospace;z-index:3;pointer-events:none;white-space:pre}
#bench{min-height:34px;margin:4px 0 6px;font-size:14px}
#anim:not([hidden])~#fps{top:66px}#fps[hidden]{display:none}
#anim select{background:#163a5e;color:#fff;border:0;border-radius:8px;padding:4px 6px;font:inherit}#play{min-width:2.6em}
#btns{display:flex;flex-wrap:wrap;gap:8px;justify-content:flex-end}
#leave{position:fixed;top:68px;left:50%;transform:translateX(-50%);z-index:4;background:#7a4b12}#leave[hidden]{display:none}
#anim.t48 #tname{color:#ffd27a;font-weight:600;white-space:nowrap}
#satcard{position:fixed;left:16px;bottom:118px;width:min(360px,calc(100vw - 24px));box-sizing:border-box;z-index:6;background:rgba(8,16,30,.92);
  border:1px solid var(--sc,#2b4a72);border-left-width:5px;border-radius:12px;padding:10px 14px 12px;font-size:14px;line-height:1.45;color:#d6e2f0}
#satcard[hidden]{display:none}#satcard h2{margin:0 30px 6px 0;font:700 19px system-ui,sans-serif;color:var(--sc,#fff)}
#satcard p{margin:0 0 7px}#satcard #scr{color:#ffd27a}#satcard #scl,#satcard #sco{color:#8fa6c0;font-size:12.5px;margin:0}
#satcard #scb{color:#ffb4ab;font-size:12.5px}#satcard #scp{color:#9fe0ff}#satcard #scp button{min-height:28px;padding:0 10px;margin-left:6px;font-size:13px}
#picnote{position:fixed;top:120px;left:50%;transform:translateX(-50%);z-index:4;max-width:min(560px,calc(100vw - 24px));background:rgba(8,16,30,.85);
  border:1px solid #2b4a72;border-radius:10px;padding:5px 12px;font-size:13px;line-height:1.4;color:#cfe3f5;text-align:center;pointer-events:none}#picnote[hidden]{display:none}
#scx{position:absolute;top:6px;right:6px;min-height:32px;width:32px;padding:0;font-size:20px;line-height:1;background:transparent;color:#8fa6c0}#scx:hover{color:#fff}
button{background:#163a5e;color:#fff;border:0;border-radius:8px;padding:0 14px;min-height:44px;font:inherit;cursor:pointer}
button:focus-visible,input:focus-visible{outline:2px solid #4fb3e8;outline-offset:2px}
#opts{background:rgba(8,16,30,.78);border:1px solid #1e3350;border-radius:10px;padding:6px 12px}
#opts label{display:flex;align-items:center;gap:8px;min-height:36px;cursor:pointer}#opts label[hidden]{display:none}
#opts input{width:18px;height:18px;accent-color:#4fb3e8}
#opts hr{border:0;border-top:1px solid #1e3350;margin:4px 0}
#opts .rng{flex-wrap:wrap;gap:4px 8px}#opts .rng input{width:150px;height:28px}#opts output{min-width:2.5em;color:#9cc3ff}
#lay[aria-expanded=true]{background:#24557f}
#vr{background:#6a3fa0}#vr:disabled{background:#3a3150;color:#bbb;cursor:default}
/* phones: tighter controls, smaller caption, panel collapsed by default (Layers button) */
@media (max-width:600px){
  #ui{top:8px;right:8px;gap:6px}#btns{gap:6px}
  button{min-height:40px;padding:0 11px;font-size:14px}
  #opts{padding:4px 10px;font-size:14px;max-height:calc(100vh - 150px);overflow:auto}
  #opts label{min-height:34px;gap:7px}#opts .rng input{width:110px}
  #cap{left:10px;right:10px;bottom:8px}
  #cap h1{font-size:19px;margin-bottom:2px}#cap div{font-size:12.5px;line-height:1.35}
  #cap small{display:block;font-size:10.5px;line-height:1.3;margin-top:2px}
  #anim.t48{top:auto;bottom:118px;left:8px;right:8px;gap:8px;padding:6px 10px}#anim.t48 input{flex:1;width:auto;min-width:0}
  #satcard{right:8px;left:8px;bottom:8px;width:auto;font-size:13.5px}#picnote{top:112px;font-size:12px}
}
#load{position:fixed;inset:0;display:grid;place-items:center;color:#8aa;pointer-events:none}
#tip,.tlab{position:fixed;pointer-events:none;background:rgba(6,12,24,.92);border:1px solid #2b4a72;border-radius:8px;padding:6px 10px;font-size:14px;line-height:1.35;color:#d6e2f0;white-space:nowrap;transform:translate(14px,-50%);z-index:5}
#tip b,.tlab b{color:#fff;font-size:15px}#tip span,.tlab span{color:#8fa6c0}
body.explore #c{cursor:crosshair}
</style></head><body>
<canvas id="c"></canvas><div id="load">loading…</div><div id="tip" hidden></div>
<div id="cap"><h1>__TITLE__</h1><div>__SUB__</div><small><span id="exnote"></span>Star map seen from outside the celestial sphere, so constellations appear mirror-reversed. Star data: d3-celestial. __DEMCREDIT__</small></div>
<div id="anim" hidden><button id="play" title="Play / pause (space)">❚❚</button><input id="tl" type="range" min="0" max="1000" value="0" aria-label="Time"><span id="tlab"></span><select id="spd" title="Speed"><option value="0.5">½×</option><option value="1" selected>1×</option><option value="2">2×</option><option value="4">4×</option></select></div>
<div id="fps" hidden></div>
<button id="leave" hidden></button>
<div id="satcard" hidden role="dialog" aria-label="About this satellite"><button id="scx" title="Close (Esc)" aria-label="Close">×</button><h2></h2><p id="sci"></p><p id="scr"></p><p id="scp" hidden></p><p id="scb" hidden></p><p id="scl"></p><p id="sco"></p></div>
<div id="picnote" hidden></div>
<div id="ui">
  <div id="btns"><button id="vr" disabled title="Open this page in Meta Quest Browser or Safari on Apple Vision Pro to enter VR">VR: use a headset</button><button id="spin">Spin</button><button id="go"></button><button id="lay" aria-expanded="true" aria-controls="opts">Layers</button></div>
  <div id="opts">
    <label><input type="checkbox" id="oStars"> Star map</label>
    <label><input type="checkbox" id="oCons" checked> Constellations</label>
    <label><input type="checkbox" id="oExp"> Explore stars</label>
    <label><input type="checkbox" id="oPin" checked> City pin</label>
    <label><input type="checkbox" id="oGrid"> Lat/lon grid</label>
    <label hidden><input type="checkbox" id="oSat"> Satellites</label>
    <label title="Frames per second (also on the VR panel's FPS button); add ?fps=1 to the address to start with it on"><input type="checkbox" id="oFps"> Frame rate</label>
    <button id="bench" type="button" title="Switch features off one at a time for a few seconds each and show the frame rate of each (keep the view still)">Run benchmark</button>
    <div id="cl" hidden><hr>
      <label><input type="checkbox" id="oCld" checked> Clouds</label>
      <label><input type="checkbox" id="o3d" checked> 3D cloud tops</label>
      <label title="Rounded tops, billowy edges and richer light, for display; off shows the clouds as measured"><input type="checkbox" id="oSoft" checked> Soft clouds</label>
      <label title="See-through layers between an estimated cloud base and the measured top: cloud sides and thickness at the globe's edge and up close (cloud bases are estimated)"><input type="checkbox" id="oStack"> Cloud depth</label>
      <label hidden title="Cloud with tops above about 6.5 km: cirrus and the tops of storms"><input type="checkbox" id="oHi" checked> High clouds</label>
      <label hidden title="Cloud with tops below about 6.5 km"><input type="checkbox" id="oLo" checked> Low and middle clouds</label>
      <label><input type="checkbox" id="oShd" checked> Cloud shadows</label>
      <label><input type="checkbox" id="oTer" disabled> Terrain (relief)</label>
      <label class="rng" for="oExag">Height × <output id="exv"></output><input type="range" id="oExag" min="1" max="60" step="1"></label>
    </div>
  </div>
</div>
<script id="cfg" type="application/json">__CFG__</script>
<script id="sky" type="application/json">__SKY__</script>
<script id="dem" type="application/octet-stream">__DEM__</script>
<script>__SATJS__</script>
<script type="importmap">{"imports":{"three":"__THREE__","orbit":"__ORBIT__"}}</script>
<script type="module">
import * as THREE from 'three'; import { OrbitControls } from 'orbit';
const $ = id => document.getElementById(id);
const CFG = JSON.parse($('cfg').textContent), SKY = JSON.parse($('sky').textContent);
const D = Math.PI / 180;
const SAT = { list: [], far: 0, hovXR: [], hovD: null, on: false, riding: null, sel: null, last: null, save: null, card: { s: null }, frame() {}, pick: () => false, leave() {}, hit: () => null,
  select() {}, showCard() {}, hideCard() {}, cardOn: () => false, cardHit: () => false };   // filled in below when the page has satellites
// Earth-fixed position for lat/lon (deg) at radius r; matches three.js SphereGeometry UVs
const P = (lat, lon, r) => new THREE.Vector3(r * Math.cos(lat * D) * Math.cos(lon * D), r * Math.sin(lat * D), -r * Math.cos(lat * D) * Math.sin(lon * D));

const r = new THREE.WebGLRenderer({ canvas: $('c'), antialias: true }); r.setPixelRatio(Math.min(devicePixelRatio, 2));
const sc = new THREE.Scene(), cam = new THREE.PerspectiveCamera(35, 1, .01, 200);
const ctl = new OrbitControls(cam, r.domElement);
ctl.enableDamping = true; ctl.enablePan = false; ctl.minDistance = 1.25; ctl.maxDistance = 14;
// how far out the view may go: 14 Earth radii, or far enough to have the furthest satellite's whole orbit in view
// (geostationary: 6.6 Earth radii out), whichever is more; narrow screens need more distance for that
function zoomMax() {
  const v = cam.fov * D / 2, h = Math.atan(Math.tan(v) * cam.aspect);
  return Math.max(14, SAT.far ? Math.min(90, SAT.far * 1.15 / Math.sin(.9 * Math.min(v, h))) : 0);
}
ctl.autoRotate = false; ctl.autoRotateSpeed = .5;   // start still, centred on the city
const R = CFG.starR;
// holder: where the globe sits in VR (identity on a normal screen); world: the Earth-fixed frame
const holder = new THREE.Group(), world = new THREE.Group(); holder.add(world); sc.add(holder);
// distance at which the whole Earth fills ~66% of the shorter screen side
function fitDistance() {
  const v = cam.fov * D / 2, h = Math.atan(Math.tan(v) * cam.aspect);
  return 1 / Math.sin(0.66 * Math.min(v, h));
}
function centreOnCity() { SAT.leave(); cam.position.copy(P(CFG.lat, CFG.lon, fitDistance()).applyQuaternion(world.quaternion)); ctl.update(); }

// ---------------- Earth (+ separate 3D cloud layer when the build produced one)
const TL = new THREE.TextureLoader();
const tex = TL.load($('earth').src, () => $('load').remove());
tex.anisotropy = r.capabilities.getMaxAnisotropy();
// tileable 3D value noise (lattices of 8 and 16 cells per period) for the soft clouds' billow detail
function noiseTex(N) {
  let sd = 12345; const rnd = () => (sd = (sd * 16807) % 2147483647) / 2147483647;
  const oct = [[8, .65], [16, .35]].map(([L, w]) => ({ L, w, g: Float32Array.from({ length: L ** 3 }, rnd) }));
  const d = new Uint8Array(N ** 3), sm = t => t * t * (3 - 2 * t), l = (a, b, t) => a + (b - a) * t;
  for (let z = 0, i = 0; z < N; z++) for (let y = 0; y < N; y++) for (let x = 0; x < N; x++, i++) {
    let v = 0;
    for (const { L, w, g } of oct) {
      const fx = x * L / N, fy = y * L / N, fz = z * L / N, x0 = Math.floor(fx), y0 = Math.floor(fy), z0 = Math.floor(fz);
      const tx = sm(fx - x0), ty = sm(fy - y0), tz = sm(fz - z0), G = (a, b, c) => g[((c % L) * L + (b % L)) * L + (a % L)];
      v += w * l(l(l(G(x0, y0, z0), G(x0 + 1, y0, z0), tx), l(G(x0, y0 + 1, z0), G(x0 + 1, y0 + 1, z0), tx), ty),
                 l(l(G(x0, y0, z0 + 1), G(x0 + 1, y0, z0 + 1), tx), l(G(x0, y0 + 1, z0 + 1), G(x0 + 1, y0 + 1, z0 + 1), tx), ty), tz);
    }
    d[i] = v * 255;
  }
  const t = new THREE.Data3DTexture(d, N, N, N); t.format = THREE.RedFormat;
  t.wrapS = t.wrapT = t.wrapR = THREE.RepeatWrapping; t.minFilter = t.magFilter = THREE.LinearFilter; t.needsUpdate = true;
  return t;
}
// VR: the same three octaves as the cloud shader's fbm(), summed ahead of time into one 96^3 texture with mip-maps, so the headset
// reads one texel block per pixel instead of three (and the mip-maps do the fading of detail finer than a pixel)
function noiseTex1() {
  const N = 96, acc = new Float32Array(N ** 3), sm = t => t * t * (3 - 2 * t); let sd = 4242; const rnd = () => (sd = (sd * 16807) % 2147483647) / 2147483647;
  for (const [L, w] of [[8, .6 * .65], [16, .6 * .35], [16, .3 * .65], [32, .3 * .35], [32, .15 * .65], [32, .15 * .35]]) {   // lattice, weight (finest folded into 32)
    const g = Float32Array.from({ length: L ** 3 }, rnd), i0 = new Int32Array(N), i1 = new Int32Array(N), t = new Float32Array(N);
    for (let x = 0; x < N; x++) { const f = x * L / N, c = Math.floor(f); i0[x] = c % L; i1[x] = (c + 1) % L; t[x] = sm(f - c); }
    for (let z = 0, i = 0; z < N; z++) { const z0 = i0[z] * L * L, z1 = i1[z] * L * L, tz = t[z];
      for (let y = 0; y < N; y++) { const a = z0 + i0[y] * L, b = z0 + i1[y] * L, c = z1 + i0[y] * L, d = z1 + i1[y] * L, ty = t[y];
        for (let x = 0; x < N; x++, i++) { const x0 = i0[x], x1 = i1[x], tx = t[x];
          const p = g[a + x0] + (g[a + x1] - g[a + x0]) * tx, q = g[b + x0] + (g[b + x1] - g[b + x0]) * tx, u = g[c + x0] + (g[c + x1] - g[c + x0]) * tx, v = g[d + x0] + (g[d + x1] - g[d + x0]) * tx;
          const lo = p + (q - p) * ty, hi = u + (v - u) * ty; acc[i] += w * (lo + (hi - lo) * tz - .5); } } }
  }
  const d = new Uint8Array(N ** 3); for (let i = 0; i < d.length; i++) d[i] = Math.max(0, Math.min(255, (.5 + acc[i] * 2.2) * 255));
  const tx = new THREE.Data3DTexture(d, N, N, N); tx.format = THREE.RedFormat; tx.wrapS = tx.wrapT = tx.wrapR = THREE.RepeatWrapping;
  tx.minFilter = THREE.LinearMipmapLinearFilter; tx.magFilter = THREE.LinearFilter; tx.generateMipmaps = true; tx.needsUpdate = true; return tx;
}
let clouds = null, U = null, earthMesh = null, inXR = false, demU16 = null, animSet = null; const preQ = [];
const ANIM = !!(CFG.layers && CFG.frames && CFG.frames.length > 1);
const earthGeo = new THREE.SphereGeometry(1, 256, 128);
let earthGeoT = null, earthGeoTX = null, cloudGeo = null, cloudGeoXR = null;
let sty = null;                                    // --stylized: the two cloud spheres [low and middle, high]
const shells = []; let shellGeo = null, shellGeoXR = null, depthOn = false, cloudsFull = null, cloudsXR = null, cloudsLite = null;
// automatic quality in VR, while the headset misses its frame rate: level 0 = 2 depth layers, 1 = 1 layer, 2 = depth paused,
// 3 = top clouds without billow noise; it steps back up when the frame rate recovers. force: set by the benchmark
const XQ = { level: 0, force: null, low: 0, good: 0, grace: 0, upWait: 6, lastUp: -1e9, drops: 0, worst: 0, res: 1, resForced: false, t0: 0 };
const xqLevel = () => XQ.force ?? XQ.level, xqLayers = () => depthOn ? Math.max(0, 2 - xqLevel()) : 0;
if (CFG.layers) {
  // textures are used as stored (sRGB values in, sRGB values out), so no colour-space conversion
  tex.colorSpace = THREE.NoColorSpace;
  const aT = TL.load($('calpha').src); aT.anisotropy = r.capabilities.getMaxAnisotropy();
  const hT = TL.load($('cheight').src); hT.generateMipmaps = false; hT.minFilter = THREE.LinearFilter;
  for (const t of [tex, aT, hT]) t.wrapS = THREE.RepeatWrapping;
  const sun = P(CFG.sun[0], CFG.sun[1], 1).normalize();
  const dem0 = new THREE.DataTexture(new Uint16Array([0]), 1, 1, THREE.RedFormat, THREE.HalfFloatType); dem0.needsUpdate = true;
  // soft clouds (display only): smoothed, edge-tapered tops (csoft) and baked light terms (clight); 3D billow noise
  const sT = CFG.soft ? TL.load($('csoft').src) : hT, lT = CFG.soft ? TL.load($('clight').src) : hT;
  for (const t of [sT, lT]) { t.generateMipmaps = false; t.minFilter = THREE.LinearFilter; t.wrapS = THREE.RepeatWrapping; }
  U = { uGround: { value: tex }, uAlpha: { value: aT }, uHeight: { value: hT }, uSun: { value: sun },
        uSoft: { value: sT }, uLight: { value: lT }, uSoftOn: { value: CFG.soft ? 1 : 0 }, uNoise: { value: noiseTex(CFG.soft ? 64 : 2) }, uNoise1: { value: null },
        uExag: { value: CFG.exag }, uZmax: { value: CFG.zmax / 6371000 }, uShadow: { value: 1 }, uClouds: { value: 1 },
        // terrain: DEM normalised 0..1 over 0..dem.max metres; uTerr = exaggeration while terrain is shown, else 0
        uDem: { value: dem0 }, uTerr: { value: 0 }, uDemK: { value: CFG.dem ? CFG.dem.max / 6371000 : 0 },
        // animation: second frame of the pair, motion field, position within the step (unused by still pages)
        uGround2: { value: tex }, uAlpha2: { value: aT }, uHeight2: { value: hT }, uSoft2: { value: sT }, uLight2: { value: lT },
        uFlow: { value: hT }, uF: { value: 0 }, uFlowK: { value: 0 },
        // 48-hour playback: the day map and city lights on their own; uDyn 1 while the moment shown is not the picture's
        uDayM: { value: tex }, uNightM: { value: tex }, uDyn: { value: 0 } };
  if (CFG.daynight && !ANIM) {
    const dT = TL.load($('dmap').src), nT = TL.load($('nmap').src);
    for (const t of [dT, nT]) { t.colorSpace = THREE.NoColorSpace; t.wrapS = THREE.RepeatWrapping; t.anisotropy = r.capabilities.getMaxAnisotropy(); }
    U.uDayM.value = dT; U.uNightM.value = nT;
  }
  if (ANIM) {
    // frame i's maps; the newest frame is the page's main one. Kinds: g ground, a opacity, h height, s soft shape,
    // l soft light, m motion i -> i+1. Only frames near the current moment stay on the GPU.
    const ftex = {}, main = { g: tex, a: aT, h: hT, s: sT, l: lT }, N = CFG.frames.length;
    const frameTex = (i, kind) => {
      if (!CFG.soft && (kind === 's' || kind === 'l')) kind = 'h';
      if (i === N - 1 && kind !== 'm') return main[kind];
      const key = i + kind; if (ftex[key]) return ftex[key];
      const img = $('f' + key), t = new THREE.Texture(img); t.wrapS = THREE.RepeatWrapping;
      if (kind === 'g') t.colorSpace = THREE.NoColorSpace;
      else if (kind === 'a') t.anisotropy = r.capabilities.getMaxAnisotropy();
      else { t.generateMipmaps = false; t.minFilter = THREE.LinearFilter; }
      if (img.complete) t.needsUpdate = true; else img.addEventListener('load', () => { t.needsUpdate = true; }, { once: true });
      return (ftex[key] = t);
    };
    const fT = CFG.frames.map(f => Date.parse(f.iso)), sunV = CFG.frames.map(f => P(f.sun[0], f.sun[1], 1).normalize());
    let pairK = -1;
    animSet = ms => {              // show the moment ms (epoch milliseconds, within the frames' span)
      let k = 0; while (k < N - 2 && ms >= fT[k + 1]) k++;
      const f = Math.min(1, Math.max(0, (ms - fT[k]) / (fT[k + 1] - fT[k])));
      if (k !== pairK) {
        pairK = k;
        for (const [u, kind] of [['Ground', 'g'], ['Alpha', 'a'], ['Height', 'h'], ['Soft', 's'], ['Light', 'l']]) {
          U['u' + u].value = frameTex(k, kind); U['u' + u + '2'].value = frameTex(k + 1, kind);
        }
        U.uFlow.value = frameTex(k, 'm'); U.uFlowK.value = CFG.frames[k].flowK;
        for (const key in ftex) { const i = parseInt(key, 10); if (i < k - 1 || i > k + 2) ftex[key].dispose(); }
        if (k + 2 < N) for (const kind of 'gahslm') if (kind !== 'm' || k + 2 < N - 1) preQ.push(frameTex(k + 2, kind));   // uploaded one per frame
      }
      U.uF.value = f;
      U.uSun.value.copy(sunV[k]).lerp(sunV[k + 1], f).normalize();
      // the star map turns with sidereal time, relative to the newest frame it was placed for
      sky.rotation.y = -((ms - fT[N - 1]) / 864e5) * 360.98564736629 * D; zen.rotation.y = -sky.rotation.y;
    };
  }
  const UV = 'vec2 toUv(vec3 p){return vec2(atan(-p.z,p.x)/6.2831853+.5, asin(clamp(p.y,-1.,1.))/3.1415927+.5);}';
  // animation: every per-frame map is read from the two frames around the current moment, each moved along the
  // cloud motion (uFlow, texture units per step) by its share of the step, then blended. A still page compiles
  // the same macros as plain lookups of its one frame, so its shaders do exactly what they did before.
  const ANI = ANIM ? `#define ANIM
uniform sampler2D uFlow,uGround2,uAlpha2,uHeight2,uSoft2,uLight2;uniform float uF,uFlowK;
vec2 FL(vec2 t){return (textureLod(uFlow,t,0.).rg-.5)*uFlowK;}
vec4 WL(sampler2D A,sampler2D B,vec2 t,float l){vec2 d=FL(t);return mix(textureLod(A,t-uF*d,l),textureLod(B,t+(1.-uF)*d,l),uF);}
vec4 WT(sampler2D A,sampler2D B,vec2 t){vec2 d=FL(t);return mix(texture(A,t-uF*d),texture(B,t+(1.-uF)*d),uF);}
vec3 SPH(vec2 t){float la=(t.y-.5)*3.1415927,th=(t.x-.5)*6.2831853;return vec3(cos(la)*cos(th),sin(la),-cos(la)*sin(th));}
` : `#define WL(A,B,t,l) textureLod(A,t,l)
#define WT(A,B,t) texture(A,t)
`;
  // ground height above sea level in Earth radii, exaggerated exactly like the cloud tops
  const TER = 'uniform sampler2D uDem;uniform float uTerr,uDemK;float T(vec2 t){return textureLod(uDem,t,0.).r*uDemK*uTerr;}';
  // cloud-top height 0..1 of zmax: softened for display, or as measured
  const CHK = 'uniform sampler2D uHeight,uSoft;uniform float uSoftOn;float CH(vec2 t){return uSoftOn>.5?WL(uSoft,uSoft2,t,0.).r:WL(uHeight,uHeight2,t,0.).r;}';
  earthMesh = new THREE.Mesh(earthGeo, new THREE.ShaderMaterial({ uniforms: U,
    vertexShader: `${ANI}${TER}varying vec2 vUv;varying vec3 vP,vT;
      void main(){vUv=uv;vP=normalize(position);vT=vP;float h=0.;
        if(uTerr>0.){vec4 dm=textureLod(uDem,uv,0.)*uDemK*uTerr;h=dm.r;   // displaced surface and its normal (for hill shading)
          float cl=max(sqrt(1.-vP.y*vP.y),.05);                    // slopes baked when the page loads (g: east, b: north)
          float he=dm.g/(6.2831853*cl), hn=dm.b/3.1415927;
          vec3 e=normalize(vec3(vP.z,0.,-vP.x)+1e-6),nn=cross(vP,e);vT=normalize(vP-he*e-hn*nn);}
        gl_Position=projectionMatrix*modelViewMatrix*vec4(vP*(1.+h),1.);}`,
    fragmentShader: `${ANI}${TER}${CHK}uniform sampler2D uGround,uAlpha,uDayM,uNightM;uniform vec3 uSun;uniform float uExag,uZmax,uShadow,uClouds,uDyn;
      varying vec2 vUv;varying vec3 vP,vT;${UV}
      void main(){
#ifdef ANIM
        vec3 g=mix(texture(uGround,vUv),texture(uGround2,vUv),uF).rgb;   // day/night ground: cross-fade
#else
        vec3 g=texture2D(uGround,vUv).rgb;
        if(uDyn>.5){                                       // day and night for another moment: build_globe.py's ground recipe
          float c0=dot(vP,uSun),dw=smoothstep(-.12,.10,c0);vec3 dd=texture2D(uDayM,vUv).rgb;float nl=texture2D(uNightM,vUv).r;
          g=pow(clamp((dd*.07+nl*vec3(1.,.78,.45)*1.3)*(1.-dw)+dd*(.55+.45*clamp(c0*4.,0.,1.))*dw,0.,1.),vec3(1./1.1));}
#endif
        float cs=dot(vP,uSun);
        if(uTerr>0.){float rel=clamp(1.+2.*(dot(normalize(vT),uSun)-cs),.45,1.4);g*=mix(1.,rel,smoothstep(0.,.2,cs));}
        if(uShadow>.5&&uClouds>.5&&cs>.02){                 // shadow of the cloud that sits sunward of this point
          vec3 sh=normalize(uSun-cs*vP); float tz=min(sqrt(1.-cs*cs)/cs,4.);
          float h=max(CH(vUv)*uZmax*max(uExag,1.)-T(vUv),0.);   // cloud height above the ground
          float a=WL(uAlpha,uAlpha2,toUv(normalize(vP+sh*h*tz)),1.).r;
          g*=1.-.55*a*smoothstep(.02,.15,cs);
        }
        gl_FragColor=vec4(g,1.);
      }` }));
  world.add(earthMesh);
  cloudGeo = new THREE.SphereGeometry(1, 1024, 512);
  clouds = new THREE.Mesh(cloudGeo, new THREE.ShaderMaterial({ uniforms: U,
    transparent: true, depthWrite: false,
    vertexShader: `${ANI}${TER}${CHK}uniform float uExag,uZmax;uniform vec3 uSun;varying vec2 vUv;varying vec3 vN,vS,vV,vSv;
#ifdef SHELL
      uniform float uS;uniform sampler2D uAlpha;precision highp sampler3D;uniform sampler3D uNoise;varying vec3 vNv;
#endif
      // cloud-top height above sea level, never below the ground under it (both exaggerated alike)
      float H(vec2 t){return max(CH(t)*uZmax*uExag,T(t));}
      void main(){vUv=uv;vN=normalize(position);float h=H(uv);
        // smooth surface normal of the displaced shell from height differences east-west and north-south
        vec2 px=1./vec2(uSoftOn>.5?textureSize(uSoft,0):textureSize(uHeight,0));float cl=max(sqrt(1.-vN.y*vN.y),.05);
        float he=(H(uv+vec2(px.x,0.))-H(uv-vec2(px.x,0.)))/(2.*px.x*6.2831853*cl);
        float hn=(H(uv+vec2(0.,px.y))-H(uv-vec2(0.,px.y)))/(2.*px.y*3.1415927);
        vec3 e=normalize(vec3(vN.z,0.,-vN.x)+1e-6),nn=cross(vN,e);   // east, north
        vS=normalize(vN-he*e-hn*nn);
#ifdef SHELL
        // cloud depth: a layer between an estimated base and the top (faint cloud shallow, dense cloud deep),
        // spaced a little irregularly so the layers don't read as slices
        float sa=WL(uAlpha,uAlpha2,uv,0.).r, sg=T(uv), sb=max(sg,h*(1.-mix(.25,.85,sa*sa)));
        float sj=(textureLod(uNoise,vN*13.,0.).r-.5)*.17;
        h=max(mix(sb,h,clamp(uS+sj,0.,1.)),sg); vNv=normalMatrix*vN;
#endif
        float lift=uTerr>0.?.0004:.0015;                  // small gap above the surface; smaller over terrain
        vec4 mv=modelViewMatrix*vec4(vN*(1.+lift+h),1.);vV=mv.xyz;vSv=normalMatrix*uSun;   // for the silver lining
        gl_Position=projectionMatrix*mv;}`,
    fragmentShader: `${ANI}${CHK}precision highp sampler3D;uniform sampler2D uAlpha,uLight;uniform sampler3D uNoise;uniform vec3 uSun;uniform float uExag;
      varying vec2 vUv;varying vec3 vN,vS,vV,vSv;
#ifdef SHELL
      uniform float uS;varying vec3 vNv;
      // inner layers: darker deeper down; faint seen from above (the top keeps the measured opacity), denser edge-on
      #define SHADE(c) ((c)*mix(.6,.94,uS))
#ifdef LITE
      // VR: only where the cloud is seen at an angle (from straight above these layers barely show anyway)
      #define SHA(a) ((a)*.42*vE)
#else
      #define SHA(a) ((a)*.42*mix(.15,1.,smoothstep(.2,.8,1.-abs(dot(normalize(vV),normalize(vNv))))))
#endif
#else
      #define SHADE(c) (c)
      #define SHA(a) (a)
#endif
#if defined(LITE) || defined(NONOISE)
      // VR depth layers, and the top surface at the lightest quality step: no billow noise. On a Quest 2 every 3D-texture read
      // per pixel costs several milliseconds a frame (benchmark, 20 Dec 2026)
      float fbm(vec3 p,float fw){return .5;}
#elif defined(XR1)
      uniform sampler3D uNoise1;            // VR: the three octaves pre-summed in one mip-mapped texture, one read instead of three
      float fbm(vec3 p,float fw){return texture(uNoise1,p).r;}
#else
      float fbm(vec3 p,float fw){           // 3 octaves of tileable noise; octaves finer than a pixel fade to their mean
        float n=0.,amp=.6;
#ifndef OCT
#define OCT 3
#endif
        for(int i=0;i<OCT;i++){n+=amp*(1.-smoothstep(.35,.8,fw))*(texture(uNoise,p).r-.5);p*=2.07;fw*=2.07;amp*=.5;}
        return clamp(.5+n*2.2,0.,1.);}
#endif
      void main(){
#ifdef LITE
        float vE=smoothstep(.2,.8,1.-abs(dot(normalize(vV),normalize(vNv)))); if(vE<.02) discard;
#endif
        float a=WT(uAlpha,uAlpha2,vUv).r; if(a<.01) discard;
        float hn=clamp(CH(vUv)*20./12.,0.,1.);                       // 0..1 over 0..12 km
        float cs=dot(vN,uSun), day=smoothstep(-.12,.10,cs);
        vec3 fn=normalize(vS);
        vec3 cn=vec3(.50,.58,.70)*(.55+.45*hn)*mix(1.,.85+.3*(1.-dot(fn,vN)),.5);   // night side
        if(uSoftOn<.5){                                               // as measured: plain relief shading
          float relief=clamp(1.+1.6*(dot(fn,uSun)-cs),.55,1.25);     // slopes facing the sun brighter
          vec3 cd=vec3(.96,.97,1.)*(.82+.18*hn)*mix(1.,relief,smoothstep(.0,.2,cs));
          gl_FragColor=vec4(SHADE(mix(cn,cd,day)),SHA(a)); return;
        }
        // billows: noise fixed to the Earth (~30 km and finer) feathers the edges and bumps the tops
        vec3 np=vN*26.; float fw=length(fwidth(np))*8.;
#ifdef ANIM
        vec2 dd=FL(vUv); float n=mix(fbm(SPH(vUv-uF*dd)*26.,fw),fbm(SPH(vUv+(1.-uF)*dd)*26.,fw),uF);   // detail moves with the clouds
#else
        float n=fbm(np,fw);
#endif
        a=clamp(a*(1.+(n-.5)*1.7*(1.-a)),0.,1.); if(a<.01) discard;
#ifndef LITE
        float hb=(n-.5)*max(uExag,2.)*3e-5;
        vec3 dpx=dFdx(vN),dpy=dFdy(vN); float dhx=dFdx(hb),dhy=dFdy(hb);
        vec3 r1=cross(dpy,fn),r2=cross(fn,dpx); float det=dot(dpx,r1);
        if(abs(det)>1e-14) fn=normalize(abs(det)*fn-sign(det)*(dhx*r1+dhy*r2));
#endif
        // light: soft wrap-around sun, baked shadow from taller cloud and darker folds (both scale with Height x),
        // warm light near the terminator, sky fill, and a silver lining when looking toward the sun
        vec3 L=WT(uLight,uLight2,vUv).rgb; float hor=L.g*L.g*.3, cav=L.b*L.b*6.;
        float tanEl=cs/max(sqrt(1.-cs*cs),1e-3);
        float lit=smoothstep(-.06,.06,tanEl-uExag*hor);
        float ao=clamp(1.-.018*uExag*cav,.75,1.);
        float wrap=clamp((dot(fn,uSun)+.5)/1.5,0.,1.);
        vec3 sunC=mix(vec3(1.,.70,.48),vec3(1.,.985,.96),smoothstep(.02,.28,cs));
        vec3 cd=(sunC*(.14+.74*wrap*lit)+vec3(.55,.63,.78)*.2)*ao*(.9+.1*hn);
#ifndef LITE
        float mu=dot(normalize(vV),normalize(vSv));
        cd+=sunC*(.64/pow(1.36-1.2*mu,1.5))*.08*(1.-.7*a)*lit*smoothstep(0.,.12,cs);
#endif
        gl_FragColor=vec4(SHADE(mix(cn,cd,day)),SHA(a));
      }` }));
  clouds.renderOrder = 1; world.add(clouds);
  // cloud depth: the same shaders with SHELL defined, one mesh per layer, drawn bottom-up before the top surface
  // VR: the top surface reads its billows from one pre-summed texture (XR1); at the last automatic-quality step, none at all (NONOISE)
  const variant = def => { const m = clouds.material.clone(); m.uniforms = U; m.fragmentShader = `#define ${def}\n` + clouds.material.fragmentShader; return m; };
  cloudsFull = clouds.material; cloudsXR = variant('XR1'); cloudsLite = variant('NONOISE');
  // in VR the layers use a lighter version of the shader (LITE): one noise octave, no bump or silver lining
  const shellMat = lite => new THREE.ShaderMaterial({ uniforms: { ...U, uS: { value: 0 } }, transparent: true, depthWrite: false,
    vertexShader: '#define SHELL\n' + clouds.material.vertexShader,
    fragmentShader: (lite ? '#define SHELL\n#define LITE\n' : '#define SHELL\n') + clouds.material.fragmentShader });
  for (let i = 0; i < 4; i++) {
    const m = new THREE.Mesh(cloudGeo, shellMat(false)); m.userData.full = m.material; if (i < 2) m.userData.lite = shellMat(true);
    m.visible = false; m.renderOrder = .5 + i * .1; world.add(m); shells.push(m);
  }
  // stylized page (--stylized): no relief at all. The clouds are two smooth see-through spheres over a plain textured Earth,
  // drawn at 2 km and 10 km (times Height x): low and middle cloud, and high cloud (tops above ~6.5 km: cirrus, storm tops),
  // split by the measured cloud-top height. Each piece of cloud is drawn once, on the sphere its top belongs to.
  // Per pixel: three 2D texture reads and no 3D-texture read; per vertex: nothing but the projection.
  if (CFG.stylized) {
    const geo = new THREE.SphereGeometry(1, 96, 48);
    sty = [0, 1].map(hi => {
      const m = new THREE.Mesh(geo, new THREE.ShaderMaterial({ uniforms: { ...U, uHi: { value: hi } }, transparent: true, depthWrite: false,
        vertexShader: `uniform float uExag,uHi;varying vec2 vUv;varying vec3 vN;
          void main(){vUv=uv;vN=normalize(position);gl_Position=projectionMatrix*modelViewMatrix*vec4(vN*(1.+mix(2.,10.,uHi)/6371.*max(uExag,1.)),1.);}`,
        fragmentShader: `${ANI}uniform sampler2D uAlpha,uHeight;uniform vec3 uSun;uniform float uHi;varying vec2 vUv;varying vec3 vN;
          void main(){
            float a=WT(uAlpha,uAlpha2,vUv).r; if(a<.01) discard;
            float km=WT(uHeight,uHeight2,vUv).r*${(CFG.zmax / 1000).toFixed(1)};
            float hi=smoothstep(6.2,6.8,km);                       // every bit of cloud is on one sphere only
            a*=uHi>.5?hi*.92:1.-hi; if(a<.01) discard;
            float cs=dot(vN,uSun), day=smoothstep(-.12,.10,cs);
            // the only shading: taller cloud a little brighter, and slopes facing the sun brighter than those facing away
            // (one more read of the height map, a step toward the sun), so solid cloud keeps its structure
            vec3 e=normalize(vec3(-vN.z,0.,vN.x)+1e-5), nn=cross(vN,e); float cl=max(sqrt(1.-vN.y*vN.y),.2);
            float km2=WT(uHeight,uHeight2,vUv+vec2(dot(uSun,e)/(6.2832*cl),dot(uSun,nn)/3.1416)*.004).r*${(CFG.zmax / 1000).toFixed(1)};
            float relief=clamp(1.+.1*(km-km2),.7,1.1)*mix(.86,1.,uHi>.5?smoothstep(6.,15.,km):smoothstep(0.,6.5,km));
            vec3 sunC=mix(vec3(1.,.72,.5),vec3(1.),smoothstep(.02,.28,cs));
            vec3 cd=sunC*(uHi>.5?vec3(.97,.98,1.):vec3(.93,.94,.96))*(.82+.18*smoothstep(0.,.5,cs))*relief, cn=(uHi>.5?vec3(.42,.5,.62):vec3(.34,.4,.5))*mix(1.,relief,.5);
            gl_FragColor=vec4(mix(cn,cd,day),a);}` }));
      m.renderOrder = 1 + hi * .2; world.add(m); return m;
    });
    clouds.visible = false;
  }
} else {
  tex.colorSpace = THREE.SRGBColorSpace;
  world.add(new THREE.Mesh(earthGeo, new THREE.MeshBasicMaterial({ map: tex })));
}
function setMeshes() {          // finer Earth mesh only while terrain is shown; lighter meshes in VR
  if (!clouds) return;
  const ter = U.uTerr.value > 0;
  earthMesh.geometry = !ter ? earthGeo
    : inXR ? (earthGeoTX ||= new THREE.SphereGeometry(1, 384, 192)) : (earthGeoT ||= new THREE.SphereGeometry(1, 768, 384));
  clouds.geometry = inXR ? (cloudGeoXR ||= new THREE.SphereGeometry(1, 384, 192)) : cloudGeo;   // ~150k triangles, not ~1M
  const n = inXR ? xqLayers() : 4;                // cloud depth: 4 layers on a screen, up to 2 in VR (lighter meshes and shader)
  clouds.material = !inXR ? cloudsFull : xqLevel() >= 3 ? cloudsLite : cloudsXR;
  shells.forEach((m, i) => {
    m.material = inXR && m.userData.lite ? m.userData.lite : m.userData.full;
    m.visible = depthOn && i < n; m.material.uniforms.uS.value = (i + 1) / (n + 1);
    m.geometry = inXR ? (shellGeoXR ||= new THREE.SphereGeometry(1, 256, 128)) : (shellGeo ||= new THREE.SphereGeometry(1, 512, 256));
  });
  XQ.grace = 1.5;                                 // ignore the frame rate briefly: a shader may be compiling
}
// ground height (m) at lat/lon from the decoded DEM, bilinear
function demAt(lat, lon) {
  if (!demU16) return 0;
  const W = CFG.dem.w, H = CFG.dem.h, x = (lon + 180) / 360 * W - .5, y = Math.min(H - 1, Math.max(0, (lat + 90) / 180 * H - .5));
  const x0 = Math.floor(x), y0 = Math.floor(y), y1 = Math.min(H - 1, y0 + 1), fx = x - x0, fy = y - y0;
  const at = (i, j) => demU16[j * W + ((i % W) + W) % W];
  return (at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy) + (at(x0, y1) * (1 - fx) + at(x0 + 1, y1) * fx) * fy;
}
const gc = document.createElement('canvas'); gc.width = 2048; gc.height = 1024; { const g = gc.getContext('2d');
  g.strokeStyle = 'rgba(255,210,90,.55)'; g.lineWidth = 1.5;
  for (let x = 0; x <= 2048; x += 2048 / 24) { g.beginPath(); g.moveTo(x, 0); g.lineTo(x, 1024); g.stroke(); }
  for (let y = 0; y <= 1024; y += 1024 / 12) { g.beginPath(); g.moveTo(0, y); g.lineTo(2048, y); g.stroke(); } }
const grid = new THREE.Mesh(new THREE.SphereGeometry(1.001, 128, 64), new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(gc), transparent: true, depthWrite: false }));
grid.visible = false; world.add(grid);
world.add(new THREE.Mesh(new THREE.SphereGeometry(1.025, 96, 48), new THREE.ShaderMaterial({
  side: THREE.BackSide, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false,
  vertexShader: 'varying vec3 n,v;void main(){n=normalize(normalMatrix*normal);vec4 m=modelViewMatrix*vec4(position,1.);v=normalize(-m.xyz);gl_Position=projectionMatrix*m;}',
  fragmentShader: 'varying vec3 n,v;void main(){float k=pow(1.-abs(dot(n,v)),3.);gl_FragColor=vec4(.35,.6,1.,1.)*k*1.3;}' })));
{ const gg = new THREE.BufferGeometry(), p = new Float32Array(6000);
  for (let i = 0; i < 2000; i++) { const v = new THREE.Vector3().randomDirection().multiplyScalar(80 + Math.random() * 40); p.set([v.x, v.y, v.z], i * 3); }
  gg.setAttribute('position', new THREE.BufferAttribute(p, 3)); sc.add(new THREE.Points(gg, new THREE.PointsMaterial({ size: .12, color: 0x56657a }))); }

// ---------------- Star map (celestial sphere, Earth-fixed for the given instant)
const when = CFG.iso ? new Date(CFG.iso) : new Date();
const n = (when - Date.UTC(2000, 0, 1, 12)) / 864e5;
const GMST = ((280.46061837 + 360.98564736629 * n) % 360 + 360) % 360;      // degrees
const S = (ra, dec, rr = R) => P(dec, ra - GMST, rr);                       // RA/Dec -> Earth-fixed
const sky = new THREE.Group(), cons = new THREE.Group(); sky.add(cons); world.add(sky);
let starPos = null, starMat = null;

// faint translucent shell
sky.add(new THREE.Mesh(new THREE.SphereGeometry(R, 96, 48), new THREE.MeshBasicMaterial({ color: 0x2a4f8a, transparent: true, opacity: .07, depthWrite: false })));
// facing fade: near side of the shell bright, far side dim
const FADE = 'vec3 nn=normalize(normalMatrix*position);float f=dot(nn,normalize(-mv.xyz));vA=mix(.30,1.,smoothstep(-.15,.35,f));';
function bv2rgb(bv) {      // rough B-V -> colour
  bv = Math.max(-.4, Math.min(2, bv));
  const t = 4600 * (1 / (.92 * bv + 1.7) + 1 / (.92 * bv + .62));
  const c = new THREE.Color(); const k = (t - 1000) / 9000;
  c.setRGB(Math.min(1, 1.15 - .25 * k), Math.min(1, .78 + .18 * Math.min(1, k * 1.4)), Math.min(1, .45 + .75 * k)); return c;
}
{
  const N = SKY.stars.length, pos = new Float32Array(N * 3), col = new Float32Array(N * 3), siz = new Float32Array(N);
  SKY.stars.forEach(([ra, dec, mag, bv], i) => {   // [ra, dec, mag, B-V, name, designation]
    const v = S(ra, dec); pos.set([v.x, v.y, v.z], i * 3);
    const c = bv2rgb(bv); col.set([c.r, c.g, c.b], i * 3);
    siz[i] = Math.max(1.8, 11 * Math.pow(10, -0.4 * mag * 0.55));
  });
  starPos = pos;
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(pos, 3)); g.setAttribute('color', new THREE.BufferAttribute(col, 3)); g.setAttribute('size', new THREE.BufferAttribute(siz, 1));
  sky.add(new THREE.Points(g, starMat = new THREE.ShaderMaterial({
    uniforms: { uPx: { value: r.getPixelRatio() }, uK: { value: 1 } }, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
    vertexShader: `attribute float size;attribute vec3 color;varying vec3 vC;varying float vA;uniform float uPx,uK;
      void main(){vec4 mv=modelViewMatrix*vec4(position,1.);${FADE}vC=color;gl_PointSize=size*uPx*(4.0*uK/-mv.z);gl_Position=projectionMatrix*mv;}`,
    fragmentShader: `varying vec3 vC;varying float vA;void main(){float d=length(gl_PointCoord-.5);if(d>.5)discard;
      float a=smoothstep(.5,.0,d);gl_FragColor=vec4(vC*(.8+1.*a),min(1.,a*1.25)*vA);}`
  })));
}
// constellation figures: each segment subdivided along the great circle so it hugs the shell
{
  const pts = [];
  for (const fig of SKY.lines) for (const seg of fig) for (let i = 1; i < seg.length; i++) {
    const a = S(...seg[i - 1], 1), b = S(...seg[i], 1), steps = 8;
    let prev = a.clone().multiplyScalar(R);
    for (let k = 1; k <= steps; k++) {
      const q = new THREE.Vector3().lerpVectors(a, b, k / steps).normalize().multiplyScalar(R);
      pts.push(prev.x, prev.y, prev.z, q.x, q.y, q.z); prev = q;
    }
  }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pts, 3));
  cons.add(new THREE.LineSegments(g, new THREE.ShaderMaterial({ transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
    vertexShader: `varying float vA;void main(){vec4 mv=modelViewMatrix*vec4(position,1.);${FADE}gl_Position=projectionMatrix*mv;}`,
    fragmentShader: `varying float vA;void main(){gl_FragColor=vec4(.45,.68,1.,.5*vA);}` })));
}
// text sprites (constellation names, bright stars, city)
const labels = [];
function label(text, pos, { size = .055, color = '#9cc3ff', group = sky, fade = true, bold = false, anchor = null } = {}) {
  const cv = document.createElement('canvas'), g = cv.getContext('2d'), fs = 48, font = `${bold ? 700 : 500} ${fs}px system-ui,sans-serif`;
  g.font = font; const w = Math.ceil(g.measureText(text).width) + 16; cv.width = w; cv.height = fs + 16;
  g.font = font; g.fillStyle = color; g.textBaseline = 'middle'; g.shadowColor = '#000'; g.shadowBlur = 8; g.fillText(text, 8, cv.height / 2);
  const t = new THREE.CanvasTexture(cv); t.colorSpace = THREE.SRGBColorSpace;
  const sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: t, transparent: true, depthWrite: false }));
  sp.scale.set(size * w / cv.height, size, 1); sp.position.copy(pos); if (anchor) sp.center.set(...anchor); group.add(sp); if (fade) labels.push(sp); return sp;
}
for (const [ra, dec, name, rank] of SKY.cons) if (rank <= 2) label(name.toUpperCase(), S(ra, dec, R * 1.002), { size: .05, color: '#7fa7e0', group: cons });
for (const [ra, dec, name] of SKY.names) label(name, S(ra, dec, R * 1.002).add(new THREE.Vector3(0, -.035, 0)), { size: .048, color: '#f2f5ff' });

// ---------------- City pin + zenith line
const pinG = new THREE.Group(); world.add(pinG);
// the zenith marks belong to the star map (hidden with it) but stay above the city while the map turns in animations
const zen = new THREE.Group(); sky.add(zen);
{
  const up = P(CFG.lat, CFG.lon, 1).normalize(), h = .07;
  const body = new THREE.Group();
  const cone = new THREE.Mesh(new THREE.ConeGeometry(.012, h, 24), new THREE.MeshBasicMaterial({ color: 0xd8dde6 }));
  cone.rotation.x = Math.PI; cone.position.y = h / 2;               // apex on the surface
  const head = new THREE.Mesh(new THREE.SphereGeometry(.02, 24, 16), new THREE.MeshBasicMaterial({ color: 0xff3b30 }));
  head.position.y = h + .012;
  body.add(cone, head); body.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), up); body.position.copy(up);
  pinG.add(body);
  label(CFG.label, up.clone().multiplyScalar(1 + h + .03), { size: .07, color: '#ffffff', group: pinG, fade: false, bold: true, anchor: [1.3, .5] });
  // zenith line from the pin to the star map, and a ring where it meets the sky
  const zl = new THREE.Line(new THREE.BufferGeometry().setFromPoints([up.clone().multiplyScalar(1 + h + .03), up.clone().multiplyScalar(R)]),
    new THREE.LineDashedMaterial({ color: 0xff6b5e, dashSize: .03, gapSize: .02, transparent: true, opacity: .85 }));
  zl.computeLineDistances(); zen.add(zl);
  const ring = new THREE.Mesh(new THREE.RingGeometry(.035, .045, 48), new THREE.MeshBasicMaterial({ color: 0xff6b5e, side: THREE.DoubleSide, transparent: true, opacity: .9, depthWrite: false }));
  ring.position.copy(up.clone().multiplyScalar(R)); ring.lookAt(0, 0, 0); zen.add(ring);
  label('zenith', up.clone().multiplyScalar(R * 1.002), { size: .045, color: '#ff8a80', anchor: [-.35, .5], group: zen });
}

pinG.traverse(o => o.renderOrder = 5); sky.traverse(o => o.renderOrder = 3);

// ---------------- UI
if (CFG.layers) {
  $('cl').hidden = false; $('oExag').value = CFG.exag; $('exv').textContent = CFG.exag;
  // one Height × value exaggerates both the cloud tops and the terrain, so clouds and mountains stay in proportion
  const csync = () => {
    const on = $('oCld').checked, d3 = $('o3d').checked, e = +$('oExag').value, ter = $('oTer').checked && !!demU16;
    clouds.visible = on; U.uClouds.value = on ? 1 : 0; U.uShadow.value = $('oShd').checked ? 1 : 0;
    U.uExag.value = d3 ? e : 0; U.uTerr.value = ter ? e : 0; $('exv').textContent = e;
    if (sty) { clouds.visible = false; U.uExag.value = e; sty[0].visible = on && $('oLo').checked; sty[1].visible = on && $('oHi').checked; }
    const soft = CFG.soft && $('oSoft').checked; U.uSoftOn.value = soft ? 1 : 0;
    $('o3d').disabled = $('oShd').disabled = $('oSoft').disabled = $('oHi').disabled = $('oLo').disabled = !on; $('oExag').disabled = sty ? !on : !((on && d3) || ter);
    const wasDepth = depthOn; $('oStack').disabled = !on || !d3; depthOn = on && d3 && $('oStack').checked && !sty;
    if (depthOn && !wasDepth) XQ.level = 0;            // switched on by hand: start again from full depth
    if (!depthOn && XQ.level < 2) XQ.level = 2;
    pinG.position.copy(P(CFG.lat, CFG.lon, ter ? demAt(CFG.lat, CFG.lon) / 6371000 * e : 0));   // pin stands on the ground
    setMeshes();
    const what = [on && d3 && 'cloud heights', ter && 'terrain'].filter(Boolean).join(' and ');
    $('exnote').textContent = (what ? `${what[0].toUpperCase() + what.slice(1)} exaggerated ×${e}. ` : '')
      + (on && soft ? 'Cloud shapes softened and textured for display. ' : '') + (depthOn ? 'Cloud bases estimated. ' : '');
    if (sty) $('exnote').textContent = on ? `Stylized: clouds are flat sheets on two levels (2 km and 10 km, drawn ×${e} higher), not at their measured heights.` : '';
    if (inXR) drawPanel();
  };
  if (!CFG.soft) $('oSoft').closest('label').hidden = true;
  if (sty) { for (const id of ['o3d', 'oSoft', 'oStack', 'oTer']) $(id).closest('label').hidden = true; for (const id of ['oHi', 'oLo']) $(id).closest('label').hidden = false; }
  $('oStack').checked = !!CFG.depthOn;
  ['oCld', 'o3d', 'oShd', 'oExag', 'oTer', 'oSoft', 'oStack', 'oHi', 'oLo'].forEach(id => $(id).addEventListener('input', csync)); csync();
  // terrain: uint16 metres, zlib-compressed, base64 in the page; decoded once into a half-float texture
  if (!CFG.dem) $('oTer').closest('label').hidden = true;
  else (async () => {
    const s = atob($('dem').textContent.trim()), b = new Uint8Array(s.length);
    for (let i = 0; i < s.length; i++) b[i] = s.charCodeAt(i);
    demU16 = new Uint16Array(await new Response(new Blob([b]).stream().pipeThrough(new DecompressionStream('deflate'))).arrayBuffer());
    // height and its slopes per unit of texture coordinate (central differences: wrap east-west, clamp at the poles),
    // baked once so the Earth's vertex shader reads one texel instead of five
    const W = CFG.dem.w, H = CFG.dem.h, k = 1 / CFG.dem.max, hf = new Uint16Array(W * H * 4), h16 = THREE.DataUtils.toHalfFloat;
    const at = (i, j) => demU16[j * W + ((i + W) % W)] * k;
    for (let j = 0; j < H; j++) for (let i = 0; i < W; i++) {
      const o = (j * W + i) * 4, jm = Math.max(0, j - 1), jp = Math.min(H - 1, j + 1);
      hf[o] = h16(at(i, j)); hf[o + 1] = h16((at(i + 1, j) - at(i - 1, j)) * W / 2); hf[o + 2] = h16((at(i, jp) - at(i, jm)) * H / 2); hf[o + 3] = 0;
    }
    const t = new THREE.DataTexture(hf, W, H, THREE.RGBAFormat, THREE.HalfFloatType);
    t.wrapS = THREE.RepeatWrapping; t.minFilter = t.magFilter = THREE.LinearFilter; t.generateMipmaps = false; t.needsUpdate = true;
    U.uDem.value = t; $('oTer').disabled = false; $('oTer').checked = !!CFG.terrainOn; csync();
  })().catch(e => { console.warn('terrain data could not be decoded', e); $('oTer').closest('label').hidden = true; });
}
const sync = () => { document.body.classList.toggle('explore', $('oExp').checked && $('oStars').checked); sky.visible = $('oStars').checked; cons.visible = $('oCons').checked; pinG.visible = $('oPin').checked; grid.visible = $('oGrid').checked;
  $('oCons').disabled = $('oExp').disabled = !$('oStars').checked; if (!$('oExp').checked || !$('oStars').checked) hideTip(); };
// ---- explore stars. Mouse: hover a star for its name (one tooltip).
// Touch: tap a star to label it for ~2 s, then it fades; tap others to show several at once.
const tip = $('tip');
const ring = new THREE.Mesh(new THREE.RingGeometry(.022, .028, 40), new THREE.MeshBasicMaterial({ color: 0xffd36b, side: THREE.DoubleSide, transparent: true, depthWrite: false }));
ring.visible = false; ring.renderOrder = 6; sc.add(ring);
function hideTip() { tip.hidden = true; ring.visible = false; }
let px = -1, py = -1, pending = false, dragging = false, tapStart = null;
const cv = r.domElement;
const pv = new THREE.Vector3(), sv = new THREE.Vector3();
const exploring = () => $('oExp').checked && sky.visible && starPos;

function behindEarth(p, C = cam.position) {   // does the segment C -> p meet the unit sphere?
  const dx = p.x - C.x, dy = p.y - C.y, dz = p.z - C.z;
  const a = dx * dx + dy * dy + dz * dz, b = 2 * (C.x * dx + C.y * dy + C.z * dz), disc = b * b - 4 * a * (C.lengthSq() - 1);
  if (disc <= 0) return false;
  const t = (-b - Math.sqrt(disc)) / (2 * a); return t > 0 && t < 1;
}
function starLocal(i, out) { return out.set(starPos[3 * i], starPos[3 * i + 1], starPos[3 * i + 2]); }   // in the star map
function starPoint(i, out) { return starLocal(i, out).applyQuaternion(sky.quaternion); }                  // Earth-fixed
function starScene(i, out) { return starPoint(i, out).applyQuaternion(world.quaternion); }                 // on a screen (the Earth may be turned)
function toScreen(p) {             // -> [x, y] in CSS px, or null if behind the camera
  sv.copy(p).project(cam); if (sv.z > 1) return null;
  return [(sv.x + 1) / 2 * innerWidth, (1 - sv.y) / 2 * innerHeight];
}
function findStar(x, y, radius) {  // index of the best visible star near (x, y), or -1
  let best = -1, bestScore = 1e9;
  for (let i = 0, n = SKY.stars.length; i < n; i++) {
    const q = toScreen(starScene(i, pv)); if (!q) continue;
    const d = Math.hypot(q[0] - x, q[1] - y); if (d > radius || behindEarth(pv)) continue;
    const far = pv.dot(cam.position) < 0 ? 6 : 0;               // far side of the shell: only if nothing nearer
    const score = d - (6 - SKY.stars[i][2]) * 1.6 + far;        // brighter stars win ties
    if (score < bestScore) { bestScore = score; best = i; }
  }
  return best;
}
function fillLabel(el, i) {
  const [ra, dec, mag, bv, name, des] = SKY.stars[i];
  el.textContent = '';
  const b = document.createElement('b'); b.textContent = name || des || 'star'; el.append(b);
  if (name && des) { el.append(document.createElement('br')); el.append(des); }
  el.append(document.createElement('br'));
  const m = document.createElement('span'); m.textContent = `magnitude ${mag.toFixed(2).replace('-', '−')}`; el.append(m);
}
function placeLabel(el, x, y) {
  el.style.left = x + 'px'; el.style.top = y + 'px';
  el.style.transform = x > innerWidth - 230 ? 'translate(calc(-100% - 14px),-50%)' : 'translate(14px,-50%)';
}

// mouse: hover tooltip (unchanged behaviour)
function pickStar() {
  pending = false;
  if (!exploring() || dragging) return hideTip();
  const best = findStar(px, py, 16);
  if (best < 0) return hideTip();
  fillLabel(tip, best); placeLabel(tip, px, py); tip.hidden = false;
  ring.position.copy(starScene(best, pv)); ring.lookAt(cam.position); ring.visible = true;
}

// touch: timed labels that stay on their stars, several at once
const TAP_HOLD = 2000, TAP_FADE = 600, tapLabels = [];   // ms the label stays, then fades
function tapStar(x, y) {
  if (!exploring()) return;
  const i = findStar(x, y, 26);                                   // fingers are less precise than a mouse
  if (i < 0) return;
  let L = tapLabels.find(l => l.i === i);
  if (!L) {
    const el = document.createElement('div'); el.className = 'tlab'; fillLabel(el, i); document.body.append(el);
    const rg = new THREE.Mesh(ring.geometry, ring.material.clone()); rg.renderOrder = 6; sc.add(rg);
    L = { i, el, rg }; tapLabels.push(L);
  }
  L.t = performance.now();                                        // re-tap restarts the 2 s
}
function updateTapLabels() {
  const now = performance.now();
  for (let k = tapLabels.length - 1; k >= 0; k--) {
    const L = tapLabels[k], age = now - L.t;
    if (age > TAP_HOLD + TAP_FADE || !exploring()) {
      L.el.remove(); sc.remove(L.rg); L.rg.material.dispose(); tapLabels.splice(k, 1); continue;
    }
    const a = age < TAP_HOLD ? 1 : 1 - (age - TAP_HOLD) / TAP_FADE;
    starScene(L.i, pv); L.rg.position.copy(pv); L.rg.lookAt(cam.position); L.rg.material.opacity = a;
    const q = toScreen(pv), hidden = !q || behindEarth(pv);
    L.el.style.opacity = hidden ? 0 : a;
    if (q) placeLabel(L.el, q[0], q[1]);
  }
}

cv.addEventListener('pointerdown', e => {
  dragging = false;
  if (e.pointerType !== 'mouse') tapStart = { x: e.clientX, y: e.clientY, t: performance.now() };
});
cv.addEventListener('pointermove', e => {
  if (e.pointerType !== 'mouse') return;                          // touch never drives the hover tooltip
  if (e.buttons) { dragging = true; hideTip(); return; }
  px = e.clientX; py = e.clientY; pending = true;
});
cv.addEventListener('pointerup', e => {
  dragging = false;
  if (e.pointerType !== 'mouse' && tapStart) {                    // a quick tap, not a drag to rotate
    if (Math.hypot(e.clientX - tapStart.x, e.clientY - tapStart.y) < 10 && performance.now() - tapStart.t < 500) tapStar(e.clientX, e.clientY);
    tapStart = null;
  }
});
cv.addEventListener('pointerleave', e => { if (e.pointerType === 'mouse') hideTip(); });

$('oStars').checked = CFG.starsOn;
$('oExp').checked = matchMedia('(max-width:600px)').matches;   // phones: Explore stars on by default (tap a star)
['oStars', 'oCons', 'oExp', 'oPin', 'oGrid'].forEach(id => $(id).onchange = sync); sync();
// ---- Layers button: collapse/expand the options panel (collapsed by default on phones; choice remembered)
{
  const lay = $('lay'), opts = $('opts'), KEY = 'globe.layersOpen';
  let open = !matchMedia('(max-width:600px)').matches;
  try { const v = localStorage.getItem(KEY); if (v !== null) open = v === '1'; } catch (e) {}
  const show = o => { opts.hidden = !o; lay.setAttribute('aria-expanded', String(o)); lay.textContent = o ? 'Layers ▴' : 'Layers ▾'; };
  show(open);
  lay.onclick = () => { open = opts.hidden; show(open); try { localStorage.setItem(KEY, open ? '1' : '0'); } catch (e) {} };
}
const sp = $('spin'); sp.onclick = () => { ctl.autoRotate = !ctl.autoRotate; sp.textContent = ctl.autoRotate ? 'Pause' : 'Spin'; };
$('go').textContent = 'Go to ' + CFG.label;
$('go').onclick = () => { centreOnCity(); ctl.autoRotate = false; sp.textContent = 'Spin'; };

const rs = () => { r.setSize(innerWidth, innerHeight, false); cam.aspect = innerWidth / innerHeight; cam.updateProjectionMatrix(); if (!SAT.riding) ctl.maxDistance = zoomMax(); };
addEventListener('resize', rs); rs(); centreOnCity();
// ---------------- timeline. Animations (pages made with --animate): plays the satellite times in a loop.
// Still pages with cloud layers: the next 48 hours from the picture's moment, at 1x-48x real time. The Earth turns (seen
// from space, the stars hold still and the Earth spins under them), the sun moves (day, night and city lights follow it)
// and the satellites fly their orbits. The clouds stay as photographed: there are no later pictures of them.
const TL48 = !!(CFG.time48 && CFG.daynight && U && !ANIM);
// the 48-hour playback starts playing at 48x on a screen (?play=0 in the address: paused) and runs at 1x in VR
const AN = { playing: !TL48 || new URLSearchParams(location.search).get('play') !== '0', ms: 0, hold: 0, spd: TL48 ? 48 : 1, pageSpd: 48, t0: 0, t1: 0, rate: 0, cap: '', th: 0 };
// subsolar point (degrees) by the usual low-precision formulas; used for its change from the picture's moment
function subsolar(ms) {
  const d = (ms - Date.UTC(2000, 0, 1, 12)) / 864e5, g = (357.529 + .98560028 * d) * D, q = 280.459 + .98564736 * d;
  const L = (q + 1.915 * Math.sin(g) + .02 * Math.sin(2 * g)) * D, e = (23.439 - 3.6e-7 * d) * D;
  const ra = Math.atan2(Math.cos(e) * Math.sin(L), Math.cos(L)) / D, dec = Math.asin(Math.sin(e) * Math.sin(L)) / D;
  return [dec, ra - (280.46061837 + 360.98564736629 * d)];
}
function timeSet(ms) {                                   // still page: show the moment ms
  const T0 = when.getTime(), s0 = subsolar(T0), s1 = subsolar(ms);
  U.uSun.value.copy(P(CFG.sun[0] + s1[0] - s0[0], CFG.sun[1] + s1[1] - s0[1], 1)).normalize();
  U.uDyn.value = ms === T0 ? 0 : 1;
  const th = (ms - T0) / 864e5 * 360.98564736629 * D;    // sidereal turn since the picture
  sky.rotation.y = -th; zen.rotation.y = th;             // the sky keeps still; the zenith line stays on the city
  world.rotation.y += th - AN.th; AN.th = th;            // the Earth turns (added, so VR turning and spin still work)
}
if (ANIM || TL48) {
  let fT = null;
  if (ANIM) {
    fT = CFG.frames.map(f => Date.parse(f.iso)); AN.t0 = AN.ms = fT[0]; AN.t1 = fT[fT.length - 1];
    const gaps = fT.slice(1).map((t, i) => t - fT[i]).sort((a, b) => a - b);
    AN.rate = gaps[gaps.length >> 1] / 1.5;              // a typical satellite step every 1.5 s at 1x
  } else {
    AN.t0 = AN.ms = when.getTime(); AN.t1 = AN.t0 + 48 * 3600e3; AN.rate = 1000;   // 1x: real time
    $('spd').innerHTML = [1, 2, 4, 8, 16, 32, 48].map(v => `<option value="${v}"${v === 48 ? ' selected' : ''}>${v}×</option>`).join('');
    $('spd').title = 'Speed, times real time (48× shows a day in half an hour)';
    $('tl').setAttribute('aria-label', 'Time, the 48 hours after the picture'); $('anim').classList.add('t48');
    $('anim').insertAdjacentHTML('afterbegin', '<span id="tname" title="Clouds stay as photographed; the Earth, sun, stars and satellites move">Next 48 h</span>');
  }
  const fmt = new Intl.DateTimeFormat('en-GB', { timeZone: CFG.tz || 'UTC', day: 'numeric', month: 'short', year: 'numeric',
    hour: 'numeric', minute: '2-digit', hour12: true, timeZoneName: 'short' });
  const parts = ms => Object.fromEntries(fmt.formatToParts(new Date(ms)).map(x => [x.type, x.value]));
  const clock = ms => { const q = parts(ms); return `${q.hour}:${q.minute} ${(q.dayPeriod || '').toUpperCase()}`; };
  AN.label = TL48 ? ms => { const m = Math.round((ms - AN.t0) / 6e4); return `+${Math.floor(m / 60)} h ${String(m % 60).padStart(2, '0')} m`; } : clock;
  const title = ms => { const q = parts(ms); return `${CFG.label} · ${q.day} ${q.month} ${q.year}, ${clock(ms)} ${q.timeZoneName}`; };
  const tl = $('tl'), lab = $('tlab'), play = $('play'), h1 = document.querySelector('#cap h1'), h1Built = h1.textContent;
  AN.show = () => {
    tl.value = Math.round((AN.ms - AN.t0) / (AN.t1 - AN.t0) * 1000);
    const c = TL48 && AN.ms === AN.t0 ? h1Built : title(AN.ms); if (c !== AN.cap) { AN.cap = c; h1.textContent = c; }
    lab.textContent = AN.label(AN.ms);
    play.textContent = AN.playing ? '❚❚' : '▶';
  };
  AN.set = ms => { AN.ms = Math.min(AN.t1, Math.max(AN.t0, ms)); if (ANIM) animSet(AN.ms); else timeSet(AN.ms); AN.show(); };
  AN.toggle = () => { AN.playing = !AN.playing; if (AN.playing && AN.ms >= AN.t1) AN.set(AN.t0); AN.hold = 0; AN.show(); if (panel.visible) drawPanel(); };
  AN.scrub = frac => { AN.playing = false; AN.hold = 0; AN.set(AN.t0 + frac * (AN.t1 - AN.t0)); };
  AN.speed = v => { AN.spd = v; $('spd').value = String(v); };
  AN.tick = dt => {                                      // animation: pause 1.2 s on the last frame, then start over; 48 h: stop at the end
    if (!AN.playing) return;
    if (AN.hold > 0) { if ((AN.hold -= dt) <= 0) AN.set(AN.t0); return; }
    let m = AN.ms + dt * AN.rate * AN.spd;
    if (m >= AN.t1) { m = AN.t1; if (ANIM) AN.hold = 1.2; else { AN.playing = false; if (panel.visible) drawPanel(); } }
    AN.set(m);
  };
  play.onclick = AN.toggle;
  tl.addEventListener('input', () => AN.scrub(tl.value / 1000));
  $('spd').onchange = e => { AN.spd = +e.target.value; if (panel.visible) drawPanel(); };
  addEventListener('keydown', e => {
    if (e.code === 'Space' && !/INPUT|SELECT|BUTTON|TEXTAREA/.test(document.activeElement.tagName)) { e.preventDefault(); AN.toggle(); }
  });
  $('anim').hidden = false; AN.set(AN.t0);
}

// ---------------- WebXR: immersive VR in Meta Quest Browser and in Safari on Apple Vision Pro
// Input comes straight from the XR session's select events, so the same code serves Quest controllers
// ('tracked-pointer') and Vision Pro look-and-pinch ('transient-pointer', which exists only during a pinch).
//   pinch / trigger + move: turn the globe   ·   two hands: resize   ·   quick pinch on a star: name it
//   panel below the globe: layers, spin, size, face city, exit   ·   Quest thumbstick: up/down size, left/right spin
r.xr.enabled = true; r.xr.setReferenceSpaceType('local');
const V = (x = 0, y = 0, z = 0) => new THREE.Vector3(x, y, z);
const XR = { session: null, placed: false, scale: .35, spin: false, drags: new Map(), pinch: null, picks: [], rays: new Map(), hands: new Map(), hover: null, satHov: new Map(), askHands: true, handRays: true };
const vrBtn = $('vr');
// The button is always shown: enabled as 'Enter VR' where immersive VR is available, otherwise greyed out with
// the reason (hover for details). Desktop browsers without a headset get 'VR: use a headset'.
const vrOff = (text, tip) => { vrBtn.disabled = true; vrBtn.textContent = text; vrBtn.title = tip; };
const vrHeadset = () => vrOff('VR: use a headset', 'Open this page in Meta Quest Browser or Safari on Apple Vision Pro to enter VR');
if (!window.isSecureContext) vrOff('VR needs https', 'Browsers allow VR only on https pages or on localhost');
else if (!navigator.xr) vrHeadset();
else {
  navigator.xr.isSessionSupported('immersive-vr').then(ok => {
    if (!ok) return vrHeadset();
    vrBtn.disabled = false; vrBtn.textContent = 'Enter VR'; vrBtn.title = '';
  }, vrHeadset);
  // Hand tracking is requested on every headset so the hands can be drawn (?hands=0 turns it off).
  // Pointing rays from the hands are drawn only where hands point to select (Quest). Safari on Vision Pro
  // selects where you look, so a hand ray there would point elsewhere; it offers no immersive-ar, which
  // tells the two apart before the first pinch (a gaze 'transient-pointer' input also switches rays off).
  if (new URLSearchParams(location.search).get('hands') === '0') XR.askHands = false;
  navigator.xr.isSessionSupported('immersive-ar').then(ar => { XR.handRays = ar; }, () => {});
}
vrBtn.onclick = () => {
  if (XR.session) return XR.session.end();
  navigator.xr.requestSession('immersive-vr', XR.askHands ? { optionalFeatures: ['hand-tracking'] } : {})
    .then(startXR, e => { console.warn(e); vrBtn.textContent = 'VR failed'; });
};

// in-world control panel (a canvas texture on a plane)
const TIMED = ANIM || TL48, PW = 1024, PH = TIMED ? 718 : 606, pcv = document.createElement('canvas'); pcv.width = PW; pcv.height = PH;
const ptex = new THREE.CanvasTexture(pcv); ptex.colorSpace = THREE.SRGBColorSpace;
const panel = new THREE.Mesh(new THREE.PlaneGeometry(.5, .5 * PH / PW), new THREE.MeshBasicMaterial({ map: ptex, alphaTest: .5 }));
panel.visible = false; sc.add(panel);
const flip = (id, ev) => { const el = $(id); el.checked = !el.checked; el.dispatchEvent(new Event(ev)); };
const noClouds = () => !CFG.layers || !$('oCld').checked;
const cell = (col, row) => ({ x: 24 + col * 250, y: 150 + row * 112, w: 226, h: 96 });
const cell5 = (col, row) => ({ x: 24 + col * 198, y: 150 + row * 112, w: 182, h: 96 });
const cell6 = (col, row) => ({ x: 24 + col * 164, y: 150 + row * 112, w: 152, h: 96 });
const BTN = [
  ['Clouds', () => $('oCld').checked, () => flip('oCld', 'input'), () => !CFG.layers, 0, 0, cell5],
  ['3D tops', () => $('o3d').checked, () => flip('o3d', 'input'), noClouds, 1, 0, cell5],
  ['Soft', () => CFG.soft && $('oSoft').checked, () => flip('oSoft', 'input'), () => noClouds() || !CFG.soft, 2, 0, cell5],
  ['Depth', () => depthOn, () => flip('oStack', 'input'), () => noClouds() || !$('o3d').checked, 3, 0, cell5],
  ['Shadows', () => $('oShd').checked, () => flip('oShd', 'input'), noClouds, 4, 0, cell5],
  ['Terrain', () => $('oTer').checked, () => flip('oTer', 'input'), () => !CFG.layers || $('oTer').disabled, 0, 1, cell5],
  ['Stars', () => $('oStars').checked, () => flip('oStars', 'change'), null, 1, 1, cell5],
  ['Constellations', () => $('oCons').checked, () => flip('oCons', 'change'), () => !$('oStars').checked, 2, 1, cell5],
  ['Lat/lon grid', () => $('oGrid').checked, () => flip('oGrid', 'change'), null, 3, 1, cell5],
  ['City pin', () => $('oPin').checked, () => flip('oPin', 'change'), null, 4, 1, cell5],
  ['Spin', () => XR.spin, () => { XR.spin = !XR.spin; }, null, 0, 3, cell6],
  ['Size −', null, () => SAT.riding ? SAT.setS(SAT.S / 1.25) : setScale(XR.scale / 1.25), null, 1, 3, cell6],     // riding: move away from / toward the satellite
  ['Size +', null, () => SAT.riding ? SAT.setS(SAT.S * 1.25) : setScale(XR.scale * 1.25), null, 2, 3, cell6],
  ['Face ' + CFG.label, () => !!SAT.riding, () => { if (SAT.riding) SAT.leave(); else XR.placed = false; }, null, 3, 3, cell6],
  ['FPS', () => $('oFps').checked, () => flip('oFps', 'change'), null, 4, 3, cell6],
  ['Benchmark', () => BENCH.run, () => runBench(), null, 5, 3, cell6],
].map(([text, on, act, dis, col, row, at]) => ({ text, on, act, dis, ...at(col, row) }));
BTN.find(b => b.text === 'Benchmark').label = () => BENCH.run ? 'Stop' : BENCH.shown ? 'Close' : 'Benchmark';
BTN.find(b => b.text.startsWith('Face ')).label = () => SAT.riding ? 'Leave' : 'Face ' + CFG.label;
if (CFG.sats && CFG.sats.length) {                 // Satellites button: the second row becomes six wide (the stylized page has a free cell in the first row)
  const sb = { text: 'Satellites', label: () => SAT.riding ? 'Info card' : 'Satellites', on: () => SAT.riding ? SAT.cardOn() : SAT.on,
    act: () => { if (!SAT.riding) flip('oSat', 'change'); else if (SAT.cardOn()) SAT.hideCard(); else SAT.showCard(SAT.riding); }, dis: null };
  if (CFG.stylized) Object.assign(sb, cell5(4, 0));
  else { ['Terrain', 'Stars', 'Constellations', 'Lat/lon grid', 'City pin'].forEach((t, i) => Object.assign(BTN.find(b => b.text === t), cell6(i, 1))); Object.assign(sb, cell6(5, 1)); }
  BTN.push(sb);
}
if (CFG.stylized) {                                // stylized page: High / Low cloud buttons replace 3D tops, Soft, Depth and Terrain
  const keep = BTN.filter(b => !['3D tops', 'Soft', 'Depth', 'Terrain'].includes(b.text)), at = (t, c, r) => Object.assign(keep.find(b => b.text === t), cell5(c, r));
  BTN.length = 0; BTN.push(...keep,
    { text: 'High clouds', on: () => $('oHi').checked, act: () => flip('oHi', 'input'), dis: noClouds, ...cell5(1, 0) },
    { text: 'Low clouds', on: () => $('oLo').checked, act: () => flip('oLo', 'input'), dis: noClouds, ...cell5(2, 0) });
  at('Shadows', 3, 0); at('Stars', 0, 1); at('Constellations', 1, 1); at('Lat/lon grid', 2, 1); at('City pin', 3, 1);
}
BTN.push({ text: 'Exit VR', act: () => XR.session && XR.session.end(), x: PW - 230, y: 22, w: 206, h: 72 });
BTN.push({ text: 'Leave satellite', red: true, hide: () => !SAT.riding, act: () => SAT.leave(), x: PW - 230 - 286, y: 22, w: 270, h: 72 });   // shown while you ride one
if (ANIM) BTN.push({ text: 'Play', label: () => AN.playing ? 'Pause' : 'Play', on: () => AN.playing, act: () => AN.toggle(), ...cell(0, 4) });
if (TL48) BTN.push({ text: 'Play', label: () => AN.playing ? 'Pause' : 'Play 48 h', on: () => AN.playing, act: () => AN.toggle(), x: 24, y: 598, w: 112, h: 96 },
  { text: 'Speed', label: () => AN.spd + '×', act: () => { const v = [1, 2, 4, 8, 16, 32, 48]; AN.speed(v[(v.indexOf(AN.spd) + 1) % v.length]); }, x: 148, y: 598, w: 104, h: 96 });
// Height × slider (row 3): drag along the track with a pinch or trigger; drives the page's own slider
const SL = { x: 24, y: 374, w: PW - 48, h: 96, x0: 310, x1: PW - 60, min: 1, max: 60,
  dis: () => !CFG.layers || $('oExag').disabled, get: () => +$('oExag').value };
// time slider (row 4, animations only): drag to any moment; pauses playback
const TS = { x: 274, y: 598, w: PW - 298, h: 96, x0: 310, x1: PW - 60, dis: () => false };
function sliderTo(x, sl = SL) {
  const t = Math.min(1, Math.max(0, (x - sl.x0) / (sl.x1 - sl.x0)));
  if (sl === TS) { AN.scrub(t); drawTime(); return; }
  const v = Math.round(SL.min + t * (SL.max - SL.min));
  if (v !== SL.get()) { $('oExag').value = v; $('oExag').dispatchEvent(new Event('input')); drawPanel(); }
}
function drawPanel() {
  const g = pcv.getContext('2d'); g.clearRect(0, 0, PW, PH);
  g.fillStyle = '#08101e'; g.strokeStyle = '#2b4a72'; g.lineWidth = 4;
  g.beginPath(); g.roundRect(2, 2, PW - 4, PH - 4, 28); g.fill(); g.stroke();
  g.fillStyle = '#fff'; g.font = '600 38px system-ui,sans-serif'; g.textBaseline = 'middle';
  g.fillText(document.querySelector('#cap h1').textContent, 28, 58, PW - 290 - (SAT.riding ? 290 : 0));
  g.fillStyle = '#8fa6c0'; g.font = '24px system-ui,sans-serif';
  g.fillText(SAT.riding ? `Riding ${SAT.riding.c.name}  ·  pinch and move: go round it  ·  both hands or Size: move away  ·  Leave satellite: go back` : SAT.on ? 'Pinch or trigger and move: turn  ·  both hands: resize  ·  pinch a satellite: select, twice: go there'
    : 'Pinch or trigger and move: turn  ·  both hands: resize  ·  quick pinch on a star: its name', 28, 120, PW - 56);
  g.textAlign = 'center';
  for (const b of BTN) {
    if (b.hide && b.hide()) continue;
    const dis = b.dis && b.dis(), on = b.on && b.on(), hov = false;   // hover: drawn by hovMesh
    g.fillStyle = dis ? '#18222f' : b.red ? '#c62828' : on ? (hov ? '#4a8ec8' : '#2f6fa3') : (hov ? '#2a5a88' : '#163a5e');
    g.beginPath(); g.roundRect(b.x, b.y, b.w, b.h, 16); g.fill();
    if (on && !dis) { g.fillStyle = '#9fe0ff'; g.fillRect(b.x + 18, b.y + b.h - 14, b.w - 36, 5); }
    g.fillStyle = dis ? '#556070' : '#fff'; g.font = b.w < 160 ? '500 24px system-ui,sans-serif' : b.w < 200 ? '500 26px system-ui,sans-serif' : '500 30px system-ui,sans-serif';
    g.fillText(b.label ? b.label() : b.text, b.x + b.w / 2, b.y + b.h / 2 - 2, b.w - 16);
  }
  { // slider: value box, track, filled part, knob
    const dis = SL.dis(), v = SL.get(), t = (v - SL.min) / (SL.max - SL.min), hov = false, cy = SL.y + SL.h / 2;
    g.fillStyle = dis ? '#18222f' : '#163a5e'; g.beginPath(); g.roundRect(SL.x, SL.y, 260, SL.h, 16); g.fill();
    g.fillStyle = dis ? '#556070' : '#fff'; g.font = '500 30px system-ui,sans-serif';
    g.fillText('Height ×' + v, SL.x + 130, cy - 2, 240);
    g.lineCap = 'round'; g.lineWidth = 14;
    g.strokeStyle = '#1d3a5a'; g.beginPath(); g.moveTo(SL.x0, cy); g.lineTo(SL.x1, cy); g.stroke();
    const kx = SL.x0 + (SL.x1 - SL.x0) * t;
    g.strokeStyle = dis ? '#2a3442' : '#4fb3e8'; g.beginPath(); g.moveTo(SL.x0, cy); g.lineTo(kx, cy); g.stroke();
    g.fillStyle = dis ? '#556070' : hov ? '#ffffff' : '#cfe8ff'; g.beginPath(); g.arc(kx, cy, hov ? 30 : 26, 0, 6.2832); g.fill();
  }
  drawTime();
  g.textAlign = 'left'; ptex.needsUpdate = true;
}
// frame rate: a corner box on a screen; in VR a small readout just above the panel
const FPS = { on: false, n: 0, t0: 0, last: 0, fps: 0, ms: 0, gpu: null }, fcv = document.createElement('canvas'); fcv.width = 512; fcv.height = 128;
const ftex = new THREE.CanvasTexture(fcv); ftex.colorSpace = THREE.SRGBColorSpace;
const fpsMesh = new THREE.Mesh(new THREE.PlaneGeometry(.2, .05), new THREE.MeshBasicMaterial({ map: ftex, transparent: true, depthTest: false }));
fpsMesh.position.set(.25 - .1, .25 * PH / PW + .032, .001); fpsMesh.visible = false; fpsMesh.renderOrder = 20; panel.add(fpsMesh);   // drawn on top
// benchmark results: a card beside the panel (right), drawn once per step and on top
const bcv = document.createElement('canvas'); bcv.width = 512; bcv.height = 512;
const btex = new THREE.CanvasTexture(bcv); btex.colorSpace = THREE.SRGBColorSpace;
const benchMesh = new THREE.Mesh(new THREE.PlaneGeometry(.2, .2), new THREE.MeshBasicMaterial({ map: btex, transparent: true, depthTest: false }));
benchMesh.position.set(.25 + .012 + .1, .25 * PH / PW - .1, 0); benchMesh.visible = false; benchMesh.renderOrder = 20; panel.add(benchMesh);
const QS = new URLSearchParams(location.search);
const fpsTarget = () => XR.session ? (XR.session.frameRate || 72) : 60;
// GPU time per frame, if the browser offers timer queries (both eyes together in VR)
const gl = r.getContext(), TQ = gl.getExtension('EXT_disjoint_timer_query_webgl2'), GQ = { pend: [], sum: 0, n: 0 };
function gpuBegin() {
  if (!TQ || !(FPS.on || BENCH.run) || GQ.pend.length > 4) return null;
  const q = gl.createQuery(); gl.beginQuery(TQ.TIME_ELAPSED_EXT, q); return q;
}
function gpuEnd(q) {
  if (q) { gl.endQuery(TQ.TIME_ELAPSED_EXT); GQ.pend.push(q); }
  while (GQ.pend.length && gl.getQueryParameter(GQ.pend[0], gl.QUERY_RESULT_AVAILABLE)) {
    const q0 = GQ.pend.shift(), ns = gl.getQueryParameter(q0, gl.QUERY_RESULT); gl.deleteQuery(q0);
    if (!gl.getParameter(TQ.GPU_DISJOINT_EXT)) { GQ.sum += ns / 1e6; GQ.n++; BENCH.gpu(ns / 1e6); }
  }
}
function fpsSync() {
  FPS.on = $('oFps').checked; $('fps').hidden = !(FPS.on || BENCH.shown) || !!XR.session; fpsMesh.visible = FPS.on && !!XR.session;
  benchMesh.visible = BENCH.shown && !!XR.session; $('bench').textContent = BENCH.run ? 'Stop benchmark' : BENCH.shown ? 'Close results' : 'Run benchmark';
  if (FPS.on) showFps(); if (panel.visible) drawPanel();
}
const lvlText = () => !CFG.layers ? '' : CFG.stylized ? 'stylized' : !depthOn ? `depth off${xqLevel() >= 3 ? ' · light clouds' : ''}`
  : (xqLayers() ? `depth ${xqLayers()} layer${xqLayers() > 1 ? 's' : ''}` : 'depth paused') + (xqLevel() >= 3 ? ' · light clouds' : '');
function showFps() {
  const f = FPS.fps, q = f / fpsTarget(), col = !f ? '#cfe8ff' : q >= .95 ? '#7ee08a' : q >= .8 ? '#ffc35a' : '#ff6b6b';
  const txt = (f ? `${Math.round(f)} fps · ${FPS.ms.toFixed(1)} ms` : '… fps') + (FPS.gpu != null ? ` · GPU ${FPS.gpu.toFixed(1)}` : '');
  if (!XR.session) { if (!BENCH.shown) { const e = $('fps'); e.textContent = txt; e.style.color = col; } return; }
  const g = fcv.getContext('2d'); g.clearRect(0, 0, 512, 128);
  g.fillStyle = 'rgba(8,16,30,.85)'; g.beginPath(); g.roundRect(2, 2, 508, 124, 22); g.fill();
  g.textBaseline = 'middle'; g.textAlign = 'left';
  g.fillStyle = col; g.font = '600 38px ui-monospace,Menlo,monospace'; g.fillText(txt, 20, 42, 474);
  g.fillStyle = '#8fa6c0'; g.font = '26px system-ui,sans-serif';
  g.fillText(`${lvlText()}${CFG.layers ? (XQ.force == null ? ' (auto)' : '') + ' · ' : ''}${Math.round(fpsTarget())} Hz · res ${Math.round(XQ.res * 100)}%`, 20, 96, 474);
  ftex.needsUpdate = true;
}
function autoQuality(s) {
  if (!XR.session || !CFG.layers || XQ.force != null) return;
  const lo = depthOn ? 0 : 2;
  if (XQ.level < lo) { XQ.level = lo; setMeshes(); return; }
  if (XQ.grace > 0) { XQ.grace -= s; XQ.low = XQ.good = 0; return; }
  const tgt = fpsTarget(), now = performance.now() / 1000;
  if (FPS.fps < tgt * .9) { XQ.good = 0; XQ.low += s; } else if (FPS.fps >= tgt * .97) { XQ.low = 0; XQ.good += s; } else XQ.low = XQ.good = 0;
  if (XQ.low >= 2 && XQ.level < 3) {                     // missing frames for 2 s: one step lighter
    if (now - XQ.lastUp < 4) XQ.upWait = Math.min(60, XQ.upWait * 2);   // the last step up didn't hold: wait longer next time
    XQ.level++; XQ.drops++; XQ.worst = Math.max(XQ.worst, XQ.level); XQ.low = 0; setMeshes();
  } else if (XQ.good >= XQ.upWait && XQ.level > lo) { XQ.level--; XQ.good = 0; XQ.lastUp = now; setMeshes(); }
}
function fpsTick(t) {                                    // t: frame time in ms (the headset's own timing in VR)
  if (FPS.last) BENCH.frame(t - FPS.last); FPS.last = t;
  FPS.n++; if (!FPS.t0) { FPS.t0 = t; FPS.n = 0; return; }
  const el = t - FPS.t0; if (el < 500) return;
  FPS.fps = FPS.n * 1000 / el; FPS.ms = el / FPS.n; FPS.n = 0; FPS.t0 = t;
  FPS.gpu = GQ.n ? GQ.sum / GQ.n : (TQ ? FPS.gpu : null); GQ.sum = GQ.n = 0;
  autoQuality(el / 1000); if (FPS.on) showFps();
}
// benchmark: the same view with features switched off one at a time; each step settles 1 s, then measures 2.5 s
const BENCH = { run: false, shown: false, res: [], cur: null, frame(ms) { if (this.cur) { this.cur.f.push(ms); } }, gpu(ms) { if (this.cur) this.cur.g.push(ms); } };
const BOX = ['oCld', 'o3d', 'oSoft', 'oStack', 'oShd', 'oTer', 'oStars', 'oCons', 'oHi', 'oLo'];
function setBox(id, v) { const e = $(id); if (!e || e.checked === v) return; e.checked = v; e.dispatchEvent(new Event(/oStars|oCons/.test(id) ? 'change' : 'input')); }
function benchSteps() {
  const ter = !!demU16, xr = !!XR.session, all = { oCld: true, o3d: true, oSoft: !!CFG.soft, oStack: true, oShd: true, oTer: ter, oStars: true, oCons: true };
  const S = [];
  if (CFG.stylized) {
    const a = { oCld: true, oHi: true, oLo: true, oShd: true, oStars: true, oCons: true };
    return [['Everything', a, null], ['High clouds off', { ...a, oHi: false }, null], ['Cloud shadows off', { ...a, oShd: false }, null],
      ['Clouds off', { ...a, oCld: false }, null], ['Stars off', { ...a, oStars: false }, null], ['Bare globe', { ...a, oCld: false, oStars: false }, null]];
  }
  if (CFG.layers) {
    S.push([xr ? 'Everything, depth 2 layers' : 'Everything, depth 4 layers', all, 0]);
    if (xr) S.push(['Depth 1 layer', all, 1]);
    S.push(['Depth off', { ...all, oStack: false }, 2]);
    if (xr) S.push(['Depth off, light clouds', { ...all, oStack: false }, 3]);
    if (CFG.soft) S.push(['Depth and soft clouds off', { ...all, oStack: false, oSoft: false }, 2]);
    if (ter) S.push(['Everything but terrain', { ...all, oTer: false }, 0]);
    S.push(['Everything but stars', { ...all, oStars: false }, 0]);
    S.push(['Clouds off', { ...all, oCld: false }, 2]);
    S.push(['Bare globe', { ...all, oCld: false, oTer: false, oStars: false }, 2]);
  } else { S.push(['Everything', { oStars: true, oCons: true }, null]); S.push(['Stars off', { oStars: false }, null]); }
  return S;
}
function drawBench() {
  const lines = BENCH.res, xr = !!XR.session;
  const hdr = BENCH.run ? `Benchmark ${lines.length}/${BENCH.total}: hold still` : `Benchmark · target ${Math.round(fpsTarget())} Hz${xr ? ` · res ${Math.round(XQ.res * 100)}%` : ''}`;
  if (!xr) {
    $('fps').hidden = false; $('fps').style.color = '#d6e2f0';
    $('fps').textContent = hdr + '\n' + lines.map(l => `${l.name.padEnd(28)} ${l.fps.padStart(4)} fps ${l.ms.padStart(5)} ms  worst ${l.worst.padStart(5)}${l.gpu ? '  GPU ' + l.gpu.padStart(5) : ''}`).join('\n')
      + (TQ ? '' : '\n(GPU time not available in this browser)');
    return;
  }
  const g = bcv.getContext('2d'); g.clearRect(0, 0, 512, 512);
  g.fillStyle = 'rgba(8,16,30,.9)'; g.beginPath(); g.roundRect(2, 2, 508, 508, 22); g.fill();
  g.textBaseline = 'middle'; g.textAlign = 'left'; g.fillStyle = '#fff'; g.font = '600 26px system-ui,sans-serif'; g.fillText(hdr, 18, 30, 476);
  g.font = '20px system-ui,sans-serif'; g.fillStyle = '#8fa6c0';
  g.fillText(TQ ? 'fps · ms per frame · GPU ms' : 'fps · ms per frame (GPU time not available)', 18, 62, 476);
  lines.forEach((l, i) => {
    const y = 100 + i * 44, q = +l.fps / fpsTarget();
    g.textAlign = 'left'; g.fillStyle = '#d6e2f0'; g.font = '22px system-ui,sans-serif'; g.fillText(l.name, 18, y, 250);
    g.textAlign = 'right'; g.font = '600 22px ui-monospace,Menlo,monospace';
    g.fillStyle = q >= .95 ? '#7ee08a' : q >= .8 ? '#ffc35a' : '#ff6b6b'; g.fillText(l.fps, 318, y);
    g.fillStyle = '#d6e2f0'; g.fillText(l.ms, 400, y); g.fillStyle = '#9cc3ff'; g.fillText(l.gpu || '–', 494, y);
  });
  btex.needsUpdate = true;
}
async function runBench() {
  if (BENCH.run) { BENCH.stop = true; return; }
  if (BENCH.shown) { BENCH.shown = false; BENCH.res = []; fpsSync(); return; }
  const keep = Object.fromEntries(BOX.map(id => [id, $(id).checked])), steps = benchSteps(), wait = ms => new Promise(f => setTimeout(f, ms));
  BENCH.run = BENCH.shown = true; BENCH.stop = false; BENCH.res = []; BENCH.total = steps.length; fpsSync(); drawBench();
  for (const [name, set, lvl] of steps) {
    if (BENCH.stop) break;
    for (const id of BOX) if (id in set) setBox(id, set[id]);
    XQ.force = lvl; setMeshes(); await wait(1000);     // settle: shaders compile, textures upload
    BENCH.cur = { f: [], g: [] }; await wait(2500);
    const { f, g } = BENCH.cur; BENCH.cur = null; if (!f.length) continue;
    const mean = f.reduce((a, b) => a + b, 0) / f.length, worst = Math.max(...f), gm = g.length ? g.reduce((a, b) => a + b, 0) / g.length : null;
    BENCH.res.push({ name, fps: (1000 / mean).toFixed(0), ms: mean.toFixed(1), worst: worst.toFixed(0), gpu: gm == null ? '' : gm.toFixed(1) });
    drawBench();
  }
  for (const id of BOX) setBox(id, keep[id]);
  XQ.force = null; XQ.grace = 2; setMeshes(); BENCH.run = false;
  window.globe.bench = BENCH.res; console.table(BENCH.res); fpsSync(); drawBench();
}
$('bench').addEventListener('click', runBench);
$('oFps').checked = new URLSearchParams(location.search).get('fps') === '1';
$('oFps').addEventListener('change', fpsSync); fpsSync();
// time row (animations): its own small texture, so playback updates ~0.3 MB 5x a second instead of the whole panel
const TX0 = 262, TY0 = (TIMED ? 598 : 0) - 6, TW = PW - TX0 - 8, THh = 112;
const tcv = document.createElement('canvas'); tcv.width = TW; tcv.height = THh;
const ttex = new THREE.CanvasTexture(tcv); ttex.colorSpace = THREE.SRGBColorSpace;
const timeMesh = new THREE.Mesh(new THREE.PlaneGeometry(.5 * TW / PW, .5 * THh / PW), new THREE.MeshBasicMaterial({ map: ttex, transparent: true, depthWrite: false }));
timeMesh.position.set(((TX0 + TW / 2) / PW - .5) * .5, (.5 - (TY0 + THh / 2) / PH) * .5 * PH / PW, .001); timeMesh.visible = TIMED; panel.add(timeMesh);
function drawTime() {
  if (!TIMED) return;
  const g = tcv.getContext('2d'); g.clearRect(0, 0, TW, THh); g.save(); g.translate(-TX0, -TY0); g.textBaseline = 'middle'; g.textAlign = 'center';
  const t = (AN.ms - AN.t0) / (AN.t1 - AN.t0), cy = TS.y + TS.h / 2 + 12, kx = TS.x0 + (TS.x1 - TS.x0) * t;
  g.lineCap = 'round'; g.lineWidth = 14;
  g.strokeStyle = '#1d3a5a'; g.beginPath(); g.moveTo(TS.x0, cy); g.lineTo(TS.x1, cy); g.stroke();
  g.strokeStyle = '#e8b04f'; g.beginPath(); g.moveTo(TS.x0, cy); g.lineTo(kx, cy); g.stroke();
  g.fillStyle = '#ffe2a8'; g.beginPath(); g.arc(kx, cy, 24, 0, 6.2832); g.fill();
  g.font = '500 26px system-ui,sans-serif'; g.fillText(AN.label(AN.ms), Math.min(TS.x1 - 50, Math.max(TS.x0 + 50, kx)), TS.y + 14, 160);
  g.restore(); ttex.needsUpdate = true;
}
// hover: a translucent highlight over the button, instead of redrawing and re-uploading the whole panel
const hcv = document.createElement('canvas'); hcv.width = 128; hcv.height = 64;
{ const g = hcv.getContext('2d'); g.fillStyle = '#fff'; g.beginPath(); g.roundRect(0, 0, 128, 64, 12); g.fill(); }
const hovMesh = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(hcv), transparent: true, opacity: .2, depthWrite: false }));
hovMesh.visible = false; panel.add(hovMesh);
function showHover(b) {
  if (!b || b === SL || b === TS || (b.dis && b.dis())) { hovMesh.visible = false; return; }
  const w = .5, h = .5 * PH / PW;
  hovMesh.scale.set(b.w / PW * w, b.h / PH * h, 1); hovMesh.position.set(((b.x + b.w / 2) / PW - .5) * w, (.5 - (b.y + b.h / 2) / PH) * h, .0015); hovMesh.visible = true;
}
const rc = new THREE.Raycaster();
function panelHit(o, d) {          // -> { b: button or null, dist } when the ray meets the panel, else null
  if (!panel.visible) return null;
  rc.set(o, d); const h = rc.intersectObject(panel, false)[0]; if (!h) return null;   // the panel itself, not its overlays
  const x = h.uv.x * PW, y = (1 - h.uv.y) * PH;
  return { b: [...BTN, SL, ...(TIMED ? [TS] : [])].find(b => !(b.hide && b.hide()) && x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h) || null, dist: h.distance, x, y };
}
function rayOf(pose, o, d) {
  const p = pose.transform.position, q = pose.transform.orientation;
  o.set(p.x, p.y, p.z); d.set(0, 0, -1).applyQuaternion(new THREE.Quaternion(q.x, q.y, q.z, q.w)); return o;
}
// the point that a grab follows: the hand (grip) if tracked, else a point along the ray at the globe's distance
function handle(src, frame, ref, d0, out) {
  const gp = src.gripSpace && frame.getPose(src.gripSpace, ref);
  if (gp) { const p = gp.transform.position; return out.set(p.x, p.y, p.z); }
  const rp = frame.getPose(src.targetRaySpace, ref); if (!rp) return null;
  const o = V(), d = V(); rayOf(rp, o, d); return out.copy(o).addScaledVector(d, d0);
}
function setScale(s) {
  XR.scale = Math.min(3, Math.max(SAT.far ? .03 : .08, s)); holder.scale.setScalar(XR.scale);   // with satellites: small enough to see past the furthest one
}
const ang = v => Math.atan2(-v.z, v.x);   // azimuth that a rotation about +Y adds to
function place(tf) {               // globe 1 m ahead at eye level, pinned city turned toward the viewer
  const p = tf.position, q = tf.orientation, head = V(p.x, p.y, p.z);
  const fwd = V(0, 0, -1).applyQuaternion(new THREE.Quaternion(q.x, q.y, q.z, q.w)); fwd.y = 0;
  if (fwd.lengthSq() < 1e-4) fwd.set(0, 0, -1); fwd.normalize();
  setScale(.35); world.rotation.set(0, 0, 0); XR.spin = false;
  holder.position.copy(head).addScaledVector(fwd, 1.0); holder.position.y -= .08;
  const c = P(CFG.lat, CFG.lon, 1), q1 = new THREE.Quaternion().setFromAxisAngle(V(0, 1, 0), ang(fwd.clone().negate()) - ang(c));
  const toEye = head.clone().sub(holder.position).normalize();
  holder.quaternion.setFromUnitVectors(c.clone().applyQuaternion(q1), toEye).multiply(q1);
  panel.position.copy(head).addScaledVector(fwd, .45); panel.position.y -= .5; panel.lookAt(head);
  panel.visible = true; drawPanel();
}
function startXR(s) {
  if (TL48) { AN.pageSpd = AN.spd; AN.speed(1); }      // real time in the headset
  SAT.leave(); XR.session = s; XR.placed = false; holder.visible = false; hideTip();
  s.addEventListener('end', endXR);
  s.addEventListener('selectstart', onSelStart); s.addEventListener('selectend', onSelEnd);
  s.addEventListener('inputsourceschange', e => { for (const src of e.removed) { XR.drags.delete(src); dropRay(src); dropHand(src); } });
  XQ.level = depthOn ? 0 : 2; XQ.upWait = 6; XQ.lastUp = -1e9; XQ.drops = 0; XQ.worst = XQ.level; XQ.t0 = performance.now(); FPS.t0 = 0;
  // render resolution: ?vrres=0.8 fixes it; otherwise 100%, 85% or 70%, chosen from how the last session went
  const fr = parseFloat(QS.get('vrres')); XQ.resForced = fr > .3 && fr <= 1.5;
  XQ.res = XQ.resForced ? fr : (VRRES.includes(+store.get('globeVrRes')) ? +store.get('globeVrRes') : 1);
  r.xr.setFramebufferScaleFactor(XQ.res);
  if (CFG.soft && U && !U.uNoise1.value) U.uNoise1.value = noiseTex1();
  precompileXR();
  inXR = true; setMeshes(); XQ.grace = 3; fpsSync();
  starMat.uniforms.uPx.value = .5; starMat.uniforms.uK.value = .35;
  vrBtn.textContent = 'Exit VR';
  return r.xr.setSession(s).then(() => {          // ask for 72 Hz (Quest 2 may start at 90); ?hz=90 keeps 90
    const want = +QS.get('hz') || 72, rates = s.supportedFrameRates ? [...s.supportedFrameRates] : [];
    if (s.updateTargetFrameRate && rates.includes(want) && s.frameRate !== want) s.updateTargetFrameRate(want).catch(() => {});
  });
}
const VRRES = [1, .85, .7];
const store = { get: k => { try { return localStorage.getItem(k); } catch (e) { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch (e) {} } };
// the VR-only shader versions are prepared before the session starts, not the first time they are needed
function precompileXR() {
  if (!clouds || sty) return;                    // the stylized page has no VR-only shader versions
  const keep = shells.map(m => [m.visible, m.material]), kc = clouds.material, kv = clouds.visible, kh = holder.visible;
  holder.visible = clouds.visible = true; clouds.material = cloudsXR;
  shells.forEach(m => { if (m.userData.lite) { m.material = m.userData.lite; m.visible = true; } });
  try { r.compile(sc, cam); clouds.material = cloudsLite; r.compile(sc, cam); } catch (e) { console.warn(e); }
  clouds.material = kc; clouds.visible = kv; holder.visible = kh; shells.forEach((m, i) => { m.visible = keep[i][0]; m.material = keep[i][1]; });
}
function endXR() {
  if (TL48) AN.speed(AN.pageSpd);
  SAT.leave(); XR.session = null; XR.drags.clear(); XR.pinch = null; XR.hover = null;
  for (const src of [...XR.rays.keys()]) dropRay(src);
  for (const src of [...XR.hands.keys()]) dropHand(src);
  while (XR.picks.length) dropPick(XR.picks.pop());
  holder.position.set(0, 0, 0); holder.quaternion.identity(); holder.scale.setScalar(1); holder.visible = true;
  world.rotation.set(0, 0, 0); panel.visible = false;
  if (!XQ.resForced) {                            // next session: lower resolution if even the lightest clouds weren't enough,
    let j = Math.max(0, VRRES.indexOf(XQ.res));     // higher again after a session (20 s or more) that never had to step down
    if (XQ.worst >= 3) j = Math.min(VRRES.length - 1, j + 1); else if (!XQ.drops && performance.now() - XQ.t0 > 20000) j = Math.max(0, j - 1);
    store.set('globeVrRes', VRRES[j]);
  }
  if (BENCH.run) BENCH.stop = true;
  inXR = false; setMeshes(); FPS.t0 = 0; fpsSync();
  starMat.uniforms.uPx.value = r.getPixelRatio(); starMat.uniforms.uK.value = 1;
  vrBtn.textContent = 'Enter VR'; rs(); centreOnCity();
}
function onSelStart(e) {
  const src = e.inputSource, ref = r.xr.getReferenceSpace(), rp = e.frame.getPose(src.targetRaySpace, ref);
  if (src.targetRayMode === 'transient-pointer') XR.handRays = false;    // look-and-pinch device
  if (!rp) return;
  const o = V(), d = V(); rayOf(rp, o, d);
  if (SAT.cardHit(o, d)) { XR.drags.set(src, { ui: true }); return; }   // the satellite card: a pinch on it closes it
  const ph = panelHit(o, d);
  if (ph) {                                    // on the panel: press a button, never turn the globe
    if (ph.b === SL || (TIMED && ph.b === TS)) { if (!ph.b.dis()) { sliderTo(ph.x, ph.b); XR.drags.set(src, { ui: true, slider: ph.b }); return; } }
    else if (ph.b && !(ph.b.dis && ph.b.dis())) { ph.b.act(); drawPanel(); showHover(ph.b); }
    XR.drags.set(src, { ui: true }); return;
  }
  const d0 = o.distanceTo(SAT.riding ? SAT.anchor : holder.position);
  // the satellite this press is on: under the ray now, or under it a moment ago (closing a pinch pulls a hand ray off its target)
  const seen = XR.satHov.get(src), sat = SAT.hit(o, d) || (seen && performance.now() - seen.t < 400 ? seen.s : null);
  if (sat) SAT.flash(sat);
  XR.drags.set(src, { ui: false, t: performance.now(), o, d, d0, sat, prev: handle(src, e.frame, ref, d0, V()), cur: null, moved: 0 });
}
function onSelEnd(e) {
  const g = XR.drags.get(e.inputSource); XR.drags.delete(e.inputSource);
  if (g && !g.ui && !g.pinched && g.moved < (g.sat ? .05 : .025) && performance.now() - g.t < (g.sat ? 800 : 600) && !SAT.pick(g.o, g.d, g.sat)) pickStarXR(g.o, g.d);
}
function makeRay() {                 // pointer ray plus a cursor dot where it meets the panel or the globe
  const l = new THREE.Line(new THREE.BufferGeometry().setFromPoints([V(), V(0, 0, -1)]),
    new THREE.LineBasicMaterial({ color: 0x9cc3ff, transparent: true, opacity: .7, depthWrite: false }));
  l.renderOrder = 11; sc.add(l);
  const dot = new THREE.Mesh(new THREE.CircleGeometry(1, 24), new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: .9, depthTest: false }));
  dot.renderOrder = 12; dot.visible = false; sc.add(dot); l.userData.dot = dot;
  return l;
}
function dropRay(src) {
  const l = XR.rays.get(src); if (!l) return;
  sc.remove(l, l.userData.dot); l.geometry.dispose(); l.userData.dot.geometry.dispose(); XR.rays.delete(src);
}
function globeHit(o, d) {             // distance along the ray to the Earth's surface, or 0
  const R = holder.scale.x, oc = o.clone().sub(holder.position), b = oc.dot(d), c = oc.lengthSq() - R * R, h = b * b - c;
  if (h < 0) return 0; const t = -b - Math.sqrt(h); return t > 0 ? t : 0;
}

// tracked hands (Quest): joints as dots, bones as lines, and a pinch gauge between thumb and index tips
const JN = 25, BONES = [];
for (const [s0, n] of [[1, 4], [5, 5], [10, 5], [15, 5], [20, 5]]) { BONES.push(0, s0); for (let k = s0; k < s0 + n - 1; k++) BONES.push(k, k + 1); }
const jointGeo = new THREE.SphereGeometry(1, 10, 8), jointMat = new THREE.MeshBasicMaterial({ color: 0xd6e6ff, transparent: true, opacity: .9 });
function makeHand() {
  const joints = new THREE.InstancedMesh(jointGeo, jointMat, JN); joints.frustumCulled = false;
  const bg = new THREE.BufferGeometry(); bg.setAttribute('position', new THREE.BufferAttribute(new Float32Array(BONES.length * 3), 3));
  const bones = new THREE.LineSegments(bg, new THREE.LineBasicMaterial({ color: 0x9cc3ff, transparent: true, opacity: .75 }));
  bones.frustumCulled = false;
  const pinch = new THREE.Mesh(new THREE.RingGeometry(.72, 1, 32),
    new THREE.MeshBasicMaterial({ color: 0x9cc3ff, transparent: true, opacity: .85, side: THREE.DoubleSide, depthTest: false }));
  pinch.renderOrder = 12;
  const g = new THREE.Group(); g.add(joints, bones, pinch); sc.add(g);
  return { g, joints, bones, pinch, p: Array.from({ length: JN }, () => V()) };
}
function dropHand(src) {
  const h = XR.hands.get(src); if (!h) return;
  sc.remove(h.g); h.bones.geometry.dispose(); h.pinch.geometry.dispose(); if (h.joints.dispose) h.joints.dispose(); XR.hands.delete(src);
}
const mtx = new THREE.Matrix4(), jq = new THREE.Quaternion(), js = V();
function updateHand(src, frame, ref) {
  let h = XR.hands.get(src); if (!h) XR.hands.set(src, h = makeHand());
  let i = 0;
  for (const space of src.hand.values()) {
    if (i >= JN) break;
    const jp = frame.getJointPose(space, ref); if (!jp) break;
    const t = jp.transform; h.p[i].set(t.position.x, t.position.y, t.position.z);
    jq.set(t.orientation.x, t.orientation.y, t.orientation.z, t.orientation.w); js.setScalar(Math.min(.009, Math.max(.0035, (jp.radius || .008) * .6)));
    h.joints.setMatrixAt(i, mtx.compose(h.p[i], jq, js)); i++;
  }
  h.g.visible = i === JN; if (!h.g.visible) return;
  h.joints.instanceMatrix.needsUpdate = true;
  const a = h.bones.geometry.attributes.position;
  for (let k = 0; k < BONES.length; k++) { const q = h.p[BONES[k]]; a.setXYZ(k, q.x, q.y, q.z); }
  a.needsUpdate = true;
  // the ring sits between thumb tip and index tip and shrinks as they close; it turns gold while the pinch is held
  const gap = h.p[4].distanceTo(h.p[9]), held = XR.drags.has(src);
  h.pinch.visible = held || gap < .07;
  h.pinch.position.copy(h.p[4]).add(h.p[9]).multiplyScalar(.5); h.pinch.lookAt(eye);
  h.pinch.scale.setScalar(held ? .007 : Math.max(.009, gap * .55));
  h.pinch.material.color.setHex(held ? 0xffd27a : 0x9cc3ff);
}

// star picking along a ray (world space): the visible star closest in angle, brighter stars favoured
function pickStarXR(o, d) {
  if (!sky.visible || !starPos) return;
  world.updateMatrixWorld(); const inv = world.matrixWorld.clone().invert();
  const lo = o.clone().applyMatrix4(inv), ld = d.clone().transformDirection(inv), lim = Math.cos(3 * D), cdist = lo.length();
  let best = -1, bs = 1e9;
  for (let i = 0, n = SKY.stars.length; i < n; i++) {
    starPoint(i, pv); sv.copy(pv).sub(lo); const dist = sv.length(), c = sv.dot(ld) / dist;
    if (c < lim || behindEarth(pv, lo)) continue;
    const score = Math.acos(Math.min(1, c)) / D - (6 - SKY.stars[i][2]) * .15 + (dist > cdist ? 1 : 0);
    if (score < bs) { bs = score; best = i; }
  }
  if (best < 0) return;
  const [, , mag, , name, des] = SKY.stars[best], p = starLocal(best, V());
  const txt = (name || des || 'star') + (name && des ? ' (' + des + ')' : '') + '  ·  mag ' + mag.toFixed(1).replace('-', '−');
  const sp = label(txt, p.clone().multiplyScalar(1.004), { size: .1, color: '#ffe9a8', group: sky, fade: false, bold: true, anchor: [-.06, .5] });
  sp.renderOrder = 7;
  const rg = new THREE.Mesh(ring.geometry, ring.material.clone()); rg.material.opacity = 1; rg.scale.setScalar(1.4);
  rg.position.copy(p); rg.renderOrder = 7; sky.add(rg);
  XR.picks.push({ sp, rg, t: performance.now() });
  if (XR.picks.length > 6) dropPick(XR.picks.shift());
}
function dropPick(k) { sky.remove(k.sp); k.sp.material.map.dispose(); k.sp.material.dispose(); sky.remove(k.rg); k.rg.material.dispose(); }

const o1 = V(), d1 = V(), eye = V(), dl = V(), axis = V(), qd = new THREE.Quaternion();
function xrFrame(frame, dt) {
  const ref = r.xr.getReferenceSpace(), vp = frame.getViewerPose(ref); if (!vp) return;
  if (!XR.placed && !SAT.riding) { place(vp.transform); XR.placed = true; holder.visible = true; }
  const ep = vp.transform.position; eye.set(ep.x, ep.y, ep.z);
  // controller and hand rays (Quest): show where they point, highlight panel buttons, thumbsticks, draw hands
  let hov = null; SAT.hovXR.length = 0;
  for (const src of XR.session.inputSources) {
    if (src.targetRayMode !== 'tracked-pointer') continue;
    const rp = frame.getPose(src.targetRaySpace, ref), l = XR.rays.get(src) || (XR.rays.set(src, makeRay()), XR.rays.get(src));
    if (src.hand) updateHand(src, frame, ref);
    l.visible = !!rp && (XR.handRays || !src.hand); l.userData.dot.visible = false; if (!l.visible) continue;
    rayOf(rp, o1, d1); const ph = panelHit(o1, d1); if (ph && ph.b) hov = ph.b;
    const sh = ph ? null : SAT.hit(o1, d1), shT = sh ? SAT.hitT : 0;      // on a satellite: it gets a halo, and the ray ends there
    if (sh) { SAT.hovXR.push(sh); XR.satHov.set(src, { s: sh, t: performance.now() }); }
    const hit = ph ? ph.dist : sh ? shT : globeHit(o1, d1);
    const q = rp.transform.orientation; l.position.copy(o1); l.quaternion.set(q.x, q.y, q.z, q.w); l.scale.set(1, 1, hit || 1.5);
    if (hit) {
      const dot = l.userData.dot; dot.visible = true; dot.position.copy(o1).addScaledVector(d1, hit - .002);
      dot.lookAt(eye); dot.scale.setScalar(Math.max(.003, hit * .007));
      dot.material.color.setHex(XR.drags.has(src) ? 0xffd27a : 0xffffff);
    }
    const gp = src.gamepad;
    if (gp && gp.axes.length >= 4) {
      const ax = gp.axes[2], ay = gp.axes[3];
      if (Math.abs(ay) > .25) { if (SAT.riding) SAT.setS(SAT.S * Math.exp(-ay * dt * 1.2)); else setScale(XR.scale * Math.exp(-ay * dt * 1.2)); }
      if (Math.abs(ax) > .25) { if (SAT.riding) SAT.yaw.premultiply(qd.setFromAxisAngle(axis.set(0, 1, 0), -ax * dt * 1.2)); else world.rotation.y += ax * dt * 1.5; }
    }
  }
  if (hov !== XR.hover) { XR.hover = hov; showHover(hov); }
  // grabs: one hand turns the globe as if holding its surface; two hands resize it. Riding a satellite: one hand turns
  // everything around the satellite (you go round it), two hands shrink or grow the scene about it (you move away or closer)
  if (TIMED && AN.playing && performance.now() - (XR.drawn || 0) > 200) { XR.drawn = performance.now(); drawTime(); }   // time display
  for (const [src, g] of XR.drags) if (g.slider) {     // dragging the Height × or time slider
    const rp = frame.getPose(src.targetRaySpace, ref);
    if (rp) { rayOf(rp, o1, d1); const ph = panelHit(o1, d1); if (ph) sliderTo(ph.x, g.slider); }
  }
  const act = [], ride = SAT.riding;
  for (const [src, g] of XR.drags) if (!g.ui) { g.cur = handle(src, frame, ref, g.d0, g.cur || V()); if (g.cur) act.push(g); }
  if (act.length >= 2) {
    const dist = Math.max(act[0].cur.distanceTo(act[1].cur), .01);
    if (!XR.pinch || XR.pinch.ride !== ride) XR.pinch = { d: dist, s: ride ? SAT.S : XR.scale, ride };
    else if (ride) SAT.setS(XR.pinch.s * dist / XR.pinch.d); else setScale(XR.pinch.s * dist / XR.pinch.d);
    act[0].pinched = act[1].pinched = true;
  } else XR.pinch = null;
  for (const g of act) {
    if (g.prev) {
      dl.copy(g.cur).sub(g.prev); g.moved += dl.length();
      if (act.length === 1 && !g.pinched) {
        axis.copy(eye).sub(ride ? SAT.anchor : holder.position).normalize().cross(dl); const len = axis.length();
        if (len > 1e-7) { qd.setFromAxisAngle(axis.divideScalar(len), Math.min(.5, len * (ride ? 2.2 : 1.6 / XR.scale))); (ride ? SAT.yaw : holder.quaternion).premultiply(qd); }
      }
    }
    g.prev = (g.prev || V()).copy(g.cur);
  }
  if (XR.spin) world.rotation.y += dt * .15;
  // picked-star labels: hold 5 s, fade over 1 s
  const now = performance.now();
  for (let k = XR.picks.length - 1; k >= 0; k--) {
    const pk = XR.picks[k], age = now - pk.t;
    if (age > 6000) { dropPick(pk); XR.picks.splice(k, 1); continue; }
    const a = age < 5000 ? 1 : 1 - (age - 5000) / 1000; pk.sp.material.opacity = a; pk.rg.material.opacity = a; pk.rg.lookAt(eye);
  }
}
// ---------------- Satellites: where they were at the moment shown, and their paths, from orbital elements (SGP4).
// Element sets come from satellites.py at build time (CFG.sats). Positions are Earth-fixed like everything on the globe;
// heights are true to scale (Earth radius 6,371 km = 1), the models are drawn far larger than life so they can be seen.
// The list: the weather satellites whose pictures make the clouds (GOES-East/West, Himawari, the two Meteosats), Terra and
// Suomi NPP (the day map and the city lights), and for interest the ISS, Landsat and Sentinel-2. A geostationary satellite
// without elements is drawn at its station on the equator, without a path.
// Click / tap / pinch a satellite: select it (its path is drawn thick). Double-click / double-tap / pinch twice: go there:
// the globe is turned and moved so that you sit just behind it, level, flying forward, and a card says what it is.
// A satellite the mouse or a VR pointer ray is on gets a faint halo: it can be picked there. In VR, riding one, a pinch
// and move takes you round it and two hands (or Size, or the thumbstick) move you away from it or back.
// The card closes with its × (in VR: pinch the card). "Leave" (button, Esc, the VR panel's Leave satellite button, a
// double-click or two pinches on the satellite you ride, or two pinches in empty space) goes back.
// Under each low-orbit imaging satellite a box on the ground shows what its imager sees now (see "the box" below).
const satG = new THREE.Group(); satG.visible = false; world.add(satG);
if (CFG.sats && CFG.sats.length && window.satellite) {
  const SJ = window.satellite, NP = 120, RIDE = .006, RIDE_XR = .01, XR_S = 120, GEO_R = 1 + 35786 / 6371;
  const satSun = new THREE.DirectionalLight(0xffffff, 3.4); sc.add(satSun, new THREE.AmbientLight(0x9fb2d6, 1.5));
  const geoPos = (rec, ms, out) => {
    const d = new Date(ms), pv = SJ.propagate(rec, d); if (!pv || !pv.position) return null;
    const g = SJ.eciToGeodetic(pv.position, SJ.gstime(d)); return out.copy(P(g.latitude / D, g.longitude / D, 1 + g.height / 6371));
  };
  const satPos = (s, ms, out) => s.rec ? geoPos(s.rec, ms, out) : out.copy(s.fixed);
  // simple models, about 1 unit across. Axes: +X the way it flies, +Y away from the Earth, +Z to its right
  const mat = c => new THREE.MeshLambertMaterial({ color: c }), at = (m, x, y, z) => { m.position.set(x, y, z); return m; };
  const box = (w, h, d, c) => new THREE.Mesh(new THREE.BoxGeometry(w, h, d), mat(c));
  const cyl = (rad, len, c, ax = 'y') => { const m = new THREE.Mesh(new THREE.CylinderGeometry(rad, rad, len, 14), mat(c)); if (ax === 'x') m.rotation.z = Math.PI / 2; if (ax === 'z') m.rotation.x = Math.PI / 2; return m; };
  const GOLD = 0xc9a24a, CELL = 0x1c3a8a, WHITE = 0xe9edf2, GREY = 0x8e96a3, DARK = 0x2a2f3a, group = (...m) => { const g = new THREE.Group(); g.add(...m); return g; };
  const MODEL = {
    landsat: () => group(box(.34, .32, .32, GOLD),                                   // bus in gold foil
      at(box(.16, .16, .18, WHITE), .09, -.22, 0), at(cyl(.05, .1, DARK), .09, -.32, 0),             // OLI imager and its aperture
      at(box(.12, .1, .14, GREY), -.1, -.2, 0), at(cyl(.012, .2, GREY, 'z'), 0, .02, .26),            // TIRS; solar-array boom
      at(box(.28, .015, .62, CELL), 0, .02, .66), at(cyl(.045, .03, WHITE), -.12, .18, -.08)),        // one solar wing; antenna
    sentinel2: () => group(box(.4, .34, .3, DARK),
      at(box(.24, .2, .26, WHITE), .04, -.26, 0), at(box(.16, .02, .12, 0x10131a), .04, -.365, 0),     // MSI imager and its slit
      at(cyl(.012, .1, GREY, 'z'), 0, 0, .2), at(box(.26, .015, .2, CELL), 0, 0, .35), at(box(.26, .015, .2, CELL), 0, 0, .56), at(box(.26, .015, .2, CELL), 0, 0, .77),
      at(cyl(.03, .08, GREY), -.1, .2, .05), at(cyl(.03, .08, GREY), -.1, .2, -.07), at(box(.4, .34, .012, GOLD), 0, 0, -.156)),
    iss: () => { const g = group(box(.045, .045, 1, GREY),                                            // the long truss, across the flight path
        at(cyl(.036, .5, WHITE, 'x'), -.02, -.045, 0), at(cyl(.03, .2, WHITE, 'x'), -.36, -.045, 0),   // pressurised modules along the flight path
        at(cyl(.032, .24, WHITE, 'z'), .17, -.045, 0), at(cyl(.028, .12, WHITE), -.1, -.1, 0),
        at(box(.02, .006, .3, CELL), -.36, -.045, 0), at(box(.02, .006, .26, CELL), -.24, -.045, 0));  // Russian-segment arrays
      for (const z of [-.46, -.33, .33, .46]) for (const x of [-.19, .19]) g.add(at(box(.3, .008, .1, 0xb07a2e), x, 0, z));   // eight solar wings
      for (const z of [-.15, .15]) g.add(at(box(.16, .006, .1, WHITE), -.11, .01, z));                 // radiators
      return g; },
    goes: () => group(box(.34, .32, .34, WHITE),                                     // GOES-R series: box bus
      at(box(.2, .14, .2, GREY), .05, -.23, 0), at(box(.12, .1, .1, DARK), -.1, -.21, .08),           // ABI imager; GLM lightning mapper
      at(cyl(.012, .34, GREY, 'z'), 0, 0, -.34), at(box(.42, .015, .9, CELL), 0, 0, -.96),            // one large solar wing
      at(cyl(.007, .7, GREY), -.12, .5, .1), at(box(.1, .08, .08, GOLD), .1, .2, .1)),                 // magnetometer boom; sun-pointing platform
    himawari: () => group(box(.34, .34, .34, GOLD),
      at(box(.16, .16, .18, WHITE), 0, -.25, 0), at(cyl(.05, .04, DARK), 0, -.35, 0),                 // AHI imager
      at(cyl(.012, .3, GREY, 'z'), 0, 0, .32), at(box(.34, .015, .8, CELL), 0, 0, .86),                // one solar wing
      at(cyl(.09, .02, WHITE), .1, .2, -.08)),                                                         // antenna dish
    msg: () => group(cyl(.32, .48, CELL, 'z'),                                       // Meteosat Second Generation: a spinning drum of solar cells
      at(cyl(.325, .06, GOLD, 'z'), 0, 0, .26), at(cyl(.325, .06, GOLD, 'z'), 0, 0, -.26),            // its spin axis is parallel to the Earth's
      at(cyl(.12, .16, GREY, 'z'), 0, 0, .38), at(cyl(.05, .14, WHITE, 'z'), 0, 0, -.36),
      at(box(.12, .14, .06, DARK), 0, -.3, 0)),                                                        // SEVIRI's window
    terra: () => group(box(.62, .26, .28, GOLD),
      at(box(.14, .12, .14, WHITE), .15, -.19, 0), at(box(.12, .1, .12, GREY), -.1, -.18, .05),       // MODIS; ASTER and MISR
      at(cyl(.012, .25, GREY, 'z'), -.15, 0, -.26), at(box(.5, .015, .8, CELL), -.15, 0, -.78)),       // one solar wing
    npp: () => group(box(.42, .3, .3, GOLD),
      at(box(.16, .14, .16, WHITE), .06, -.22, 0), at(cyl(.04, .05, DARK), .06, -.31, 0),             // VIIRS
      at(cyl(.012, .25, GREY, 'z'), 0, 0, -.27), at(box(.36, .015, .7, CELL), 0, 0, -.72)),
  };
  const mkLine = (n, col, op) => { const l = new THREE.Line(new THREE.BufferGeometry().setAttribute('position', new THREE.BufferAttribute(new Float32Array(n * 3), 3)),
    new THREE.LineBasicMaterial({ color: col, transparent: true, opacity: op, depthWrite: false })); l.frustumCulled = false; satG.add(l); return l; };
  for (const c of CFG.sats) {
    let rec = null; if (c.l1) try { rec = SJ.twoline2satrec(c.l1, c.l2); } catch (e) {}
    if (rec && !rec.no) rec = null;
    if ((!rec && c.slot == null) || !MODEL[c.kind]) continue;
    const model = MODEL[c.kind](); satG.add(model);
    const lab = label(c.name, V(), { size: .04, color: c.color, group: satG, fade: false, bold: true }); lab.center.set(.5, 0); lab.userData.asp = lab.scale.x / lab.scale.y;
    const s = { c, rec, fixed: rec ? null : P(0, c.slot, GEO_R), model, lab, past: mkLine(NP, c.color, .32), next: mkLine(NP, c.color, .95), nadir: mkLine(2, c.color, .5), p: V(), size: .03, tTrack: -1e18,
      period: rec ? 2 * Math.PI / rec.no * 60000 : 86164e3, X: V(), Y: V(), Z: V() };
    if (!rec) s.past.visible = s.next.visible = false;
    SAT.list.push(s);
  }
  // thick paths for the selected satellite: ribbons a fixed number of pixels wide, whatever the distance
  const ribMat = (w, op) => new THREE.ShaderMaterial({ transparent: true, depthWrite: false,
    uniforms: { uRes: { value: new THREE.Vector2(1, 1) }, uW: { value: w }, uNear: { value: .01 }, uC: { value: new THREE.Color() }, uO: { value: op } },
    // each point knows its neighbours; a point behind the eye (riding: the path passes the camera) is pulled along its
    // segment to just in front of it, and a point with both neighbours behind is dropped
    vertexShader: `attribute vec3 aNext,aPrev;attribute float aSide;uniform vec2 uRes;uniform float uW,uNear;
      vec2 scr(vec4 v){vec4 c=projectionMatrix*v;return c.xy/c.w*uRes;}
      void main(){vec4 A=modelViewMatrix*vec4(position,1.),N=modelViewMatrix*vec4(aNext,1.),Q=modelViewMatrix*vec4(aPrev,1.);float zn=-uNear*1.5;
        bool nOk=N.z<zn,qOk=Q.z<zn;
        if(A.z>=zn){if(nOk)A=mix(A,N,(zn-A.z)/(N.z-A.z));else if(qOk)A=mix(A,Q,(zn-A.z)/(Q.z-A.z));else{gl_Position=vec4(0.,0.,-2.,1.);return;}}
        vec2 a=scr(A),d=nOk?scr(N)-a:vec2(0.);if(length(d)<1e-3&&qOk)d=a-scr(Q);float l=length(d);d=l>1e-6?d/l:vec2(1.,0.);
        vec4 c=projectionMatrix*A;c.xy+=vec2(-d.y,d.x)*aSide*uW/uRes*c.w;gl_Position=c;}`,
    fragmentShader: 'uniform vec3 uC;uniform float uO;void main(){gl_FragColor=vec4(uC,uO);}' });
  const mkRibbon = (w, op) => {
    const g = new THREE.BufferGeometry(), idx = [];
    for (let i = 0; i < NP - 1; i++) idx.push(2 * i, 2 * i + 1, 2 * i + 2, 2 * i + 1, 2 * i + 3, 2 * i + 2);
    g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(NP * 6), 3)); g.setAttribute('aNext', new THREE.BufferAttribute(new Float32Array(NP * 6), 3));
    g.setAttribute('aPrev', new THREE.BufferAttribute(new Float32Array(NP * 6), 3));
    g.setAttribute('aSide', new THREE.BufferAttribute(new Float32Array(NP * 2), 1)); g.setIndex(idx);
    const m = new THREE.Mesh(g, ribMat(w, op)); m.frustumCulled = false; m.visible = false; m.renderOrder = 3; satG.add(m); return m;
  };
  const ribNext = mkRibbon(5, .95), ribPast = mkRibbon(3, .45), resV = new THREE.Vector2();
  const fillRibbon = (rb, line) => {
    const a = line.geometry.attributes.position.array, G = rb.geometry.attributes, p = G.position.array, q = G.aNext.array, w = G.aPrev.array, sd = G.aSide.array;
    for (let i = 0; i < NP; i++) { const j = Math.min(NP - 1, i + 1), h = Math.max(0, i - 1);
      for (let k = 0; k < 2; k++) { const o = (2 * i + k) * 3;
        for (let c = 0; c < 3; c++) { p[o + c] = a[3 * i + c]; q[o + c] = a[3 * j + c]; w[o + c] = a[3 * h + c]; }
        sd[2 * i + k] = k ? -1 : 1; } }
    G.position.needsUpdate = G.aNext.needsUpdate = G.aPrev.needsUpdate = G.aSide.needsUpdate = true;
  };
  // its own picture (sat_images.py), on a sphere just above the ground; black in the picture = nothing there. While a
  // picture is shown the globe's cloud layer steps aside: the picture has the clouds as that satellite saw them.
  const picMat = new THREE.ShaderMaterial({ transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -2,
    uniforms: { uTex: { value: null }, uOp: { value: 1 } },
    vertexShader: 'varying vec2 vUv;void main(){vUv=uv;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}',
    fragmentShader: 'uniform sampler2D uTex;uniform float uOp;varying vec2 vUv;void main(){vec3 c=texture2D(uTex,vUv).rgb;float a=smoothstep(.03,.08,max(c.r,max(c.g,c.b)));if(a<.01)discard;gl_FragColor=vec4(c,a*uOp);}' });
  const picMesh = new THREE.Mesh(new THREE.SphereGeometry(1.0025, 256, 128), picMat); picMesh.visible = false; picMesh.renderOrder = 2; world.add(picMesh);
  SAT.pic = { s: null, tex: null, on: true, cld: null };
  const picNote = $('picnote');
  SAT.showPic = s => {
    const want = s && s.c.img && SAT.pic.on ? s : null;
    if (want === SAT.pic.s) return;
    if (SAT.pic.tex) { SAT.pic.tex.dispose(); SAT.pic.tex = null; }
    SAT.pic.s = want; picMesh.visible = !!want;
    const cb = $('oCld');
    if (want) {
      const t = TL.load($('si' + want.c.id).src); t.colorSpace = THREE.NoColorSpace; t.wrapS = THREE.RepeatWrapping;
      t.anisotropy = r.capabilities.getMaxAnisotropy(); SAT.pic.tex = t; picMat.uniforms.uTex.value = t;
      if (cb && SAT.pic.cld === null) { SAT.pic.cld = cb.checked; if (cb.checked) { cb.checked = false; cb.dispatchEvent(new Event('input')); } }
      picNote.textContent = `${want.c.img.desc}. ${want.c.img.source}.`; picNote.hidden = !!XR.session;
    } else {
      if (cb && SAT.pic.cld !== null) { if (SAT.pic.cld && !cb.checked) { cb.checked = true; cb.dispatchEvent(new Event('input')); } SAT.pic.cld = null; }
      picNote.hidden = true;
    }
    if (SAT.card.s) fillPicLine(SAT.card.s);
  };
  const fillPicLine = s => {
    const p = $('scp'); p.hidden = !s.c.img; if (!s.c.img) return;
    p.textContent = 'Picture on the globe: ' + s.c.img.desc + '.';
    const b = document.createElement('button'); b.textContent = SAT.pic.s === s ? 'Hide picture' : 'Show picture';
    b.onclick = () => { SAT.pic.on = SAT.pic.s !== s; SAT.showPic(SAT.pic.on ? s : null); }; p.append(b);
  };
  // ---- the box: what a low-orbit imager sees right now, roughly: a square on the ground under it, as wide as its swath
  // and turned along its track. Only its outline is drawn, so the picture inside stays clear: red (a little thicker)
  // where its picture of that day has data there; grey where it has
  // none: open ocean (Landsat and Sentinel-2 record land and coasts), the night side, gaps in the archive, a page built
  // without the pictures, and any moment outside the UTC day the picture is of. Not drawn for the geostationary
  // satellites (they see a whole face of the Earth) or the ISS (no imager here).
  const SWATH = { landsat: 185, sentinel2: 290, terra: 2330, npp: 3060 };     // km across the track
  const MW = 1440, MH = 720, DAY0 = Date.UTC(when.getUTCFullYear(), when.getUTCMonth(), when.getUTCDate()), bv = V();
  const boxMat = () => new THREE.ShaderMaterial({ transparent: true, depthWrite: false, side: THREE.DoubleSide,
    uniforms: { uC: { value: V(0, 1, 0) }, uX: { value: V(1, 0, 0) }, uZ: { value: V(0, 0, 1) }, uT: { value: .01 }, uEye: { value: V(0, 9, 0) }, uPull: { value: .01 },
      uOn: { value: 0 }, uRed: { value: new THREE.Color('#ff2d1f') }, uGrey: { value: new THREE.Color('#aab3bd') } },
    // drawn at ground level; its depth alone is pulled toward the eye by the height the (exaggerated) clouds and mountains
    // can reach, so they don't bury it, while a satellite in front of it still covers it. Nothing beyond the horizon.
    vertexShader: `uniform vec3 uC,uX,uZ,uEye;uniform float uT,uPull;varying vec2 vUv;varying float vVis;
      void main(){vUv=position.xy;vec3 p=normalize(uC+uX*(position.x*uT)+uZ*(position.y*uT))*1.003;vVis=dot(p,uEye)-1.006;
        vec4 mv=modelViewMatrix*vec4(p,1.),c=projectionMatrix*mv,n=projectionMatrix*vec4(mv.xyz*max(.25,1.-uPull/length(mv.xyz)),1.);
        gl_Position=vec4(c.xy,n.z/n.w*c.w,c.w);}`,
    fragmentShader: `uniform vec3 uRed,uGrey;uniform float uOn;varying vec2 vUv;varying float vVis;
      void main(){if(vVis<0.)discard;vec2 a=abs(vUv),w=clamp(fwidth(vUv)*mix(2.2,3.6,uOn),vec2(.012),vec2(.5));   // lines about 2 and 3.5 pixels wide
        float e=max(smoothstep(1.-w.x,1.-w.x*.6,a.x),smoothstep(1.-w.y,1.-w.y*.6,a.y)),al=e*mix(.85,1.,uOn);
        if(al<.01)discard;gl_FragColor=vec4(mix(uGrey,uRed,uOn),al);}` });
  for (const s of SAT.list) {
    if (!SWATH[s.c.kind] || !s.rec) continue;
    s.box = new THREE.Mesh(new THREE.PlaneGeometry(2, 2, 14, 14), boxMat()); s.box.frustumCulled = false; s.box.renderOrder = 2.5; s.box.visible = false; satG.add(s.box);
    s.box.material.uniforms.uT.value = Math.tan(SWATH[s.c.kind] / 2 / 6371); s.seen = false;
    const im = $('sm' + s.c.id); s.mask = null;
    if (im) { const go = () => { try { const c = document.createElement('canvas'); c.width = MW; c.height = MH; const g = c.getContext('2d', { willReadFrequently: true });
        g.drawImage(im, 0, 0, MW, MH); const d = g.getImageData(0, 0, MW, MH).data, m = new Uint8Array(MW * MH); for (let i = 0; i < m.length; i++) m[i] = d[4 * i]; s.mask = m; } catch (e) {} };
      if (im.complete && im.naturalWidth) go(); else im.addEventListener('load', go, { once: true }); }
  }
  const dataAt = (m, v) => { const l = v.length(), la = Math.asin(v.y / l) / D, lo = Math.atan2(-v.z, v.x) / D;
    return m[Math.min(MH - 1, Math.max(0, Math.floor((90 - la) / 180 * MH))) * MW + ((Math.floor((lo + 180) / 360 * MW) % MW) + MW) % MW]; };
  const updBox = (s, ms, S) => {               // s.X, s.Y, s.Z are this frame's; S = how much the globe is scaled in the scene
    const u = s.box.material.uniforms, t = u.uT.value; u.uC.value.copy(s.Y); u.uX.value.copy(s.X); u.uZ.value.copy(s.Z); u.uEye.value.copy(eL);
    u.uPull.value = (.0015 + .0032 * (U ? U.uExag.value : 1)) * S;
    let sum = 0;                               // these imagers record reflected sunlight: nothing at night, whatever a whole-day picture holds there
    if (s.mask && ms >= DAY0 && ms < DAY0 + 864e5 && (!U || s.Y.dot(U.uSun.value) > -.05)) for (let i = -2; i <= 2; i++) for (let j = -2; j <= 2; j++) sum += dataAt(s.mask, bv.copy(s.Y).addScaledVector(s.X, i * .4 * t).addScaledVector(s.Z, j * .4 * t));
    s.seen = sum / (25 * 255) >= .2; u.uOn.value = s.seen ? 1 : 0;
  };
  const boxTxt = s => !s.box ? '' : `Box under it: what its imager sees now, about ${SWATH[s.c.kind].toLocaleString('en-US')} km across. ` +
    (s.seen ? 'Red outline: its picture of that day has data here.' : s.mask ? 'Grey outline: no data in its picture here (open sea, night, a gap, or another day).' : 'Grey outline: this page has no picture from it.');
  SAT.select = s => {
    SAT.sel = s || null; ribNext.visible = ribPast.visible = !!(s && s.rec); if (s) SAT.pic.on = true; SAT.showPic(SAT.sel);
    for (const o of SAT.list) o.lab.material.opacity = !s || o === s ? 1 : .55;
    if (s && s.rec) { for (const rb of [ribNext, ribPast]) rb.material.uniforms.uC.value.set(s.c.color); fillRibbon(ribNext, s.next); fillRibbon(ribPast, s.past); }
  };
  const eL = V(), t1 = V(), t2 = V(), m4 = new THREE.Matrix4(), qB = new THREE.Quaternion(), qW = new THREE.Quaternion();
  const qT = new THREE.Quaternion().setFromRotationMatrix(new THREE.Matrix4().makeBasis(V(0, 0, -1), V(0, 1, 0), V(1, 0, 0)));
  SAT.now = () => (ANIM || TL48) ? AN.ms : when.getTime();
  SAT.frame = () => {
    if (!SAT.on) return;
    const ms = SAT.now(), xr = !!XR.session, s0 = SAT.riding;
    if (s0 && !xr) {                           // zoomed far out from the satellite you ride: a nearer near plane would make the ground flicker
      const nr = Math.max(RIDE * .2, cam.position.length() * .02); if (Math.abs(nr - cam.near) > cam.near * .05) { cam.near = nr; cam.updateProjectionMatrix(); } }
    if (s0) {                                  // riding: turn and move the globe so the satellite sits at the anchor, level, flying forward
      satPos(s0, ms, s0.p); basis(s0, ms);
      qB.setFromRotationMatrix(m4.makeBasis(s0.X, s0.Y, s0.Z)).invert();
      holder.quaternion.copy(SAT.yaw).multiply(qT).multiply(qB).multiply(qW.copy(world.quaternion).invert());
      const S = xr ? SAT.S : 1; holder.scale.setScalar(S);
      holder.position.copy(s0.p).multiplyScalar(S).applyQuaternion(world.quaternion).applyQuaternion(holder.quaternion).negate().add(SAT.anchor);
    }
    holder.updateMatrixWorld(true);
    (xr ? r.xr.getCamera() : cam).getWorldPosition(eL); world.worldToLocal(eL);
    if (U) satSun.position.copy(U.uSun.value).transformDirection(world.matrixWorld).multiplyScalar(50); else satSun.position.set(30, 20, 30);
    let rebuilt = 0;
    for (const s of SAT.list) {
      const ok = !!satPos(s, ms, s.p); s.model.visible = s.lab.visible = s.nadir.visible = ok; s.past.visible = s.next.visible = ok && !!s.rec; if (s.box) s.box.visible = ok; if (!ok) continue;
      basis(s, ms); const dist = eL.distanceTo(s.p); if (s.box) updBox(s, ms, holder.scale.x);
      s.size = s === s0 ? Math.max(xr ? RIDE_XR : RIDE, Math.min(.13, dist * .04)) : Math.min(.13, Math.max(.012, dist * .04));   // the one you ride: true to the ride's scale up close, growing as you move away
      s.model.position.copy(s.p); s.model.quaternion.setFromRotationMatrix(m4.makeBasis(s.X, s.Y, s.Z)); s.model.scale.setScalar(s.size);
      const lh = s === s0 ? s.size * .13 : Math.max(.016, dist * .02);
      s.lab.position.copy(s.p).addScaledVector(s.Y, s.size * .6); s.lab.scale.set(lh * s.lab.userData.asp, lh, 1);
      const na = s.nadir.geometry.attributes.position; na.setXYZ(0, s.p.x, s.p.y, s.p.z); t1.copy(s.Y).multiplyScalar(1.001); na.setXYZ(1, t1.x, t1.y, t1.z); na.needsUpdate = true;
      // the path: one orbit behind (faint) and one ahead (bright), over the turning Earth; redrawn when the satellite has moved
      // about one step of it (a few per frame at most, so fast playback stays smooth)
      const stale = Math.abs(ms - s.tTrack), first = s.tTrack < -1e17;
      if (s.rec && stale > Math.max(15000, s.period / NP) && (first || rebuilt < 3 || s === SAT.sel)) {
        rebuilt++; s.tTrack = ms; const a = s.past.geometry.attributes.position, b = s.next.geometry.attributes.position;
        for (let i = 0; i < NP; i++) { const f = i / (NP - 1);
          if (geoPos(s.rec, ms - s.period * (1 - f), t1)) a.setXYZ(i, t1.x, t1.y, t1.z);
          if (geoPos(s.rec, ms + s.period * f, t2)) b.setXYZ(i, t2.x, t2.y, t2.z); }
        a.needsUpdate = b.needsUpdate = true;
        if (s === SAT.sel) { fillRibbon(ribNext, s.next); fillRibbon(ribPast, s.past); }
      }
    }
    if (SAT.sel && ribNext.visible) {          // ribbon widths are in pixels of the view (each eye's, in VR)
      const vp = xr && r.xr.getCamera().cameras && r.xr.getCamera().cameras[0] && r.xr.getCamera().cameras[0].viewport;
      if (vp) resV.set(vp.z, vp.w); else r.getDrawingBufferSize(resV);
      const k = xr ? 1 : r.getPixelRatio();
      const near = xr ? r.xr.getCamera().near || .1 : cam.near;
      for (const [rb, w] of [[ribNext, 5], [ribPast, 3]]) { const u = rb.material.uniforms; u.uRes.value.copy(resV); u.uW.value = w * k; u.uNear.value = near; }
    }
    if (SAT.card.s && performance.now() - SAT.card.t > 500) { SAT.card.t = performance.now(); cardLive(); }
    // halos: a faint sphere around a satellite a ray or the mouse is on, to show it can be picked
    if (!xr) SAT.hovXR.length = 0;
    const lit = new Set(SAT.hovXR); if (!xr && SAT.hovD) lit.add(SAT.hovD); if (SAT.flashS && performance.now() - SAT.flashT < 700) lit.add(SAT.flashS);
    let hi = 0;
    for (const s of lit) { if (hi >= halos.length || !s.model.visible) continue; const h = halos[hi++];
      h.visible = true; h.position.copy(s.p); h.scale.setScalar(grabR(s, eL.distanceTo(s.p))); h.material.uniforms.uC.value.set(s.c.color).lerp(HALO_W, .35); h.material.uniforms.uK.value = s === s0 ? .45 : 1; }
    for (; hi < halos.length; hi++) halos[hi].visible = false;
  };
  function basis(s, ms) {                      // X the way it flies, Y away from the Earth, Z to its right
    s.Y.copy(s.p).normalize();
    if (!s.rec) t1.copy(P(0, s.c.slot + .05, GEO_R));           // at its station: flying east with the Earth
    else if (!geoPos(s.rec, ms + 2000, t1)) t1.copy(s.p).add(s.X);
    s.X.copy(t1).sub(s.p); s.X.addScaledVector(s.Y, -s.X.dot(s.Y)).normalize(); s.Z.crossVectors(s.X, s.Y);
  }
  // how near a ray must pass to count as on a satellite (Earth radii; dist = how far away it is): a little more than the
  // model, and never less than about 3 degrees, so a hand ray can hold it. The halo shows exactly this reach.
  const grabR = (s, dist) => Math.max(s.size * (s === SAT.riding ? 1 : 1.3), dist * .05);   // (the one you ride is big and close: just its own size)
  const halos = [0, 1, 2].map(() => { const m = new THREE.Mesh(new THREE.SphereGeometry(1, 28, 18), new THREE.ShaderMaterial({ transparent: true, depthWrite: false,
      uniforms: { uC: { value: new THREE.Color() }, uK: { value: 1 } },
      vertexShader: 'varying vec3 vN,vV;void main(){vec4 mv=modelViewMatrix*vec4(position,1.);vN=normalMatrix*normal;vV=-mv.xyz;gl_Position=projectionMatrix*mv;}',
      fragmentShader: 'uniform vec3 uC;uniform float uK;varying vec3 vN,vV;void main(){float f=1.-abs(dot(normalize(vN),normalize(vV)));gl_FragColor=vec4(uC,(.09+.5*f*f)*uK);}' }));
    m.visible = false; m.renderOrder = 4; satG.add(m); return m; });
  const HALO_W = new THREE.Color('#ffffff');
  SAT.flash = s => { SAT.flashS = s; SAT.flashT = performance.now(); };       // a press landed on it: show its halo for a moment
  // the satellite a ray (scene coordinates) points at, if any; ones behind the Earth don't count
  SAT.hit = (o, d) => {
    if (!SAT.on) return null;
    holder.updateMatrixWorld(true); const S = holder.scale.x, oc = t2.copy(o).sub(holder.position), b = oc.dot(d), h = b * b - (oc.lengthSq() - S * S);
    const tEarth = h > 0 && -b - Math.sqrt(h) > 0 ? -b - Math.sqrt(h) : Infinity; let best = null, bs = 1;
    for (const s of SAT.list) { if (!s.model.visible) continue;
      world.localToWorld(t1.copy(s.p)); const t = t1.clone().sub(o).dot(d); if (t <= 0 || t > tEarth) continue;
      const miss = t1.distanceTo(o.clone().addScaledVector(d, t)) / (grabR(s, t / S) * S);
      if (miss < bs) { bs = miss; best = s; SAT.hitT = t; } }
    return best;
  };
  // ---- the card: what the satellite is, what it gives this globe, and its orbit. An HTML card on a screen; in VR a panel
  // beside you that closes when you pinch it (or pull the trigger on it)
  const fmtD = iso => new Date(iso).toLocaleString('en-GB', { timeZone: 'UTC', day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' }) + ' UTC';
  const lonTxt = l => `${Math.abs(l).toFixed(1)}°${l >= 0 ? 'E' : 'W'}`;
  const orbitTxt = s => s.rec ? `Orbit from the element set of ${fmtD(s.c.epoch)} (${s.c.src})` : `Drawn at its station, ${lonTxt(s.c.slot)} on the equator (no orbital elements were found for this date)`;
  const liveTxt = s => { const hkm = (s.p.length() - 1) * 6371, g = Math.atan2(-s.p.z, s.p.x) / D, la = Math.asin(s.p.y / s.p.length()) / D;
    return `Now ${Math.round(hkm).toLocaleString('en-US')} km up, over ${Math.abs(la).toFixed(1)}°${la >= 0 ? 'N' : 'S'} ${lonTxt(g)}`; };
  const card = $('satcard'), ccv = document.createElement('canvas'); ccv.width = 1024; ccv.height = 600;
  const ctex = new THREE.CanvasTexture(ccv); ctex.colorSpace = THREE.SRGBColorSpace;
  const cardMesh = new THREE.Mesh(new THREE.PlaneGeometry(.44, .44 * 600 / 1024), new THREE.MeshBasicMaterial({ map: ctex, transparent: true, depthTest: false, side: THREE.DoubleSide }));
  cardMesh.visible = false; cardMesh.renderOrder = 21; sc.add(cardMesh); SAT.cardMesh = cardMesh;
  SAT.card = { s: null, t: 0 };
  const wrap = (g, text, x, y, w, lh, maxLines) => { const words = text.split(' '); let line = '', n = 0;
    for (const wd of words) { const tst = line ? line + ' ' + wd : wd; if (g.measureText(tst).width > w && line) { g.fillText(line, x, y + n * lh); line = wd; if (++n >= maxLines) return n; } else line = tst; }
    if (line) g.fillText(line, x, y + n++ * lh); return n; };
  function drawCardXR() {
    const s = SAT.card.s, g = ccv.getContext('2d');
    const body = (draw) => {                   // lays the text out (draw false: only measures); -> height used
      const say = draw ? g.fillText.bind(g) : () => {}, wr = (t, y, lh, n) => { const f = g.fillText; if (!draw) g.fillText = () => {}; const k = wrap(g, t, 34, y, 956, lh, n); g.fillText = f; return k; };
      g.textBaseline = 'top'; g.fillStyle = s.c.color; g.font = '700 50px system-ui,sans-serif'; say(s.c.name, 34, 28, 760);
      g.fillStyle = '#8fa6c0'; g.font = '500 26px system-ui,sans-serif'; g.textAlign = 'right'; say('✕  pinch the card to close', 990, 40); g.textAlign = 'left';
      g.fillStyle = '#e6eef8'; g.font = '30px system-ui,sans-serif'; let y = 104 + 40 * wr(s.c.info, 104, 40, 6);
      if (s.c.role) { g.fillStyle = '#ffd27a'; g.font = '600 28px system-ui,sans-serif'; y += 14 + 36 * wr('In this globe: ' + s.c.role, y + 14, 36, 2); }
      if (s.c.img) { g.fillStyle = '#9fe0ff'; g.font = '26px system-ui,sans-serif'; y += 12 + 34 * wr('On the globe: ' + s.c.img.desc, y + 12, 34, 2); }
      g.fillStyle = '#8fa6c0'; g.font = '24px system-ui,sans-serif'; y += 18 + 32 * wr(liveTxt(s) + '  ·  ' + orbitTxt(s), Math.min(y + 18, 520), 32, 2);
      return Math.min(597, y + 26);
    };
    g.clearRect(0, 0, 1024, 600); const h = body(false);
    g.fillStyle = 'rgba(8,16,30,.94)'; g.strokeStyle = s.c.color; g.lineWidth = 5; g.beginPath(); g.roundRect(3, 3, 1018, h - 3, 30); g.fill(); g.stroke();
    body(true); ctex.needsUpdate = true;
  }
  function cardLive() { const s = SAT.card.s; if (!s) return; $('scl').textContent = liveTxt(s); $('scb').hidden = !s.box; $('scb').textContent = boxTxt(s); if (cardMesh.visible) drawCardXR(); }
  SAT.showCard = s => {
    SAT.card.s = s; SAT.card.t = 0;
    card.querySelector('h2').textContent = s.c.name; card.style.setProperty('--sc', s.c.color);
    $('sci').textContent = s.c.info; $('scr').textContent = s.c.role ? 'In this globe: ' + s.c.role : ''; $('scr').hidden = !s.c.role; fillPicLine(s);
    $('sco').textContent = orbitTxt(s); cardLive();
    if (XR.session) {                         // beside you, a little left of straight ahead, facing you
      const c = r.xr.getCamera(), hp = c.getWorldPosition(V()), f = c.getWorldDirection(V()); f.y = 0; if (f.lengthSq() < 1e-6) f.set(0, 0, -1); f.normalize();
      cardMesh.position.copy(hp).addScaledVector(f, .75).addScaledVector(V().crossVectors(f, V(0, 1, 0)), -.42); cardMesh.position.y -= .06; cardMesh.lookAt(hp);
      cardMesh.visible = true; card.hidden = true; drawCardXR();
    } else { card.hidden = false; cardMesh.visible = false; }
    if (panel.visible) drawPanel();
  };
  SAT.hideCard = () => { SAT.card.s = null; card.hidden = true; cardMesh.visible = false; if (panel.visible) drawPanel(); };
  SAT.cardOn = () => !!SAT.card.s;
  SAT.cardHit = (o, d) => { if (!cardMesh.visible) return false; rc.set(o, d); if (!rc.intersectObject(cardMesh, false).length) return false; SAT.hideCard(); return true; };
  $('scx').addEventListener('click', () => SAT.hideCard());
  // riding in VR: how big the scene is around the satellite (metres per Earth radius). 120 = sitting beside it; smaller =
  // further away, down to the whole Earth floating in front of you. The clip planes follow.
  SAT.S = XR_S;
  SAT.setS = v => { SAT.S = Math.min(150, Math.max(.25, v)); const s = SAT.riding; if (!s || !XR.session) return;
    cam.near = Math.max(.01, Math.min(.12, SAT.S * .001)); cam.far = Math.max(200, R * SAT.S * 1.3, (s.p.length() + 2) * SAT.S); };
  SAT.ride = s => {
    if (!s) return; if (SAT.riding === s) { SAT.leave(); return; } if (SAT.riding) SAT.leave();   // twice on the one you ride: leave it
    if (ANIM && AN.playing) AN.toggle();        // the animation timeline runs at hours per second, far too fast to ride along
    satPos(s, SAT.now(), s.p);                  // (its position now, even if it hasn't been drawn yet)
    const xr = !!XR.session; SAT.riding = s; SAT.yaw = new THREE.Quaternion(); SAT.anchor = V(); SAT.select(s);
    if (xr) {                                   // the satellite goes 2.2 m in front of you, a little below eye level, flying the way you face
      const c = r.xr.getCamera(), hp = c.getWorldPosition(V()), f = c.getWorldDirection(V()); f.y = 0; if (f.lengthSq() < 1e-6) f.set(0, 0, -1); f.normalize();
      SAT.anchor.copy(hp).addScaledVector(f, 2.2); SAT.anchor.y -= .45; SAT.yaw.setFromUnitVectors(V(0, 0, -1), f);
      SAT.save = { xr: true, near: cam.near, far: cam.far }; SAT.setS(XR_S);
      panel.position.copy(hp).addScaledVector(f, .5).addScaledVector(V().crossVectors(f, V(0, 1, 0)), .42); panel.position.y -= .42; panel.lookAt(hp);
    } else {
      SAT.save = { pos: cam.position.clone(), min: ctl.minDistance, max: ctl.maxDistance, near: cam.near, pol: ctl.maxPolarAngle };
      // geostationary: the Earth is 36,000 km below and only 17 degrees across, so look down past the satellite at it, and keep
      // the camera above the satellite while you turn around it (the Earth stays in view); scroll out to see all of it
      const high = s.p.length() > 2;
      ctl.minDistance = RIDE * 1.5; ctl.maxDistance = (s.p.length() + SAT.far) * 1.6; cam.near = RIDE * .2; cam.updateProjectionMatrix();   // out past the furthest satellite
      if (high) { ctl.maxPolarAngle = .2; cam.position.set(RIDE * .45, RIDE * 5.4, RIDE * .8); } else cam.position.set(RIDE * 1.2, RIDE * 1.5, RIDE * 4.2);
      ctl.update();
    }
    // seen from orbit, cloud tops and mountains drawn 20x too tall would reach the satellite: show heights true to scale while riding
    const ex = $('oExag'); SAT.save.exag = ex.value; if (+ex.value !== +ex.min) { ex.value = ex.min; ex.dispatchEvent(new Event('input')); }
    $('leave').textContent = `← Leave ${s.c.name}`; $('leave').title = 'Esc, or double-click the satellite, does the same'; $('leave').hidden = xr; SAT.frame(); SAT.showCard(s);
  };
  SAT.leave = () => {
    const sv = SAT.save; if (!SAT.riding) return; SAT.riding = null; $('leave').hidden = true; SAT.hideCard();
    const ex = $('oExag'); if (ex.value !== sv.exag) { ex.value = sv.exag; ex.dispatchEvent(new Event('input')); }
    if (sv.xr) { cam.near = sv.near; cam.far = sv.far; holder.scale.setScalar(XR.scale); XR.placed = false; }
    else { holder.position.set(0, 0, 0); holder.quaternion.identity(); holder.scale.setScalar(1);
      ctl.minDistance = sv.min; ctl.maxDistance = zoomMax(); ctl.maxPolarAngle = sv.pol; cam.near = sv.near; cam.updateProjectionMatrix(); cam.position.copy(sv.pos); ctl.update(); }
    if (panel.visible) drawPanel();
  };
  // a quick pinch or trigger pull in VR: once on a satellite selects it, twice within 0.8 s rides it. On the one you ride:
  // once brings its card back, twice leaves it; twice in empty space while riding leaves too
  SAT.pick = (o, d, pre) => {                  // pre: the satellite the press started on, if the ray has slipped off it since
    if (!SAT.on) return false; const s = SAT.hit(o, d) || pre || null, now = performance.now(), twice = SAT.last && SAT.last.s === s && now - SAT.last.t < 800;
    if (!s && !SAT.riding) return false;
    if (s && !twice) { if (s === SAT.riding) SAT.showCard(s); else SAT.select(s); }
    SAT.last = twice ? null : { s, t: now }; if (twice) { if (s) SAT.ride(s); else SAT.leave(); }
    return true;
  };
  const rcS = new THREE.Raycaster(), ndc = new THREE.Vector2();
  const atScreen = (x, y) => { const b = cv.getBoundingClientRect(); ndc.set((x - b.left) / b.width * 2 - 1, 1 - (y - b.top) / b.height * 2); rcS.setFromCamera(ndc, cam); return SAT.hit(rcS.ray.origin, rcS.ray.direction); };
  // a click (a press that hardly moved) selects what it is on; in empty space it clears the selection (not while riding)
  let down = null;
  const clickAt = (x, y) => { const s = atScreen(x, y); if (s) { if (s === SAT.riding) SAT.showCard(s); else SAT.select(s); } else if (!SAT.riding) SAT.select(null); };
  cv.addEventListener('pointerdown', e => { down = { x: e.clientX, y: e.clientY }; });
  cv.addEventListener('dblclick', e => { if (!XR.session) SAT.ride(atScreen(e.clientX, e.clientY)); });
  let tap0 = null;                              // touch screens: one tap selects, two taps close together go there
  cv.addEventListener('pointerup', e => {
    if (XR.session || !SAT.on || !down || Math.hypot(e.clientX - down.x, e.clientY - down.y) > 6) return;
    if (e.pointerType === 'mouse') return clickAt(e.clientX, e.clientY);
    const n = performance.now();
    if (tap0 && n - tap0.t < 400 && Math.hypot(e.clientX - tap0.x, e.clientY - tap0.y) < 30) { tap0 = null; SAT.ride(atScreen(e.clientX, e.clientY)); }
    else { tap0 = { t: n, x: e.clientX, y: e.clientY }; clickAt(e.clientX, e.clientY); } });
  cv.addEventListener('pointermove', e => { if (e.pointerType !== 'mouse') return; SAT.hovD = !XR.session && SAT.on && !e.buttons ? atScreen(e.clientX, e.clientY) : null; cv.style.cursor = SAT.hovD ? 'pointer' : ''; });
  cv.addEventListener('pointerleave', () => { SAT.hovD = null; cv.style.cursor = ''; });
  $('leave').addEventListener('click', () => SAT.leave());
  addEventListener('keydown', e => { if (e.key === 'Escape') { if (SAT.riding) SAT.leave(); else if (SAT.card.s) SAT.hideCard(); else SAT.select(null); } });
  const satSync = () => { SAT.on = $('oSat').checked; satG.visible = SAT.on; if (!SAT.on) { SAT.leave(); SAT.select(null); } if (panel.visible) drawPanel(); };
  $('oSat').closest('label').hidden = false; $('oSat').addEventListener('change', satSync);
  $('oSat').closest('label').title = 'Paths and positions of ' + SAT.list.map(s => s.c.name).join(', ') + '. Click one to select it, double-click to go there, double-click it again to leave.';
  SAT.far = Math.max(...SAT.list.map(s => s.fixed || s.period > 72e6 ? GEO_R : satPos(s, when.getTime(), bv) ? bv.length() : 1.2)); ctl.maxDistance = zoomMax();
  satSync();
}
window.globe = { SAT, satG, XR, holder, world, panel, BTN, drawPanel, timeSet, SL, TS, AN, sky, zen, starPoint, pickStarXR, cam, ctl, U, FPS, XQ, shells, fpsMesh, BENCH, runBench, benchMesh, hovMesh, r, get clouds() { return clouds; }, get cloudsLite() { return cloudsLite; }, get cloudsXR() { return cloudsXR; }, noiseTex1 };   // handle for debugging in the headset's console

const tmp = new THREE.Vector3(), cpos = new THREE.Vector3(), clock = new THREE.Clock();
r.setAnimationLoop((t, frame) => {
  const dt = Math.min(clock.getDelta(), .1); fpsTick(t);
  if (preQ.length) r.initTexture(preQ.shift());
  if (ANIM || TL48) AN.tick(dt);
  if (XR.session && frame) xrFrame(frame, dt);
  else {
    ctl.update();
    if (pending || (ring.visible && ctl.autoRotate)) pickStar();
    if (tapLabels.length) updateTapLabels();
    if (ring.visible) ring.lookAt(cam.position);
  }
  // star and constellation names fade on the far side of the sky, seen from the viewer (Earth-fixed frame)
  if (XR.session) r.xr.getCamera().getWorldPosition(cpos); else cpos.copy(cam.position);
  world.updateMatrixWorld(); world.worldToLocal(cpos); cpos.normalize();
  for (const s of labels) { tmp.copy(s.position); if (s.parent === sky || s.parent === cons) tmp.applyQuaternion(sky.quaternion); tmp.normalize(); s.material.opacity = Math.max(.12, Math.min(1, (tmp.dot(cpos) + .15) / .5)); }
  SAT.frame();
  const gq = gpuBegin(); r.render(sc, cam); gpuEnd(gq);
});
</script>
<img id="earth" hidden alt="" src="__TEX__"><img id="calpha" hidden alt="" src="__ALPHA__"><img id="cheight" hidden alt="" src="__HEIGHT__"><img id="csoft" hidden alt="" src="__SOFT__"><img id="clight" hidden alt="" src="__LIGHT__"><img id="dmap" hidden alt="" src="__DAYMAP__"><img id="nmap" hidden alt="" src="__NIGHTMAP__">
__FRAMES__
__SATIMGS__
</body></html>"""
page = (page.replace("__TITLE__", html.escape(title)).replace("__SUB__", html.escape(sub))
            .replace("__CFG__", safe(json.dumps(cfg, ensure_ascii=False)))
            .replace("__SKY__", safe(sky)).replace("__SATJS__", (vendor / "satellite.min.js").read_text(encoding="utf-8") if sats else "")
            .replace("__DEMCREDIT__", html.escape(dem_credit)).replace("__DEM__", dem_b64)
            .replace("__FRAMES__", frame_imgs).replace("__SATIMGS__", sat_imgs)
            .replace("__THREE__", "https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.min.js" if cdn == "1" else js(vendor / "three.module.min.js"))
            .replace("__ORBIT__", "https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/controls/OrbitControls.js" if cdn == "1" else js(vendor / "OrbitControls.js"))
            .replace("__TEX__", "data:image/jpeg;base64," + base64.b64encode(raw).decode())
            .replace("__ALPHA__", "data:image/jpeg;base64," + base64.b64encode(alpha_raw).decode() if alpha_raw else "")
            .replace("__HEIGHT__", "data:image/png;base64," + base64.b64encode(height_raw).decode() if height_raw else "")
            .replace("__SOFT__", "data:image/png;base64," + base64.b64encode(soft_shape).decode() if soft_shape else "")
            .replace("__LIGHT__", "data:image/png;base64," + base64.b64encode(soft_light).decode() if soft_light else "")
            .replace("__DAYMAP__", "data:image/jpeg;base64," + base64.b64encode(day_raw).decode() if day_raw else "")
            .replace("__NIGHTMAP__", "data:image/jpeg;base64," + base64.b64encode(lights_raw).decode() if lights_raw else ""))
tmp_out = f"{out}.tmp{os.getpid()}"
Path(tmp_out).write_text(page, encoding="utf-8"); os.replace(tmp_out, out)   # atomic
print(f"wrote {out}  ({len(page)/1e6:.1f} MB, texture {len(raw)/1e6:.1f} MB)")
PY
