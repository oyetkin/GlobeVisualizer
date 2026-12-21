#!/usr/bin/env python3
"""Pictures taken by the globe's satellites, for the page to show on the globe when a satellite is selected.

  ./sat_images.py globe_20250821T1400Z/texture_20250821T1400Z.jpg --tle orbits.json

Writes satimg_<stamp>_<catalog number>.webp (equirectangular, lon -180..180, lat 90..-90; black = no picture) and
satimg_<stamp>.json (what each picture is) next to the texture. package_globe_v2.sh embeds them when it finds them.

Each picture is public and needs no account:
  * Landsat 8 / 9           every Collection 2 Level-2 scene that satellite took that UTC day, whatever the cloud cover:
                            Microsoft Planetary Computer's STAC catalogue and its rendered previews (no account)
  * Sentinel-2A / 2B / 2C   every L2A tile that satellite took that day, whatever the cloud cover: Element 84's Earth
                            Search catalogue and the previews in the public sentinel-cogs bucket on AWS
                            (Fallback for both: NASA HLS via GIBS, cut to each satellite's swath along its SGP4 track;
                            HLS covers land only and misses scenes, so it is used only if the catalogues can't be reached)
  * Terra                   MODIS true colour for that day (NASA GIBS); all of Terra's daytime passes
  * Suomi NPP               VIIRS true colour for that day (NASA GIBS)
  * GOES-East / GOES-West   the full-disk ABI image of that very moment (the MCMIPF file the build downloaded): true
                            colour where the sun is up (red, blue and a synthetic green), 10.3 um infrared at night
  * Himawari-8 / 9          the full-disk AHI 10.4 um infrared image of that moment (NOAA ISatSS tiles on AWS)
  * Meteosat (0 deg, IODC)  their 10.8 um infrared as NOAA's GMGSI global mosaic carries it (8 km), the part of the
                            mosaic nearest each satellite (full-resolution Meteosat data need an EUMETSAT account)
The ISS has no public imager for this. Every step is skipped, never fatal, when its data can't be had.
"""
import argparse, datetime as dt, glob, io, json, math, os, pathlib, re, sys, urllib.parse
import numpy as np
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import build_globe as bg                                     # downloads, cache locks, GOES fixed grid, GMGSI reader

Image.MAX_IMAGE_PIXELS = None
UTC = dt.timezone.utc
GIBS = "https://gibs.earthdata.nasa.gov/wms/epsg4326/best/wms.cgi"
LANDSAT, SENTINEL2 = {39084: "Landsat 8", 49260: "Landsat 9"}, {40697: "Sentinel-2A", 42063: "Sentinel-2B", 60989: "Sentinel-2C"}
GOES, HIMAWARI = {41866: 16, 43226: 17, 51850: 18, 60133: 19}, {40267: 8, 41836: 9}
METEOSAT = {27509: "Meteosat-8", 28912: "Meteosat-9", 38552: "Meteosat-10", 40732: "Meteosat-11"}
TERRA, NPP = 25994, 37849


def grid(W):
    H = W // 2
    lat = 90 - (np.arange(H) + .5) * 180 / H; lon = -180 + (np.arange(W) + .5) * 360 / W
    return np.radians(lat)[:, None] * np.ones((1, W)), np.radians(lon)[None, :] * np.ones((H, 1))


def gibs(layer, day, W, cache, png=False):
    """A whole-Earth GIBS layer for one day, W x W/2, RGB; no data -> black. Cached."""
    path = os.path.join(cache, f"gibs_{layer}_{day}_{W}.png")
    with bg.file_lock(cache, os.path.basename(path)):
        if os.path.exists(path): return np.asarray(Image.open(path).convert("RGB"))
        ts = W // 4; out = Image.new("RGB", (W, W // 2))
        for j, (n, s) in enumerate([(90, 0), (0, -90)]):
            for i, w in enumerate(range(-180, 180, 90)):
                q = {"SERVICE": "WMS", "REQUEST": "GetMap", "VERSION": "1.1.1", "LAYERS": layer, "STYLES": "", "SRS": "EPSG:4326",
                     "BBOX": f"{w},{s},{w + 90},{n}", "WIDTH": ts, "HEIGHT": ts, "FORMAT": "image/png" if png else "image/jpeg",
                     "TRANSPARENT": "TRUE" if png else "FALSE", "TIME": day}
                data = bg.http_get(GIBS + "?" + urllib.parse.urlencode(q))
                im = Image.open(io.BytesIO(data))
                if im.mode in ("RGBA", "LA", "P"):
                    im = im.convert("RGBA"); bgd = Image.new("RGBA", im.size, (0, 0, 0, 255)); bgd.alpha_composite(im); im = bgd
                out.paste(im.convert("RGB"), (i * ts, j * ts))
        out.save(bg.tmp_name(path) + ".png"); os.replace(bg.tmp_name(path) + ".png", path)
        print(f"   GIBS {layer} {day} -> {os.path.basename(path)}")
        return np.asarray(out)


PC_STAC = "https://planetarycomputer.microsoft.com/api/stac/v1/search"
E84_STAC = "https://earth-search.aws.element84.com/v1/search"


def stac_search(url, body):
    """All items of a STAC search (follows 'next' links)."""
    import urllib.request
    if "datetime" in body and "/" in body["datetime"] and not body.get("_window"):
        # a day at a time is too much for one paged search (paging stops early): ask three hours at a time
        a0 = dt.datetime.fromisoformat(body["datetime"].split("/")[0].replace("Z", "+00:00")); out = {}
        for k in range(8):
            w0, w1 = a0 + dt.timedelta(hours=3 * k), a0 + dt.timedelta(hours=3 * k + 3, seconds=-1)
            for it in stac_search(url, dict(body, datetime=f"{w0:%Y-%m-%dT%H:%M:%SZ}/{w1:%Y-%m-%dT%H:%M:%SZ}", _window=1)): out[it["id"]] = it
        return list(out.values())
    body = {k: v for k, v in body.items() if k != "_window"}
    items, u, b = [], url, dict(body)
    for _ in range(400):
        r = urllib.request.Request(u, data=json.dumps(b).encode(), headers={"Content-Type": "application/json", "User-Agent": "GlobeVisualizer"})
        for k in range(4):                               # catalogues answer 502 now and then under load: wait and ask again
            try: j = json.load(urllib.request.urlopen(r, timeout=120)); break
            except Exception:
                if k == 3: raise
                import time; time.sleep(5 * (k + 1))
        items += j.get("features", [])
        nxt = [l for l in j.get("links", []) if l.get("rel") == "next"]
        if not nxt or not j.get("features"): break
        u = nxt[0]["href"]; b = nxt[0].get("body", b)
    return items


def scene_mosaic(items, W, cache, preview_url, extent, tag):
    """Paste each scene's preview into a W x W/2 equirectangular picture (later scenes over earlier ones where they overlap).
    preview_url(item) -> URL of a north-up preview covering the scene's projected extent; extent(item) -> (epsg, x0, y0, x1, y1)."""
    from concurrent.futures import ThreadPoolExecutor
    from pyproj import Transformer
    H = W // 2; out = np.zeros((H, W, 3), np.uint8); d = os.path.join(cache, "scenes", tag); os.makedirs(d, exist_ok=True)
    def get(it):
        p = os.path.join(d, re.sub(r"[^\w.-]", "_", it["id"]) + ".jpg")
        if not os.path.exists(p):
            for k in range(3):
                try: data = bg.http_get(preview_url(it)); break
                except Exception:
                    if k == 2: return None
            with open(p + ".part", "wb") as f: f.write(data)
            os.replace(p + ".part", p)
        return p
    with ThreadPoolExecutor(12) as ex: paths = list(ex.map(get, items))
    tr = {}
    for it, p in sorted(zip(items, paths), key=lambda z: z[0]["properties"].get("datetime", "")):
        if not p: continue
        try: im = np.asarray(Image.open(p).convert("RGB"))
        except Exception: continue
        epsg, x0, y0, x1, y1 = extent(it); h, w = im.shape[:2]
        t = tr.get(epsg) or tr.setdefault(epsg, Transformer.from_crs(4326, epsg, always_xy=True))
        w_, s_, e_, n_ = it["bbox"]
        for lo, hi in ([(w_, e_)] if w_ <= e_ else [(w_, 180), (-180, e_)]):
            c0, c1 = max(0, int((lo + 180) / 360 * W)), min(W, int(math.ceil((hi + 180) / 360 * W)))
            r0, r1 = max(0, int((90 - n_) / 180 * H)), min(H, int(math.ceil((90 - s_) / 180 * H)))
            if c1 <= c0 or r1 <= r0: continue
            lon = -180 + (np.arange(c0, c1) + .5) * 360 / W; lat = 90 - (np.arange(r0, r1) + .5) * 180 / H
            LO, LA = np.meshgrid(lon, lat); X, Y = t.transform(LO, LA)
            col = ((X - x0) / (x1 - x0) * w).astype(int); row = ((y0 - Y) / (y0 - y1) * h).astype(int)
            ok = (col >= 0) & (col < w) & (row >= 0) & (row < h)
            px = np.zeros(LO.shape + (3,), np.uint8); px[ok] = im[row[ok], col[ok]]
            ok &= px.max(axis=2) > 8                     # the preview's black fill around the scene: not data
            blk = out[r0:r1, c0:c1]; blk[ok] = px[ok]
    import cv2                                           # close the hairline seams between neighbouring scenes
    have = (out.max(axis=2) > 8).astype(np.uint8)
    seam = (cv2.morphologyEx(have, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8)) > 0) & (have == 0)
    if seam.any(): out[seam] = cv2.dilate(out, np.ones((3, 3), np.uint8))[seam]
    return out, sum(1 for p in paths if p)


def landsat_mosaic(platform, day, W, cache):
    items = stac_search(PC_STAC, {"collections": ["landsat-c2-l2"], "datetime": f"{day}T00:00:00Z/{day}T23:59:59Z", "limit": 1000,
                                  "query": {"platform": {"eq": platform}}})
    def url(it): return it["assets"]["rendered_preview"]["href"].replace("/preview.png?", "/preview.jpg?") + "&max_size=384"
    def ext(it):
        pr = it["properties"]; (a, _, x0, _, e, y0), (rows, cols) = pr["proj:transform"][:6], pr["proj:shape"]
        return pr["proj:epsg"], x0, y0, x0 + a * cols, y0 + e * rows
    return scene_mosaic(items, W, cache, url, ext, f"{platform}_{day}") + (len(items),)


def s2_mosaic(platform, day, W, cache):
    items = stac_search(E84_STAC, {"collections": ["sentinel-2-l2a"], "datetime": f"{day}T00:00:00Z/{day}T23:59:59Z", "limit": 200,
                                   "query": {"platform": {"eq": platform}}})
    best = {}                                            # one per tile: the latest processing (…_0_L2A, …_1_L2A)
    for it in items:
        k = re.sub(r"_\d+_L2A$", "", it["id"])
        if k not in best or it["id"] > best[k]["id"]: best[k] = it
    items = list(best.values())
    def url(it): return it["assets"]["thumbnail"]["href"]
    def ext(it):
        a = it["assets"]["visual"]; (px, _, x0, _, e, y0), (rows, cols) = a["proj:transform"][:6], a["proj:shape"]
        pr = it["properties"]; epsg = pr.get("proj:epsg") or int(str(pr.get("proj:code", "")).split(":")[-1])
        return epsg, x0, y0, x0 + px * cols, y0 + e * rows
    return scene_mosaic(items, W, cache, url, ext, f"{platform}_{day}") + (len(items),)


def swath_mask(l1, l2, day, W, half_km):
    """Pixels within half_km of the satellite's daytime ground track over the UTC day `day` (SGP4, every 5 s)."""
    import cv2
    from sgp4.api import Satrec, jday
    sat = Satrec.twoline2rv(l1, l2); H = W // 2
    m = np.zeros((H, W), np.uint8)
    t0 = dt.datetime.fromisoformat(day).replace(tzinfo=UTC)
    for k in range(0, 86400, 5):
        t = t0 + dt.timedelta(seconds=k)
        jd, fr = jday(t.year, t.month, t.day, t.hour, t.minute, t.second)
        e, r, _ = sat.sgp4(jd, fr)
        if e: continue
        gmst = (280.46061837 + 360.98564736629 * (jd + fr - 2451545.0)) % 360
        lon = (math.degrees(math.atan2(r[1], r[0])) - gmst + 540) % 360 - 180
        lat = math.degrees(math.atan2(r[2], math.hypot(r[0], r[1])))       # geocentric; the swath margin covers the difference
        dec, slon = bg.sun_subpoint(t)
        if math.sin(math.radians(lat)) * math.sin(math.radians(dec)) + math.cos(math.radians(lat)) * math.cos(math.radians(dec)) * math.cos(math.radians(lon - slon)) < -0.05:
            continue                                     # night: the imagers aren't taking pictures
        x, y = (lon + 180) / 360 * W, (90 - lat) / 180 * H
        ry = half_km / 111.2 / 180 * H; rx = ry / max(math.cos(math.radians(lat)), .05)
        for dx in (-W, 0, W):
            cv2.ellipse(m, (int(round((x + dx) * 4)), int(round(y * 4))), (int(rx * 4) + 1, int(ry * 4) + 1), 0, 0, 360, 255, -1, shift=2)
    return m > 0


class SweepYGrid(bg.FixedGrid):
    """Himawari / Meteosat fixed grid (sweep axis y), x/y in radians given directly."""
    def __init__(self, x, y, lon0, a=bg.A_WGS, b=bg.B_WGS, h=35785831.0):
        self.a, self.b, self.H, self.lon0, self.x, self.y = a, b, h + a, math.radians(lon0), x, y

    def project(self, lat, lon, h=0.0):
        e2 = 1 - (self.b / self.a) ** 2
        sl, cl = np.sin(lat), np.cos(lat)
        N = self.a / np.sqrt(1 - e2 * sl * sl); dl = lon - self.lon0
        X = (N + h) * cl * np.cos(dl); Y = (N + h) * cl * np.sin(dl); Z = (N * (1 - e2) + h) * sl
        sx, sy, sz = self.H - X, -Y, Z
        n = np.sqrt(sx * sx + sy * sy + sz * sz)
        cz = (cl * np.cos(dl) * sx + cl * np.sin(dl) * sy - sl * sz) / n
        xs = np.arctan(-sy / sx); ys = np.arcsin(sz / n)
        col = (xs - self.x[0]) / (self.x[1] - self.x[0]); row = (ys - self.y[0]) / (self.y[1] - self.y[0])
        bad = ~(cz > 0)
        return np.where(bad, -10.0, row), np.where(bad, -10.0, col), np.where(bad, np.nan, cz)


def ir_grey(bt):
    """Brightness temperature (K) -> grey: cold cloud tops white, warm surfaces dark (never quite black)."""
    return 0.12 + 0.88 * np.clip((295 - bt) / 95, 0, 1) ** 1.2


def sun_cos(LAT, LON, t):
    dec, slon = map(math.radians, bg.sun_subpoint(t))
    return np.sin(LAT) * math.sin(dec) + np.cos(LAT) * math.cos(dec) * np.cos(LON - slon)


def goes_image(sat, t, cache, W):
    pat = os.path.join(cache, f"OR_ABI-L2-MCMIPF-M6_G{sat}_s{t:%Y%j%H%M}*.nc")
    files = sorted(glob.glob(pat)) or sorted(glob.glob(os.path.join(cache, f"OR_ABI-L2-MCMIPF-M*_G{sat}_s{t:%Y%j%H}*.nc")))
    if not files: print(f"   GOES-{sat}: no MCMIPF file for {t:%Y-%m-%d %H:%M} in the cache"); return None
    ds = bg.open_nc(files[0]); g = bg.FixedGrid(ds)
    LAT, LON = grid(W)
    row, col, cz = g.project(LAT, LON)
    bands = {b: bg.bilinear(bg.field(ds[f"CMI_C{b:02d}"].values), row, col) for b in (1, 2, 3, 13)}; ds.close()
    R, B, N = (np.clip(np.nan_to_num(bands[b]), 0, 1) for b in (2, 1, 3))
    G = np.clip(0.45 * R + 0.1 * N + 0.45 * B, 0, 1)
    tc = np.clip(np.stack([R, G, B], -1) * 1.08, 0, 1) ** (1 / 2.2)
    ir = ir_grey(np.nan_to_num(bands[13], nan=300))[..., None] * np.ones(3)
    day = bg.smoothstep(-0.05, 0.12, sun_cos(LAT, LON, t))[..., None]
    img = tc * day + ir * (1 - day)
    img[~np.isfinite(cz)] = 0
    return img, os.path.basename(files[0])


def himawari_image(n, t, cache, W):
    bucket = f"noaa-himawari{n}"; slot = t.replace(minute=t.minute // 10 * 10, second=0, microsecond=0)
    pre = f"AHI-L2-FLDK-ISatSS/{slot:%Y/%m/%d/%H%M}/"
    d = os.path.join(cache, "isatss", f"h{n}_{slot:%Y%m%d%H%M}"); os.makedirs(d, exist_ok=True)
    keys = [k for k in bg.s3_list(bucket, pre)[0] if "-M1C13-T" in k]
    if not keys: print(f"   Himawari-{n}: no band-13 tiles for {slot:%Y-%m-%d %H:%M}"); return None
    full = np.full((5500, 5500), np.nan, np.float32); x = y = None
    import netCDF4
    for k in keys:
        p = os.path.join(d, k.rsplit("/", 1)[1])
        if not os.path.exists(p): bg.download(f"https://{bucket}.s3.amazonaws.com/{k}", p)
        with netCDF4.Dataset(p) as ds:
            r0, c0 = int(ds.tile_row_offset), int(ds.tile_column_offset)
            v = ds["Sectorized_CMI"][:].astype(np.float32).filled(np.nan)
            full[r0:r0 + v.shape[0], c0:c0 + v.shape[1]] = v
            if x is None:
                rows, cols = int(ds.product_rows), int(ds.product_columns)
                xs = np.asarray(ds["x"][:], np.float64) * 1e-6; ys = np.asarray(ds["y"][:], np.float64) * 1e-6
                dxr, dyr = xs[1] - xs[0], ys[1] - ys[0]
                x = xs[0] + (np.arange(cols) - c0) * dxr; y = ys[0] + (np.arange(rows) - r0) * dyr
                lon0 = float(ds["fixedgrid_projection"].longitude_of_projection_origin)
    g = SweepYGrid(x, y, lon0)
    LAT, LON = grid(W)
    row, col, cz = g.project(LAT, LON)
    bt = bg.bilinear(bg.field(full), row, col)
    img = ir_grey(np.nan_to_num(bt, nan=300))[..., None] * np.ones(3)
    img[~np.isfinite(cz) | ~np.isfinite(bt)] = 0
    return img, f"{len(keys)} tiles of {pre}"


def meteosat_image(name, lon0, t, cache, W, gmgsi_path, others):
    """The GMGSI mosaic where this satellite is the nearest geostationary one (within its view)."""
    m = bg.GMGSI(gmgsi_path)
    LAT, LON = grid(W)
    bt, w = m.bt(np.degrees(LAT), np.degrees(LON))
    def gc(l0): return np.arccos(np.clip(np.cos(LAT) * np.cos(LON - math.radians(l0)), -1, 1))
    mine = gc(lon0); near = np.ones_like(mine, bool)
    for o in others: near &= mine <= gc(o)
    zone = near & (mine < math.radians(72)) & np.isfinite(bt) & (w > 0)
    img = ir_grey(np.nan_to_num(bt, nan=300))[..., None] * np.ones(3)
    img[~zone] = 0
    return img, os.path.basename(gmgsi_path)


def save(img, path, q=80):
    """WebP (about a third smaller than JPEG here; every browser with WebGL2 reads it)."""
    a = (np.clip(img, 0, 1) * 255 + .5).astype(np.uint8) if img.dtype != np.uint8 else img
    Image.fromarray(a).save(bg.tmp_name(path) + ".webp", "WEBP", quality=q, method=4); os.replace(bg.tmp_name(path) + ".webp", path)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("texture", help="texture_<stamp>.jpg of a build (its folder gets the pictures)")
    ap.add_argument("--tle", required=True, help="orbital elements as satellites.py saves them (JSON)")
    ap.add_argument("--cache", default=os.environ.get("GLOBE_CACHE") or str(HERE / "cache"))
    ap.add_argument("--width", type=int, default=4096, help="width of the whole-disk and whole-day pictures (default 4096)")
    ap.add_argument("--strip-width", type=int, default=8192, help="width of the Landsat / Sentinel-2 pictures (default 8192)")
    a = ap.parse_args()
    tex = pathlib.Path(a.texture); stamp = re.search(r"(\d{8}T\d{4}Z)", tex.name).group(1)
    t = dt.datetime.strptime(stamp, "%Y%m%dT%H%MZ").replace(tzinfo=UTC); day = f"{t:%Y-%m-%d}"; ds_ = f"{t.day} {t:%b %Y}"
    sats = {r["id"]: r for r in json.load(open(a.tle)) if r.get("l1")}
    out, index = tex.parent, {}
    def put(i, img, desc, src, W, q=80):
        p = out / f"satimg_{stamp}_{i}.webp"; save(img, str(p), q)
        index[str(i)] = {"file": p.name, "desc": desc, "source": src, "width": W}
        print(f"   {sats[i]['name'] if i in sats else i}: {desc} -> {p.name} ({p.stat().st_size / 1e6:.1f} MB)")
    print(f"Satellite pictures for {t:%Y-%m-%d %H:%M} UTC")
    for group, layer, half, sensor, mosaic, plat in ((LANDSAT, "HLS_L30_Nadir_BRDF_Adjusted_Reflectance", 100, "OLI", landsat_mosaic, lambda n: n.lower().replace(" ", "-")),
                                                     (SENTINEL2, "HLS_S30_Nadir_BRDF_Adjusted_Reflectance", 152, "MSI", s2_mosaic, lambda n: n.lower())):
        ids = [i for i in group if i in sats]
        if not ids: continue
        done = set()
        for i in ids:                                    # every scene of the day, any cloud cover, from the public catalogues
            try:
                img, got, n = mosaic(plat(group[i]), day, a.strip_width, a.cache)
                if got == 0: print(f"   {group[i]}: no scenes in the catalogue for {day}"); continue
                src = ("Landsat Collection 2 Level-2, Microsoft Planetary Computer" if group is LANDSAT
                       else "Sentinel-2 L2A, Element 84 Earth Search (AWS sentinel-cogs)")
                put(i, img, f"{group[i]}: all {got} {'scenes' if group is LANDSAT else 'tiles'} it took on {ds_} (UTC), any cloud cover", src, a.strip_width)
                done.add(i)
            except Exception as e: print(f"   {group[i]}: catalogue skipped ({e})")
        ids = [i for i in ids if i not in done]
        if not ids: continue
        try:
            base = gibs(layer, day, a.strip_width, a.cache, png=True)
            for i in ids:
                m = swath_mask(sats[i]["l1"], sats[i]["l2"], day, a.strip_width, half)
                img = np.where(m[..., None], base, 0).astype(np.uint8)
                if (img.max(2) > 8).mean() < 1e-5: print(f"   {group[i]}: no {layer[:7]} scenes on its own track that day"); continue
                put(i, img, f"{group[i]} {sensor} scenes from {ds_} (UTC), cut to its own swath",
                    f"NASA HLS {layer[4:7]} via NASA GIBS ({layer}), swath from its orbital elements", a.strip_width)
        except Exception as e: print(f"   {layer}: skipped ({e})")
    for i, layer, desc in ((TERRA, "MODIS_Terra_CorrectedReflectance_TrueColor", f"Terra MODIS true colour, its daytime passes of {ds_} (UTC)"),
                           (NPP, "VIIRS_SNPP_CorrectedReflectance_TrueColor", f"Suomi NPP VIIRS true colour, its daytime passes of {ds_} (UTC)")):
        if i not in sats: continue
        try: put(i, gibs(layer, day, a.width, a.cache), desc, f"NASA GIBS ({layer})", a.width, q=72)
        except Exception as e: print(f"   {layer}: skipped ({e})")
    for i, n in GOES.items():
        if i not in sats: continue
        try:
            r = goes_image(n, t, a.cache, a.width)
            if r: put(i, r[0], f"GOES-{n} full disk at {t:%H:%M} UTC: true colour by day, 10.3 \u00b5m infrared by night", f"NOAA GOES-{n} ABI L2 MCMIPF, bands 1, 2, 3 and 13", a.width)
        except Exception as e: print(f"   GOES-{n}: skipped ({e})")
    for i, n in HIMAWARI.items():
        if i not in sats: continue
        try:
            r = himawari_image(n, t, a.cache, a.width)
            if r: put(i, r[0], f"Himawari-{n} full disk at {t:%H:%M} UTC, 10.4 \u00b5m infrared", "NOAA's AHI band-13 tiles (ISatSS) on AWS", a.width)
        except Exception as e: print(f"   Himawari-{n}: skipped ({e})")
    gm = sorted(glob.glob(os.path.join(a.cache, f"GMGSI_{t:%Y%m%d%H}*")))
    geo_lons = {r["id"]: r["slot"] for r in json.load(open(a.tle)) if r.get("slot") is not None}
    for i, name in METEOSAT.items():
        if i not in sats or not gm: continue
        try:
            others = [v for k, v in geo_lons.items() if k != i]
            r = meteosat_image(name, geo_lons[i], t, a.cache, a.width, gm[0], others)
            put(i, r[0], f"{name} 10.8 \u00b5m infrared at {t:%H:%M} UTC, as NOAA's GMGSI mosaic carries it (8 km)",
                f"NOAA GMGSI global infrared mosaic ({r[1]}); full-resolution Meteosat data need an EUMETSAT account", a.width)
        except Exception as e: print(f"   {name}: skipped ({e})")
    p = out / f"satimg_{stamp}.json"; p.write_text(json.dumps(index, indent=1)); print(f"wrote {p} ({len(index)} pictures)")


if __name__ == "__main__":
    main()
