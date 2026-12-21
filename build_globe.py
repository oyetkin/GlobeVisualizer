#!/usr/bin/env python3
"""
build_globe.py - whole-Earth textures for one moment from geostationary satellites:
a ground layer, a separate CLOUD layer (opacity + cloud-top height for 3D), and a combined
texture, plus a standalone spinnable globe HTML (combined texture embedded).

Default moment: 2023-12-17 21:00 CST (Dallas) = 2023-12-18 03:00 UTC.

Sources (all public, no account, anonymous HTTPS):
  Imagery / infrared brightness temperature
    * GOES-East + GOES-West ABI L2 MCMIPF full disk, band 13 (10.3 um), 2 km
    * NOAA GMGSI global longwave-IR mosaic (~8 km, hourly, 72.7S-72.7N)
  Clouds (official NOAA products where they exist for that time)
    * GOES-East / GOES-West ABI L2 ACMF cloud probability (2 km) + ACHAF cloud-top height (10 km)
    * Himawari-8/9 AHI L2 NOAA enterprise cloud mask (CloudProbability) + height (CldTopHght), 2 km
      (only the two needed fields are fetched, by parallel byte-range reads of the HDF5 chunks)
  Clouds everywhere else (Europe/Africa/Indian Ocean, gaps in the official record)
    * derived from IR brightness temperature + NOAA GFS model: cloudy where the IR temperature is
      well below the model's surface (skin) temperature (over sunlit land the cooler 2 m air temperature,
      so hot deserts don't read as cloud); cloud-top height where the GFS temperature
      profile matches the IR temperature
  Base maps: NASA GIBS Blue Marble (day) + Black Marble (night lights)
Satellites are chosen by date: GOES-East = GOES-16 until 2025-04-07, then GOES-19;
GOES-West = GOES-17 until 2023-01-04, then GOES-18; Himawari-8 until 2022-12-13, then Himawari-9.

Parallax: geostationary satellites see high clouds displaced away from the sub-satellite point.
With known heights, clouds are moved back to where they really are.

Usage:
  python3 -m pip install numpy scipy xarray netCDF4 pillow certifi h5py eccodes
  ./build_globe.py --dallas "2023-12-17 21:00"       # any major city: local time there
  ./build_globe.py --seattle "2026-12-14 10:00"
  ./build_globe.py --izmir "2026-12-14 18:30"       # also --new-york, --san-francisco, --foca ...
  ./build_globe.py --city "Timbuktu" --local "2026-12-14 12:00"   # anything OpenStreetMap knows
  ./build_globe.py --utc 2024-07-04T18:00 --width 4096
  ./build_globe.py --offline                     # reuse the cache only
Outputs (in --out, default ./globe_<stamp>/):
  texture_<stamp>.jpg       combined (ground + clouds), equirectangular lon -180..180, lat 90..-90
  ground_<stamp>.jpg        ground only (day/night, city lights)
  cloudalpha_<stamp>.jpg    cloud opacity, greyscale
  cloudheight_<stamp>.png   cloud-top height, greyscale 0..255 = 0..20 km (half resolution)
  daymap_<stamp>.jpg        the daytime base map alone, lights_<stamp>.jpg city lights (half resolution): for the
                            page's 48-hour playback, which moves day and night
  layers_<stamp>.json       metadata (sun position, sources, height scale)
  globe_<stamp>.html        simple viewer with the combined texture embedded
"""
import argparse, base64, concurrent.futures as cf, contextlib, datetime as dt, html, io, json, math, os, re, ssl, sys, time
import urllib.request, zlib
from urllib.parse import urlencode
from zoneinfo import ZoneInfo

import numpy as np
from PIL import Image

try:
    import xarray as xr
except ImportError:
    sys.exit("needs xarray + netCDF4:  python3 -m pip install xarray netCDF4")
from scipy.ndimage import map_coordinates, gaussian_filter, zoom

UTC = dt.timezone.utc
Image.MAX_IMAGE_PIXELS = None
UA = {"User-Agent": "build_globe.py"}
GIBS = "https://gibs.earthdata.nasa.gov/wms/epsg4326/best/wms.cgi"
ZMAX = 20000.0          # metres represented by 255 in the height PNG


def _have(mod):
    try:
        __import__(mod); return True
    except Exception:
        return False


NC_ENGINES = [e for e, m in (("netcdf4", "netCDF4"), ("h5netcdf", "h5netcdf")) if _have(m)]


def open_nc(path):
    """Open netCDF choosing the engine from the file's magic bytes and what is installed."""
    with open(path, "rb") as f:
        magic = f.read(8)
    if magic.startswith(b"CDF"):
        engines = (["netcdf4"] if "netcdf4" in NC_ENGINES else []) + ["scipy"]
    elif magic.startswith(b"\x89HDF"):
        engines = NC_ENGINES
        if not engines:
            raise RuntimeError(f"{os.path.basename(path)} is netCDF-4/HDF5; install a reader into THIS python:\n"
                               f"      {sys.executable} -m pip install netCDF4")
    else:
        raise RuntimeError(f"{os.path.basename(path)} is not netCDF (starts {magic!r}) - delete it from the cache and rerun")
    err = None
    for e in engines:
        try:
            return xr.open_dataset(path, engine=e, mask_and_scale=True)
        except Exception as ex:
            err = ex
    raise err


def _ssl_context():
    """python.org Python on macOS ships without root certificates; prefer certifi's bundle."""
    try:
        import certifi
        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        return ssl.create_default_context()


SSL_CTX = _ssl_context()


# ============================================================================= safe concurrent use
# Several builds may run at once in the same folder (different terminals). Rules:
#  * every file is written under a unique temporary name and renamed into place (atomic), so nobody
#    ever reads a half-written file;
#  * fetching a cache file happens under a per-file lock, so a second build waits for the first one's
#    download instead of fetching (or corrupting) it again;
#  * rendering one output folder happens under a lock, so two builds of the same moment don't collide.
@contextlib.contextmanager
def file_lock(folder, name):
    os.makedirs(os.path.join(folder, ".locks"), exist_ok=True)
    f = open(os.path.join(folder, ".locks", re.sub(r"[^A-Za-z0-9._-]", "_", name) + ".lock"), "a+")
    try:
        try:
            import fcntl
        except ImportError:            # Windows: no advisory locks; atomic renames still protect files
            fcntl = None
        if fcntl:
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                print(f"   waiting for another build that is fetching/writing {name} ...", flush=True)
                fcntl.flock(f, fcntl.LOCK_EX)
        yield
    finally:
        f.close()                      # closing releases the lock


def tmp_name(path):
    """Unique temporary name in the same folder that keeps the extension (np.save, PIL rely on it)."""
    root, ext = os.path.splitext(path)
    return f"{root}.tmp{os.getpid()}{ext}"


def cached(cache, pred):
    """Finished cache files matching pred (never .part downloads or .tmp files of another build)."""
    return sorted(f for f in os.listdir(cache)
                  if pred(f) and not f.endswith(".part") and ".tmp" not in f and not f.startswith("."))


# ============================================================================= network helpers
def http_get(url, tries=3, headers=None):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={**UA, **(headers or {})})
            with urllib.request.urlopen(req, timeout=120, context=SSL_CTX) as r:
                return r.read()
        except Exception as e:
            if i == tries - 1:
                if "CERTIFICATE_VERIFY_FAILED" in str(e):
                    print("   SSL certificates missing: run  python3 -m pip install certifi  (or, for python.org Python on\n"
                          "   macOS, run  '/Applications/Python 3.X/Install Certificates.command')")
                raise
            time.sleep(2 * (i + 1))


def download(url, path):
    """Download to path. Completed files are reused; an interrupted download (.part) is resumed.
    Runs under a per-file lock, so parallel builds never download or write the same file twice."""
    with file_lock(os.path.dirname(path) or ".", os.path.basename(path)):
        return _download(url, path)


def _download(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        print(f"   cached  {os.path.basename(path)}"); return path
    part = path + ".part"
    have = os.path.getsize(part) if os.path.exists(part) else 0
    hdrs = dict(UA)
    if have: hdrs["Range"] = f"bytes={have}-"
    print(f"   get     {url}" + (f"  (resuming at {have/1e6:.1f} MB)" if have else ""))
    with urllib.request.urlopen(urllib.request.Request(url, headers=hdrs), timeout=300, context=SSL_CTX) as r:
        if have and r.status != 206:
            have = 0
        total = have + int(r.headers.get("Content-Length") or 0); got = have
        with open(part, "ab" if have else "wb") as f:
            while True:
                b = r.read(1 << 20)
                if not b: break
                f.write(b); got += len(b)
                if total: print(f"\r   {got/1e6:7.1f} / {total/1e6:.1f} MB", end="", flush=True)
        print()
    if total and got < total:
        raise IOError(f"incomplete download ({got} of {total} bytes) - rerun to resume")
    os.replace(part, path)
    return path


def s3_list(bucket, prefix, delimiter=None, max_pages=60):
    """Anonymous S3 ListObjectsV2 over HTTPS. Returns (keys, common_prefixes)."""
    keys, prefixes, token = [], [], None
    for _ in range(max_pages):
        q = {"list-type": "2", "prefix": prefix}
        if delimiter: q["delimiter"] = delimiter
        if token: q["continuation-token"] = token
        xml = http_get(f"https://{bucket}.s3.amazonaws.com/?" + urlencode(q)).decode()
        keys += [html.unescape(k) for k in re.findall(r"<Key>([^<]+)</Key>", xml)]
        prefixes += [html.unescape(p) for p in re.findall(r"<CommonPrefixes><Prefix>([^<]+)</Prefix>", xml)]
        m = re.search(r"<NextContinuationToken>([^<]+)</NextContinuationToken>", xml)
        if not m: break
        token = html.unescape(m.group(1))
    return keys, prefixes


class HTTPRangeFile(io.RawIOBase):
    """Read-only, seekable file over HTTP range requests (enough for h5py to read metadata)."""
    def __init__(self, url, block=1 << 20):
        self.url, self.block, self.pos, self.cache = url, block, 0, {}
        req = urllib.request.Request(url, method="HEAD", headers=UA)
        with urllib.request.urlopen(req, timeout=60, context=SSL_CTX) as r:
            self.size = int(r.headers["Content-Length"])
    def readable(self): return True
    def seekable(self): return True
    def tell(self): return self.pos
    def seek(self, off, whence=0):
        self.pos = off if whence == 0 else self.pos + off if whence == 1 else self.size + off
        return self.pos
    def _blk(self, i):
        if i not in self.cache:
            a = i * self.block; b = min(self.size, a + self.block) - 1
            self.cache[i] = http_get(self.url, headers={"Range": f"bytes={a}-{b}"})
            if len(self.cache) > 48: self.cache.pop(next(iter(self.cache)))
        return self.cache[i]
    def readinto(self, buf):
        n = max(0, min(len(buf), self.size - self.pos)); got = 0
        while got < n:
            i, o = divmod(self.pos + got, self.block); blk = self._blk(i)
            k = min(n - got, len(blk) - o); buf[got:got + k] = blk[o:o + k]; got += k
        self.pos += n
        return n


def h5_read_vars(url, names, workers=16):
    """Fetch whole datasets from a remote HDF5 file: metadata via h5py, chunks in parallel by byte range."""
    import h5py
    plan = {}
    with h5py.File(HTTPRangeFile(url), "r") as h:
        for n in names:
            d = h[n]; dc = d.id
            plan[n] = (d.shape, d.dtype, d.chunks, d._filters,
                       [dc.get_chunk_info(i) for i in range(dc.get_num_chunks())])
    out = {}
    for n, (shape, dtype, chunks, filt, info) in plan.items():
        arr = np.full(shape, -999, dtype)
        with cf.ThreadPoolExecutor(workers) as ex:
            blobs = list(ex.map(lambda c: http_get(url, headers={"Range": f"bytes={c.byte_offset}-{c.byte_offset + c.size - 1}"}), info))
        for c, b in zip(info, blobs):
            raw = zlib.decompress(b) if "gzip" in filt else b
            if "shuffle" in filt:
                it = np.dtype(dtype).itemsize
                raw = np.frombuffer(raw, np.uint8).reshape(it, -1).T.tobytes()
            blk = np.frombuffer(raw, dtype).reshape(chunks)
            sl = tuple(slice(o, min(o + s, S)) for o, s, S in zip(c.chunk_offset, chunks, shape))
            arr[sl] = blk[tuple(slice(0, x.stop - x.start) for x in sl)]
        out[n] = arr
    return out


# ============================================================================= finding files
def scan_start(key):
    m = re.search(r"_s(\d{4})(\d{3})(\d{2})(\d{2})(\d{2})", key)
    if not m: return None
    y, j, hh, mm, ss = map(int, m.groups())
    return dt.datetime(y, 1, 1, tzinfo=UTC) + dt.timedelta(days=j - 1, hours=hh, minutes=mm, seconds=ss)


def find_goes(bucket, product, t, tol_min=15):
    keys = []
    for tt in (t, t - dt.timedelta(hours=1)):
        keys += s3_list(bucket, f"{product}/{tt:%Y}/{tt:%j}/{tt:%H}/")[0]
    cands = [(abs((scan_start(k) - t).total_seconds()), k) for k in keys if scan_start(k)]
    cands = [c for c in cands if c[0] <= tol_min * 60]
    return min(cands)[1] if cands else None


def goes_satellites(t):
    east = "16" if t < dt.datetime(2025, 4, 7, 15, tzinfo=UTC) else "19"
    west = "17" if t < dt.datetime(2023, 1, 4, 18, tzinfo=UTC) else "18"
    return [east, west]


def himawari_number(t):
    return "9" if t >= dt.datetime(2022, 12, 13, 5, tzinfo=UTC) else "8"


def find_gmgsi(t):
    bucket = "noaa-gmgsi-pds"
    _, tops = s3_list(bucket, "", "/")
    lw = [p for p in tops if re.search(r"LW|LIR", p, re.I)]
    stamps = [t.strftime("%Y%m%d%H")]
    for p in lw:
        for sub in (t.strftime("%Y/%m/%d/%H/"), t.strftime("%Y/%m/%d/")):
            keys, _ = s3_list(bucket, p + sub, max_pages=20)
            hits = [k for k in keys if any(s in os.path.basename(k) for s in stamps)]
            if hits:
                return bucket, sorted(hits)[0]
    raise FileNotFoundError(f"no GMGSI longwave file for {t:%Y-%m-%d %H}Z")


# ============================================================================= geometry helpers
def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def view_weight(cz):
    """Trust a geostationary pixel less as the satellite elevation drops; zero below ~6 deg."""
    return np.where(np.isfinite(cz), smoothstep(0.10, 0.40, cz) * np.clip(cz, 0, 1), 0.0)


def sun_subpoint(t):
    """Sub-solar lat/lon (deg), Astronomical Almanac low-precision formulas (~0.01 deg)."""
    n = (t - dt.datetime(2000, 1, 1, 12, tzinfo=UTC)).total_seconds() / 86400.0
    L = math.radians((280.460 + 0.9856474 * n) % 360)
    g = math.radians((357.528 + 0.9856003 * n) % 360)
    lam = L + math.radians(1.915) * math.sin(g) + math.radians(0.020) * math.sin(2 * g)
    eps = math.radians(23.439 - 4e-7 * n)
    dec = math.asin(math.sin(eps) * math.sin(lam))
    ra = math.atan2(math.cos(eps) * math.sin(lam), math.cos(lam))
    gmst = math.radians((280.46061837 + 360.98564736629 * n) % 360)
    return math.degrees(dec), (math.degrees(ra - gmst) + 180) % 360 - 180


A_WGS, B_WGS = 6378137.0, 6356752.31414
E2 = 1 - (B_WGS / A_WGS) ** 2


class FixedGrid:
    """GOES-R ABI fixed grid: geodetic lat/lon (+ height above the ellipsoid) -> image row/col."""
    def __init__(self, ds):
        p = ds["goes_imager_projection"].attrs
        self.a = float(p["semi_major_axis"]); self.b = float(p["semi_minor_axis"])
        self.H = float(p["perspective_point_height"]) + self.a
        self.lon0 = math.radians(float(p["longitude_of_projection_origin"]))
        self.x = ds["x"].values.astype(np.float64); self.y = ds["y"].values.astype(np.float64)

    def project(self, lat, lon, h=0.0):
        e2 = 1 - (self.b / self.a) ** 2
        sl, cl = np.sin(lat), np.cos(lat)
        N = self.a / np.sqrt(1 - e2 * sl * sl)
        dl = lon - self.lon0
        X = (N + h) * cl * np.cos(dl); Y = (N + h) * cl * np.sin(dl); Z = (N * (1 - e2) + h) * sl
        sx, sy, sz = self.H - X, -Y, Z
        n = np.sqrt(sx * sx + sy * sy + sz * sz)
        cz = (cl * np.cos(dl) * sx + cl * np.sin(dl) * sy - sl * sz) / n
        xs = np.arcsin(-sy / n); ys = np.arctan(sz / sx)
        col = (xs - self.x[0]) / (self.x[1] - self.x[0]); row = (ys - self.y[0]) / (self.y[1] - self.y[0])
        bad = ~(cz > 0)
        row = np.where(bad, -10.0, row); col = np.where(bad, -10.0, col)
        return row, col, np.where(bad, np.nan, cz)


def field(arr):
    """(values with NaN->0, validity) pair for validity-aware bilinear sampling."""
    a = np.asarray(arr, np.float32)
    ok = np.isfinite(a)
    return np.where(ok, a, 0).astype(np.float32), ok.astype(np.float32)


def bilinear(f, row, col):
    vals, valid = f
    c = np.stack([row.ravel(), col.ravel()])
    v = map_coordinates(valid, c, order=1, cval=0, prefilter=False).reshape(row.shape)
    b = map_coordinates(vals, c, order=1, cval=0, prefilter=False).reshape(row.shape)
    return np.where(v > 0.5, b / np.maximum(v, 1e-6), np.nan)


# ============================================================================= GFS (model profiles)
class GFS:
    """Surface (skin) temperature and a BT->cloud-top-height lookup table from a GFS analysis/forecast."""
    LEVELS = [1000, 975, 950, 925, 900, 850, 800, 750, 700, 650, 600, 550, 500, 450, 400, 350, 300, 250, 200, 150, 100]

    def __init__(self, t, cache, offline=False):
        cyc = t.replace(minute=0, second=0, microsecond=0)
        cyc = cyc.replace(hour=cyc.hour // 6 * 6)
        fh = int(round((t - cyc).total_seconds() / 3600))
        self.label = f"GFS {cyc:%Y-%m-%d %H}Z +{fh}h"
        path = os.path.join(cache, f"gfs_{cyc:%Y%m%d%H}_f{fh:03d}_1p00_v2.grib2")   # v2: + land mask, 2 m temperature
        with file_lock(cache, os.path.basename(path)):
            self._fetch(cyc, fh, path, offline)
        self._load(path)

    def _fetch(self, cyc, fh, path, offline):
        if not os.path.exists(path):
            if offline: raise FileNotFoundError("GFS not cached")
            base = f"https://noaa-gfs-bdp-pds.s3.amazonaws.com/gfs.{cyc:%Y%m%d}/{cyc:%H}/atmos/gfs.t{cyc:%H}z.pgrb2.1p00.f{fh:03d}"
            idx = http_get(base + ".idx").decode().splitlines()
            ent = [l.split(":") for l in idx]; offs = [int(e[1]) for e in ent]
            want = lambda v, l: (v in ("TMP", "HGT") and (l == "surface" or (re.fullmatch(r"\d+ mb", l) and int(l.split()[0]) in self.LEVELS))) \
                or (v == "TMP" and l == "2 m above ground") or (v == "LAND" and l == "surface")
            rngs = [(offs[i], offs[i + 1] - 1 if i + 1 < len(offs) else None) for i, e in enumerate(ent) if want(e[3], e[4])]
            with cf.ThreadPoolExecutor(8) as ex:
                parts = list(ex.map(lambda r: http_get(base, headers={"Range": f"bytes={r[0]}-{'' if r[1] is None else r[1]}"}), rngs))
            tmp = tmp_name(path); open(tmp, "wb").write(b"".join(parts)); os.replace(tmp, path)
            print(f"   get     {self.label} ({len(parts)} fields, {sum(map(len, parts))/1e6:.1f} MB)")
        else:
            print(f"   cached  {os.path.basename(path)}")

    def _load(self, path):
        import eccodes
        T, Z, sfc = {}, {}, {}
        with open(path, "rb") as f:
            while (g := eccodes.codes_grib_new_from_file(f)) is not None:
                sn = eccodes.codes_get(g, "shortName"); lt = eccodes.codes_get(g, "typeOfLevel"); lv = eccodes.codes_get(g, "level")
                ni, nj = eccodes.codes_get(g, "Ni"), eccodes.codes_get(g, "Nj")
                v = eccodes.codes_get_values(g).reshape(nj, ni).astype(np.float32)
                if lt == "isobaricInhPa": (T if sn == "t" else Z)[lv] = v
                elif sn == "t": sfc["t"] = v
                elif sn == "2t": sfc["t2m"] = v
                elif sn == "lsm": sfc["land"] = v
                elif sn in ("orog", "gh", "z"): sfc["orog"] = v
                eccodes.codes_release(g)
        lv = [l for l in self.LEVELS if l in T and l in Z]
        pad = lambda a: np.concatenate([a, a[..., :1]], axis=-1)       # wrap 360 -> 0
        self.tsfc = pad(sfc["t"]); self.orog = pad(sfc.get("orog", np.zeros_like(sfc["t"])))
        self.t2m = pad(sfc.get("t2m", sfc["t"])); self.land = pad(sfc.get("land", np.zeros_like(sfc["t"])))
        Tl = np.stack([pad(T[l]) for l in lv]); Zl = np.stack([pad(Z[l]) for l in lv])
        # lookup table: height for BT bins 170..330 K at every grid cell
        self.bt0, self.nb = 170.0, 161
        nj, ni = self.tsfc.shape
        Tf, Zf = Tl.reshape(len(lv), -1), Zl.reshape(len(lv), -1)
        o, ts = self.orog.ravel(), self.tsfc.ravel()
        above = Zf > o[None]
        lut = np.empty((self.nb, nj * ni), np.float32)
        idx = np.arange(nj * ni)
        for i in range(self.nb):
            b = self.bt0 + i
            cond = (Tf <= b) & above
            k = np.argmax(cond, axis=0); has = cond[k, idx]
            km = np.maximum(k - 1, 0); lowok = (k > 0) & above[km, idx]
            T0 = np.where(lowok, Tf[km, idx], ts); Z0 = np.where(lowok, Zf[km, idx], o)
            T1, Z1 = Tf[k, idx], Zf[k, idx]
            f = np.clip((T0 - b) / np.maximum(T0 - T1, 1e-3), 0, 1)
            z = Z0 + f * (Z1 - Z0)
            lut[i] = np.where(has, z, np.where(b < Tf[-1], Zf[-1], o))
        self.lut = lut.reshape(self.nb, nj, ni)
        print(f"   {self.label}: {len(lv)} levels, skin T {self.tsfc.min():.0f}-{self.tsfc.max():.0f} K")

    def _rc(self, LAT, LON):
        return (90.0 - LAT), (LON % 360.0)

    def surface_temp(self, LAT, LON):
        r, c = self._rc(LAT, LON)
        return map_coordinates(self.tsfc, [r.ravel(), c.ravel()], order=1, mode="nearest").reshape(LAT.shape)

    def reference_temp(self, LAT, LON, csz):
        """Clear-sky reference for derived clouds: the skin temperature, except over land in daylight, where
        sun-baked ground (deserts: skin 330-345 K) is far hotter than the air and than what the satellite
        sees, so the cooler 2 m air temperature is used. Without this, clear Sahara/Arabia read as cloud."""
        r, c = self._rc(LAT, LON)
        rc = [r.ravel(), c.ravel()]
        ts = map_coordinates(self.tsfc, rc, order=1, mode="nearest").reshape(LAT.shape)
        t2 = map_coordinates(self.t2m, rc, order=1, mode="nearest").reshape(LAT.shape)
        land = map_coordinates(self.land, rc, order=1, mode="nearest").reshape(LAT.shape)
        dayland = smoothstep(0.3, 0.7, land) * smoothstep(0.0, 0.10, csz)      # soft at coasts and dawn/dusk
        return ts + dayland * (np.minimum(ts, t2) - ts)

    def height(self, bt, LAT, LON):
        r, c = self._rc(LAT, LON)
        b = np.clip(np.nan_to_num(bt, nan=330.0) - self.bt0, 0, self.nb - 1)
        z = map_coordinates(self.lut, [b.ravel(), r.ravel(), c.ravel()], order=1, mode="nearest").reshape(LAT.shape)
        return np.where(np.isfinite(bt), z, np.nan)


def derived_cloud(bt, tsfc, a, b):
    """Cloud probability from how far the IR temperature sits below the surface (skin) temperature."""
    return np.where(np.isfinite(bt), smoothstep(a, b, tsfc - bt), np.nan)


def fallback_tsfc(LAT):
    return 300.0 - 45.0 * (np.abs(LAT) / 90.0) ** 2


# ============================================================================= sources
class ABIBT:
    """ABI MCMIPF band-13 brightness temperature (also used for derived clouds where no official product)."""
    def __init__(self, path, sat):
        ds = open_nc(path); self.g = FixedGrid(ds)
        self.f = field(ds["CMI_C13"].values); ds.close()
        self.name, self.sat = f"GOES-{sat} band 13", sat

    def bt(self, LATr, LONr, h=0.0):
        row, col, cz = self.g.project(LATr, LONr, h)
        return bilinear(self.f, row, col), view_weight(cz)


class ABICloud:
    """Official GOES ABI cloud probability (ACMF) + cloud-top height (ACHAF), parallax-corrected."""
    def __init__(self, acm, acha, sat):
        ds = open_nc(acm); self.gm = FixedGrid(ds)
        var = "Cloud_Probabilities" if "Cloud_Probabilities" in ds else "BCM"
        self.pm = field(ds[var].values); ds.close()
        ds = open_nc(acha); self.gh = FixedGrid(ds); self.hm = field(ds["HT"].values); ds.close()
        self.name = f"GOES-{sat} ACM+ACHA (official)"

    def sample(self, LATr, LONr):
        h = 0.0
        for _ in range(2):                       # find the height that projects to this ground point
            row, col, _ = self.gh.project(LATr, LONr, h)
            h = np.nan_to_num(bilinear(self.hm, row, col))
        row, col, cz = self.gm.project(LATr, LONr, h)
        p = bilinear(self.pm, row, col)
        row, col, _ = self.gh.project(LATr, LONr, h)
        z = bilinear(self.hm, row, col)
        return p, z, view_weight(cz)


class GMGSI:
    """NOAA GMGSI global IR mosaic (lat/lon grid), McIDAS counts -> K."""
    def __init__(self, path, invert=False):
        ds = open_nc(path)
        names = list(ds.variables)
        latn = next(n for n in names if n.lower().startswith("lat")); lonn = next(n for n in names if n.lower().startswith("lon"))
        var = max([v for v in ds.data_vars if ds[v].squeeze().ndim == 2 and v not in (latn, lonn)], key=lambda v: ds[v].size)
        vals = ds[var].squeeze().values.astype(np.float32)
        lat = np.asarray(ds[latn].squeeze().values, np.float64); lon = np.asarray(ds[lonn].squeeze().values, np.float64)
        # decide by the values, not the units label: GMGSI v3 files say units="K" but hold 0-255 counts
        lname = str(ds[var].attrs.get("long_name", "")).lower()
        lo, hi = np.nanpercentile(vals, [0.5, 99.5])
        if lo > 150 and hi < 350 and "0-255" not in lname:
            bt = vals
        else:
            c = 255 - vals if invert else vals
            bt = np.where(c <= 176, 330 - c / 2, 418 - c).astype(np.float32)
        lon = (lon + 180) % 360 - 180
        if lat.ndim == 2:
            lat, lon = lat[:, 0], lon[0, :]
        self.f = field(bt); self.lat1, self.lon1 = lat, lon
        self.lo_, self.lc_ = np.argsort(lat), np.argsort(lon)
        self.latmax = float(np.nanmax(np.abs(lat)))
        self.name = "GMGSI global IR"; ds.close()

    def bt(self, LAT, LON):
        fr = np.interp(LAT, self.lat1[self.lo_], self.lo_.astype(float), left=np.nan, right=np.nan)
        fc = np.interp(LON, self.lon1[self.lc_], self.lc_.astype(float), period=360)
        ok = np.isfinite(fr)
        b = bilinear(self.f, np.where(ok, fr, -10), fc)
        w = np.where(np.isfinite(b), smoothstep(self.latmax, self.latmax - 6, np.abs(LAT)), 0.0)
        return b, w


class HimawariCloud:
    """Himawari AHI L2 (NOAA enterprise) cloud probability + height, splatted onto the target grid."""
    def __init__(self, t, cache, W, H, offline=False):
        n = himawari_number(t)
        bucket = f"noaa-himawari{n}"; slot = t.replace(minute=t.minute // 10 * 10, second=0, microsecond=0)
        tag = f"h{n}_{slot:%Y%m%d%H%M}"
        fp, fz, fg = (os.path.join(cache, f"himawari_{tag}_{k}.npy") for k in ("prob", "height", "x"))
        fgeo = os.path.join(cache, f"himawari{n}_geometry.npz")
        with file_lock(cache, f"himawari_{tag}"), file_lock(cache, os.path.basename(fgeo)):
            self._fetch(n, bucket, slot, fp, fz, fgeo, offline)
        self.name = f"Himawari-{n} CMSK+CHGT (official)"
        self.W, self.H = W, H
        with np.load(fgeo) as g:
            self._splat(np.load(fp), np.load(fz), g["lat"], g["lon"], 140.7)

    def _fetch(self, n, bucket, slot, fp, fz, fgeo, offline):
        def save(path, arr):
            tmp = tmp_name(path); np.save(tmp, arr); os.replace(tmp, path)
        if not (os.path.exists(fp) and os.path.exists(fz) and os.path.exists(fgeo)):
            if offline: raise FileNotFoundError("Himawari cloud fields not cached")
            keys = s3_list(bucket, f"AHI-L2-FLDK-Clouds/{slot:%Y/%m/%d/%H%M}/")[0]
            cm = next((k for k in keys if "/AHI-CMSK_" in k), None); ch = next((k for k in keys if "/AHI-CHGT_" in k), None)
            if not (cm and ch): raise FileNotFoundError(f"no Himawari-{n} L2 cloud files for {slot:%Y-%m-%d %H:%M}Z")
            url = f"https://{bucket}.s3.amazonaws.com/"
            t0 = time.time()
            if not os.path.exists(fp):
                p = h5_read_vars(url + cm, ["CloudProbability"])["CloudProbability"]
                save(fp, np.where(p < 0, 255, np.round(np.clip(p, 0, 1) * 250)).astype(np.uint8))
            if not os.path.exists(fz):
                z = h5_read_vars(url + ch, ["CldTopHght"])["CldTopHght"]
                save(fz, np.where(z < 0, 65535, np.clip(z, 0, 65000)).astype(np.uint16))
            if not os.path.exists(fgeo):
                g = h5_read_vars(url + cm, ["Latitude", "Longitude"])
                tmp = tmp_name(fgeo); np.savez(tmp, lat=g["Latitude"], lon=g["Longitude"]); os.replace(tmp, fgeo)
            print(f"   get     Himawari-{n} L2 cloud probability + height ({time.time()-t0:.0f} s, byte-range reads)")
        else:
            print(f"   cached  Himawari-{n} L2 cloud fields {slot:%Y-%m-%d %H:%M}Z")

    def _splat(self, P, Zc, LAT, LON, lon0deg):
        """Drop every satellite pixel (moved to its parallax-corrected position) into the target grid.
        float32 accumulators and one blur at a time keep peak memory near 1.5 GB at 8192 px."""
        W, H = self.W, self.H
        keys = ("n", "w", "wp", "wz", "wzz")
        acc = {k: np.zeros(W * H, np.float32) for k in keys}
        S0 = A_WGS + 35785863.0
        lon0 = math.radians(lon0deg)
        for r0 in range(0, LAT.shape[0], 250):
            la = LAT[r0:r0 + 250].astype(np.float64); lo = LON[r0:r0 + 250].astype(np.float64)
            p = P[r0:r0 + 250]; z = Zc[r0:r0 + 250]
            ok = (la > -900) & (p != 255)
            la, lo, p, z = np.radians(la[ok]), np.radians(lo[ok]), p[ok] / 250.0, z[ok].astype(np.float64)
            zok = z != 65535; z = np.where(zok, z, 0.0)
            sl, cl = np.sin(la), np.cos(la); dl = lo - lon0
            N = A_WGS / np.sqrt(1 - E2 * sl * sl)
            X, Y, Zz = N * cl * np.cos(dl), N * cl * np.sin(dl), N * (1 - E2) * sl
            un = np.sqrt((X - S0) ** 2 + Y * Y + Zz * Zz)
            ux, uy, uz = (X - S0) / un, Y / un, Zz / un          # new arrays: X, Y, Zz must stay intact
            cz = -(cl * np.cos(dl) * ux + cl * np.sin(dl) * uy + sl * uz)
            w = view_weight(cz)
            # parallax: the cloud top lies on the line of sight, z metres above the ground -> move toward satellite
            d = z / np.maximum(cz, 0.05)
            Xt, Yt, Zt = X - d * ux, Y - d * uy, Zz - d * uz
            lat_t = np.arctan2(Zt, (1 - E2) * np.hypot(Xt, Yt)); lon_t = np.arctan2(Yt, Xt) + lon0
            col = (np.floor((np.degrees(lon_t) + 180) / 360 * W).astype(np.int64)) % W
            row = np.clip(np.floor((90 - np.degrees(lat_t)) / 180 * H).astype(np.int64), 0, H - 1)
            ix = row * W + col
            wz = w * p * zok
            for k, wt in (("n", None), ("w", w), ("wp", w * p), ("wz", wz), ("wzz", wz * z)):
                acc[k] += np.bincount(ix, wt, W * H).astype(np.float32)
        del P, Zc, LAT, LON
        # light blur; where the satellite pixels are coarser than the grid (disk edge) a wider one fills holes
        n = acc.pop("n").reshape(H, W)
        n1 = gaussian_filter(n, 0.6, mode=("nearest", "wrap")); n2 = gaussian_filter(n, 2.5, mode=("nearest", "wrap")); del n
        use1 = n1 > 0.3
        n = np.where(use1, n1, n2); del n1, n2
        def blur(k):
            a = acc.pop(k).reshape(H, W)
            b = gaussian_filter(a, 0.6, mode=("nearest", "wrap"))
            np.copyto(b, gaussian_filter(a, 2.5, mode=("nearest", "wrap")), where=~use1)
            return b
        w = blur("w")
        self.Wt = np.where(n > 0.02, w / np.maximum(n, 1e-9), 0.0).astype(np.float32); del n   # mean view weight
        wp = blur("wp"); self.P = np.where(w > 1e-4, wp / np.maximum(w, 1e-9), np.nan).astype(np.float32); del wp, w
        wz = blur("wz"); wzz = blur("wzz")
        self.Z = np.where(wz > 1e-4, wzz / np.maximum(wz, 1e-9), np.nan).astype(np.float32); del wz, wzz

    def rows(self, r0, r1):
        return self.P[r0:r1], self.Z[r0:r1], self.Wt[r0:r1]


# ============================================================================= base maps
def gibs_map(layers, W, H, cache, tag, time_=None):
    with file_lock(cache, f"{tag}_{W}.jpg"):
        return _gibs_map(layers, W, H, cache, tag, time_)


def _gibs_map(layers, W, H, cache, tag, time_=None):
    path = os.path.join(cache, f"{tag}_{W}.jpg")
    if os.path.exists(path):
        print(f"   cached  {os.path.basename(path)}"); return np.asarray(Image.open(path).convert("RGB"))
    bigger = sorted((int(m.group(1)), f) for f in os.listdir(cache)
                    if (m := re.fullmatch(rf"{tag}_(\d+)\.jpg", f)) and int(m.group(1)) > W)
    if bigger:
        f = bigger[0][1]; print(f"   cached  {f} (downscaled to {W})")
        return np.asarray(Image.open(os.path.join(cache, f)).convert("RGB").resize((W, H), Image.LANCZOS))
    ts = W // 4
    for layer in layers:
        try:
            out = Image.new("RGB", (W, H))
            for j, (n, s) in enumerate([(90, 0), (0, -90)]):
                for i, w in enumerate(range(-180, 180, 90)):
                    q = {"SERVICE": "WMS", "REQUEST": "GetMap", "VERSION": "1.1.1", "LAYERS": layer, "STYLES": "",
                         "SRS": "EPSG:4326", "BBOX": f"{w},{s},{w+90},{n}", "WIDTH": ts, "HEIGHT": ts, "FORMAT": "image/jpeg"}
                    if time_: q["TIME"] = time_
                    data = http_get(GIBS + "?" + urlencode(q))
                    if data[:3] != b"\xff\xd8\xff": raise ValueError(data[:200].decode(errors="replace"))
                    out.paste(Image.open(io.BytesIO(data)).convert("RGB"), (i * ts, j * ts))
            tmp = tmp_name(path); out.save(tmp, quality=92); os.replace(tmp, path)
            print(f"   GIBS {layer} -> {os.path.basename(path)}")
            return np.asarray(out)
        except Exception as e:
            print(f"   GIBS {layer} failed: {str(e)[:120]}")
    return None


# ============================================================================= html (simple viewer)
HTML = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>__TITLE__</title>
<style>html,body{margin:0;height:100%;background:#000;color:#cfd8e3;font:14px system-ui,sans-serif;overflow:hidden}
#c{position:fixed;inset:0;width:100%;height:100%;display:block}#cap{position:fixed;left:14px;bottom:12px;pointer-events:none;text-shadow:0 1px 3px #000}
#cap b{font-size:17px;color:#fff}#ui{position:fixed;right:12px;top:12px;display:flex;gap:6px}
button{background:#1d3a5c;color:#fff;border:0;border-radius:6px;padding:8px 12px;cursor:pointer}</style></head>
<body><canvas id="c"></canvas>
<div id="cap"><b>__TITLE__</b><br>__SUB__</div>
<div id="ui"><button id="spin">Pause</button><button id="dal">__CITY__</button></div>
<script type="importmap">{"imports":{"three":"https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js",
"three/addons/":"https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/"}}</script>
<script type="module">
import * as THREE from 'three';import {OrbitControls} from 'three/addons/controls/OrbitControls.js';
const r=new THREE.WebGLRenderer({canvas:document.getElementById('c'),antialias:true});r.setPixelRatio(Math.min(devicePixelRatio,2));
const sc=new THREE.Scene(),cam=new THREE.PerspectiveCamera(35,1,.01,100);cam.position.set(0,.5,3.6);
const ctl=new OrbitControls(cam,r.domElement);ctl.enableDamping=true;ctl.enablePan=false;ctl.minDistance=1.25;ctl.maxDistance=10;ctl.autoRotate=true;ctl.autoRotateSpeed=.5;
const tex=new THREE.TextureLoader().load('__SRC__');tex.colorSpace=THREE.SRGBColorSpace;tex.anisotropy=r.capabilities.getMaxAnisotropy();
sc.add(new THREE.Mesh(new THREE.SphereGeometry(1,256,128),new THREE.MeshBasicMaterial({map:tex})));
function rs(){r.setSize(innerWidth,innerHeight,false);cam.aspect=innerWidth/innerHeight;cam.updateProjectionMatrix()}addEventListener('resize',rs);rs();
(function f(){ctl.update();r.render(sc,cam);requestAnimationFrame(f)})();
const sp=document.getElementById('spin');sp.onclick=()=>{ctl.autoRotate=!ctl.autoRotate;sp.textContent=ctl.autoRotate?'Pause':'Spin'};
document.getElementById('dal').onclick=()=>{const la=__LAT__*Math.PI/180,lo=__LON__*Math.PI/180,d=cam.position.length();
cam.position.set(Math.cos(la)*Math.cos(lo)*d,Math.sin(la)*d,-Math.cos(la)*Math.sin(lo)*d);ctl.autoRotate=false;sp.textContent='Spin'};
</script></body></html>"""


def write_html(path, jpg_bytes, title, sub, city):
    src = "data:image/jpeg;base64," + base64.b64encode(jpg_bytes).decode()
    with open(path, "w", encoding="utf-8") as f:
        f.write(HTML.replace("__TITLE__", title).replace("__SUB__", sub).replace("__SRC__", src)
                .replace("__CITY__", html.escape(city["label"])).replace("__LAT__", str(city["lat"])).replace("__LON__", str(city["lon"])))


# ============================================================================= main
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
                                 allow_abbrev=False)   # so --la, --rio ... are cities, not abbreviations
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--utc", help="UTC time YYYY-MM-DDTHH:MM (default 2023-12-18T03:00)")
    g.add_argument("--dallas", help="Dallas local time 'YYYY-MM-DD HH:MM'")
    g.add_argument("--city", help="city name; give its local time with --local (or use --<city> \"time\")")
    ap.add_argument("--local", help="local time 'YYYY-MM-DD HH:MM' in --city")
    ap.add_argument("--width", type=int, default=8192, help="texture width (height = width/2), multiple of 4")
    ap.add_argument("--cache", default=os.environ.get("GLOBE_CACHE", os.path.join(os.path.dirname(os.path.abspath(__file__)), "cache")),
                    help="download cache (default: cache/ next to this script, or $GLOBE_CACHE)")
    ap.add_argument("--out", default=None)
    ap.add_argument("--force", action="store_true", help="re-render even if identical outputs exist")
    ap.add_argument("--offline", action="store_true", help="use only files already in the cache")
    ap.add_argument("--no-official", action="store_true", help="ignore official cloud products (derive everything)")
    ap.add_argument("--no-goes-imagery", action="store_true", help="skip the 250-300 MB GOES MCMIPF downloads")
    ap.add_argument("--gmgsi-invert", action="store_true", help="flip GMGSI count sense if clouds look inverted")
    ap.add_argument("--cloud-dt", default="0,14", help="derived clouds: K below surface temp for 0%%,100%% probability "
                    "(0,14 matched NOAA's official GOES-16 cloud mask on 85%% of pixels)")
    ap.add_argument("--quality", type=int, default=90)
    a, extra = ap.parse_known_args()

    # --<city> "YYYY-MM-DD HH:MM"  (e.g. --seattle, --izmir, --new-york): local time in that city
    city_name, local = (a.city, a.local) if a.city else (("Dallas", a.dallas) if a.dallas else (None, None))
    while extra:
        tok = extra.pop(0)
        if not tok.startswith("--") or len(tok) < 4:
            ap.error(f"unrecognized argument: {tok}")
        name, _, val = tok[2:].partition("=")
        if not val:
            if not extra: ap.error(f"--{name} needs a local time, e.g. --{name} \"2026-12-14 10:00\"")
            val = extra.pop(0)
        if city_name or a.utc: ap.error("give only one time: --utc, --city/--local, or a single --<city>")
        city_name, local = name, val
    city = None
    if city_name:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import cities
        try:
            city = cities.lookup(city_name, online=not a.offline)
        except LookupError as e:
            ap.error(f"{e}. Unknown option or city? Use --city NAME --local TIME, or --utc.")
        if not local: ap.error(f"give the local time in {city['label']}: --local \"YYYY-MM-DD HH:MM\"")
        if not city["tz"]:
            ap.error(f"no time zone known for {city['label']} - use --utc, or: {sys.executable} -m pip install timezonefinder")
        try:
            lt = dt.datetime.strptime(local.strip(), "%Y-%m-%d %H:%M")
        except ValueError:
            ap.error(f"time for {city['label']} must look like \"2026-12-14 10:00\" (got {local!r})")
        t = lt.replace(tzinfo=ZoneInfo(city["tz"])).astimezone(UTC)
    else:
        t = dt.datetime.strptime(a.utc or "2023-12-18T03:00", "%Y-%m-%dT%H:%M").replace(tzinfo=UTC)
        city = {"label": "Dallas", "lat": 32.7767, "lon": -96.7970, "tz": "America/Chicago", "source": "default"}
    W = a.width - a.width % 4; H = W // 2
    stamp = t.strftime("%Y%m%dT%H%MZ")
    out = a.out or f"globe_{stamp}"
    os.makedirs(a.cache, exist_ok=True); os.makedirs(out, exist_ok=True)
    ctime = t.astimezone(ZoneInfo(city["tz"]))
    dta, dtb = (float(x) for x in a.cloud_dt.split(","))
    if not NC_ENGINES:
        print(f"WARNING: no netCDF-4 reader in {sys.executable}; GOES files cannot be read.\n"
              f"         fix:  {sys.executable} -m pip install netCDF4")
    print(f"Target {t:%Y-%m-%d %H:%M} UTC  ({city['label']} {ctime:%Y-%m-%d %H:%M %Z})  -> {W}x{H}")
    print(f"Cache  {os.path.abspath(a.cache)}")

    paths = {"texture": os.path.join(out, f"texture_{stamp}.jpg"), "ground": os.path.join(out, f"ground_{stamp}.jpg"),
             "alpha": os.path.join(out, f"cloudalpha_{stamp}.jpg"), "height": os.path.join(out, f"cloudheight_{stamp}.png"),
             "meta": os.path.join(out, f"layers_{stamp}.json"), "html": os.path.join(out, f"globe_{stamp}.html"),
             "daymap": os.path.join(out, f"daymap_{stamp}.jpg"), "lights": os.path.join(out, f"lights_{stamp}.jpg")}
    settings = {"width": W, "quality": a.quality, "no_official": a.no_official, "no_goes_imagery": a.no_goes_imagery,
                "gmgsi_invert": a.gmgsi_invert, "cloud_dt": [dta, dtb], "script_mtime": int(os.path.getmtime(os.path.abspath(__file__)))}

    def report():
        """Tell a calling packager exactly what THIS build produced (no guessing from file dates)."""
        rf = os.environ.get("GLOBE_RESULT")
        if rf:
            with open(rf, "w", encoding="utf-8") as f:
                json.dump({"texture": os.path.abspath(paths["texture"]), "stamp": stamp,
                           "city": {k: city[k] for k in ("label", "lat", "lon", "tz")}}, f)

    # one build at a time per output folder (same UTC moment from two terminals): the second one waits,
    # then finds the layers up to date. The lock is held until this process exits.
    hold = contextlib.ExitStack(); hold.enter_context(file_lock(out, "render"))
    try:
        old = json.load(open(paths["meta"]))
    except Exception:
        old = None
    if not a.force and old and old.get("settings") == settings and all(os.path.exists(paths[k]) for k in ("texture", "ground", "alpha", "height")):
        print(f"Layers up to date in {out}/  (same settings; --force to re-render)")
        report()
        return

    east, west = goes_satellites(t)
    bt_sources, cloud_sources = [], []

    # ---- GOES imagery (band 13 brightness temperature)
    if not a.no_goes_imagery:
        print("GOES ABI imagery (band 13)")
        for sat in (east, west):
            b = f"noaa-goes{sat}"
            local = cached(a.cache, lambda f: f.startswith("OR_ABI-L2-MCMIPF") and f"_G{sat}_" in f and f"_s{t:%Y%j%H}" in f)
            try:
                if local:
                    p = os.path.join(a.cache, local[0]); print(f"   cached  {local[0]}")
                elif a.offline:
                    print(f"   GOES-{sat}: nothing cached"); continue
                else:
                    k = find_goes(b, "ABI-L2-MCMIPF", t)
                    if not k: print(f"   GOES-{sat}: no imagery near this time"); continue
                    p = download(f"https://{b}.s3.amazonaws.com/{k}", os.path.join(a.cache, os.path.basename(k)))
                bt_sources.append(ABIBT(p, sat))
            except Exception as e:
                print(f"   GOES-{sat} imagery unavailable: {e}")

    # ---- GMGSI global IR
    print("GMGSI global IR mosaic")
    try:
        local = cached(a.cache, lambda f: f.startswith("GMGSI_") and t.strftime("%Y%m%d%H") in f)
        if local:
            p = os.path.join(a.cache, local[0]); print(f"   cached  {local[0]}")
        elif a.offline:
            raise FileNotFoundError("not cached")
        else:
            bucket, k = find_gmgsi(t)
            p = download(f"https://{bucket}.s3.amazonaws.com/{k}", os.path.join(a.cache, "GMGSI_" + t.strftime("%Y%m%d%H") + "_" + os.path.basename(k)))
        gm = GMGSI(p, invert=a.gmgsi_invert)
    except Exception as e:
        print(f"   GMGSI unavailable: {e}"); gm = None

    # ---- official cloud products
    official_sats = set()
    if not a.no_official:
        print("Official cloud products")
        for sat in (east, west):
            b = f"noaa-goes{sat}"
            try:
                got = {}
                for prod in ("ABI-L2-ACMF", "ABI-L2-ACHAF"):
                    tagp = prod.split("-")[-1]
                    local = cached(a.cache, lambda f: f.startswith(f"OR_{prod}") and f"_G{sat}_" in f and f"_s{t:%Y%j%H}" in f)
                    if local:
                        got[tagp] = os.path.join(a.cache, local[0]); print(f"   cached  {local[0]}")
                    elif not a.offline:
                        k = find_goes(b, prod, t)
                        if k: got[tagp] = download(f"https://{b}.s3.amazonaws.com/{k}", os.path.join(a.cache, os.path.basename(k)))
                if len(got) == 2:
                    cloud_sources.append(ABICloud(got["ACMF"], got["ACHAF"], sat)); official_sats.add(sat)
                else:
                    print(f"   GOES-{sat}: no official cloud products near this time - clouds derived from imagery there")
            except Exception as e:
                print(f"   GOES-{sat} cloud products unavailable: {e}")
        try:
            hima = HimawariCloud(t, a.cache, W, H, offline=a.offline)
        except Exception as e:
            print(f"   Himawari cloud products unavailable: {e}"); hima = None
            if "h5py" in str(e): print(f"   fix:  {sys.executable} -m pip install h5py")
    else:
        hima = None

    # ---- GFS
    print("GFS model (surface temperature + temperature profile)")
    try:
        gfs = GFS(t, a.cache, offline=a.offline)
    except Exception as e:
        print(f"   GFS unavailable ({e}); using a latitude-based surface temperature and standard lapse rate")
        if "eccodes" in str(e).lower() or isinstance(e, ImportError):
            print(f"   fix:  {sys.executable} -m pip install eccodes")
        gfs = None

    # ---- base maps
    print("Base maps")
    day = gibs_map(["BlueMarble_NextGeneration", "BlueMarble_ShadedRelief_Bathymetry"], W, H, a.cache, "day") if not (a.offline and not cached(a.cache, lambda f: f.startswith("day_"))) else None
    night = gibs_map(["VIIRS_Black_Marble", "VIIRS_CityLights_2012"], W, H, a.cache, "night", time_="2016-01-01") if not (a.offline and not cached(a.cache, lambda f: f.startswith("night_"))) else None

    # ---- per-row-block processing
    print("Clouds + composite")
    dec, sublon = sun_subpoint(t); sd, sl_ = math.radians(dec), math.radians(sublon)
    print(f"   sun sub-point: lat {dec:.2f}, lon {sublon:.2f}")
    Pf = np.zeros((H, W), np.float32); Zf = np.full((H, W), np.nan, np.float32); WZf = np.zeros((H, W), np.float32)
    BTf = np.full((H, W), np.nan, np.float32); TSf = np.zeros((H, W), np.float32); COVf = np.zeros((H, W), np.float32)
    Q_OFFICIAL, Q_ABI, Q_GMGSI = 1.0, 0.6, 0.06
    deriving = [s for s in bt_sources if s.sat not in official_sats]
    stats = {}
    CH = max(32, min(256, int(2 ** 21 // W)))
    for r0 in range(0, H, CH):
        r1 = min(H, r0 + CH)
        lat = 90.0 - (np.arange(r0, r1) + 0.5) * 180.0 / H; lon = -180.0 + (np.arange(W) + 0.5) * 360.0 / W
        LON, LAT = np.meshgrid(lon, lat); LATr, LONr = np.radians(LAT), np.radians(LON)
        cszc = np.sin(LATr) * math.sin(sd) + np.cos(LATr) * math.cos(sd) * np.cos(LONr - sl_)
        tsfc = gfs.reference_temp(LAT, LON, cszc) if gfs else fallback_tsfc(LAT)
        hgt = (lambda bt: gfs.height(bt, LAT, LON)) if gfs else (lambda bt: np.clip((fallback_tsfc(LAT) - bt) / 6.5e-3, 0, 16000))
        accP = np.zeros(LAT.shape); accW = np.zeros(LAT.shape); accZ = np.zeros(LAT.shape); accWZ = np.zeros(LAT.shape)
        accB = np.zeros(LAT.shape); accWB = np.zeros(LAT.shape)

        cov = np.zeros(LAT.shape)

        def add(p, z, w, q, key):
            cov[:] = np.maximum(cov, np.where(np.isfinite(p), w, 0.0))
            w = np.where(np.isfinite(p), w * q, 0.0)
            accP[:] += np.nan_to_num(p) * w; accW[:] += w
            wz = np.where(np.isfinite(z), w * np.nan_to_num(p), 0.0)
            accZ[:] += np.nan_to_num(z) * wz; accWZ[:] += wz
            stats[key] = stats.get(key, 0.0) + float(w.sum())

        # brightness temperature (for opacity / derived clouds), GOES imagery parallax-corrected with derived height
        for s in bt_sources:
            b, w = s.bt(LATr, LONr)
            z = hgt(b)
            b2, w2 = s.bt(LATr, LONr, np.nan_to_num(z))
            accB += np.nan_to_num(b2) * w2; accWB += np.where(np.isfinite(b2), w2, 0)
            if s in deriving:
                add(derived_cloud(b2, tsfc, dta, dtb), hgt(b2), w2, Q_ABI, s.name + " (derived)")
        if gm:
            b, w = gm.bt(LAT, LON)
            accB += np.nan_to_num(b) * w * 0.05; accWB += np.where(np.isfinite(b), w * 0.05, 0)
            add(derived_cloud(b, tsfc, dta, dtb), hgt(b), w, Q_GMGSI, gm.name + " (derived)")
        for s in cloud_sources:
            p, z, w = s.sample(LATr, LONr)
            add(p, z, w, Q_OFFICIAL, s.name)
        if hima:
            p, z, w = hima.rows(r0, r1)
            add(p, z, w, Q_OFFICIAL, hima.name)

        Pf[r0:r1] = np.where(accW > 0, accP / np.maximum(accW, 1e-9), 0)
        COVf[r0:r1] = cov
        Zf[r0:r1] = np.where(accWZ > 1e-6, accZ / np.maximum(accWZ, 1e-9), np.nan)
        WZf[r0:r1] = accWZ
        BTf[r0:r1] = np.where(accWB > 0, accB / np.maximum(accWB, 1e-9), np.nan)
        TSf[r0:r1] = tsfc
        print(f"\r   {r1}/{H} rows", end="", flush=True)
    print()
    tot = sum(stats.values()) or 1
    print("   share of cloud information by source: " + ", ".join(f"{k} {100*v/tot:.0f}%" for k, v in sorted(stats.items(), key=lambda kv: -kv[1])))

    # ---- cloud opacity: probability x thickness (colder than the surface = optically thicker)
    thick = np.where(np.isfinite(BTf), np.clip((TSf - BTf - 3) / 35, 0, 1), 0.5)
    cover = smoothstep(0.0, 0.35, gaussian_filter(COVf, 3, mode=("nearest", "wrap")))   # fade where no satellite sees well
    alpha = (smoothstep(0.35, 0.90, Pf) * (0.30 + 0.70 * thick ** 0.8) * cover).astype(np.float32)

    # ---- height: fill clear areas from nearby clouds so the 3D shell has no cliffs at cloud edges
    s = 4
    Zs = np.nan_to_num(Zf)[::s, ::s] * (WZf[::s, ::s] > 1e-6); Ws = (WZf[::s, ::s] > 1e-6).astype(np.float32)
    num = gaussian_filter(Zs * Ws, 6, mode=("nearest", "wrap")); den = gaussian_filter(Ws, 6, mode=("nearest", "wrap"))
    fill = np.where(den > 1e-3, num / np.maximum(den, 1e-6), 0.0)
    fill = zoom(fill, (H / fill.shape[0], W / fill.shape[1]), order=1)[:H, :W]
    Zfin = np.clip(np.where(np.isfinite(Zf), Zf, fill), 0, ZMAX)
    Zfin = gaussian_filter(Zfin, 1.6 * W / 8192 + 0.6, mode=("nearest", "wrap"))   # smooth tops for the 3D shell
    hc = Zfin[np.isfinite(Zf) & (alpha > 0.5)]
    if hc.size:
        print(f"   cloud-top height (opaque clouds): median {np.median(hc)/1000:.1f} km, 95th pct {np.percentile(hc, 95)/1000:.1f} km")

    # ---- ground + combined images, written in row blocks
    ground = np.empty((H, W, 3), np.uint8); comb = np.empty((H, W, 3), np.uint8)
    for r0 in range(0, H, 512):
        r1 = min(H, r0 + 512)
        lat = 90.0 - (np.arange(r0, r1) + 0.5) * 180.0 / H; lon = -180.0 + (np.arange(W) + 0.5) * 360.0 / W
        LON, LAT = np.meshgrid(np.radians(lon), np.radians(lat))
        csz = np.sin(LAT) * math.sin(sd) + np.cos(LAT) * math.cos(sd) * np.cos(LON - sl_)
        dayw = smoothstep(-0.12, 0.10, csz)[..., None]
        dimg = day[r0:r1].astype(np.float32) / 255 if day is not None else np.broadcast_to(np.array([0.05, 0.12, 0.30], np.float32), LAT.shape + (3,))
        if night is not None:
            nl = np.clip((night[r0:r1].astype(np.float32).mean(axis=2, keepdims=True) / 255 - 0.08) / 0.92, 0, 1) ** 1.6
        else:
            nl = np.zeros(LAT.shape + (1,), np.float32)
        shade = (0.55 + 0.45 * np.clip(csz * 4, 0, 1))[..., None]
        gr = (dimg * 0.07 + nl * np.array([1.0, 0.78, 0.45], np.float32) * 1.3) * (1 - dayw) + dimg * shade * dayw
        hn = np.clip(Zfin[r0:r1] / 12000.0, 0, 1)[..., None]
        cd = np.array([0.96, 0.97, 1.0], np.float32) * (0.84 + 0.16 * hn)
        cn = np.array([0.50, 0.58, 0.70], np.float32) * (0.55 + 0.45 * hn)
        cc = cn * (1 - dayw) + cd * dayw
        al = alpha[r0:r1][..., None]
        ground[r0:r1] = (np.clip(gr, 0, 1) ** (1 / 1.1) * 255 + 0.5).astype(np.uint8)
        comb[r0:r1] = (np.clip(gr * (1 - al) + cc * al, 0, 1) ** (1 / 1.1) * 255 + 0.5).astype(np.uint8)

    def put(key, writer):                       # write under a temporary name, then rename into place
        tmp = tmp_name(paths[key]); writer(tmp); os.replace(tmp, paths[key])
    buf = io.BytesIO(); Image.fromarray(comb).save(buf, "JPEG", quality=a.quality)
    put("ground", lambda f: Image.fromarray(ground).save(f, "JPEG", quality=a.quality))
    put("alpha", lambda f: Image.fromarray((alpha * 255 + 0.5).astype(np.uint8)).save(f, "JPEG", quality=85))
    hz = Image.fromarray((Zfin / ZMAX * 255 + 0.5).astype(np.uint8)).resize((W // 2, H // 2), Image.BILINEAR)
    put("height", lambda f: hz.save(f, "PNG"))
    # the two base maps on their own, so the page can move day and night (its "next 48 hours" playback)
    if day is not None: put("daymap", lambda f: Image.fromarray(day).save(f, "JPEG", quality=a.quality))
    if night is not None:
        nl_all = np.clip((np.asarray(Image.fromarray(night).resize((W // 2, H // 2), Image.BILINEAR), np.float32).mean(axis=2) / 255 - 0.08) / 0.92, 0, 1) ** 1.6
        put("lights", lambda f: Image.fromarray((nl_all * 255 + 0.5).astype(np.uint8)).save(f, "JPEG", quality=88))
    meta = {"stamp": stamp, "utc": t.strftime("%Y-%m-%dT%H:%M:00Z"), "sun": [round(dec, 3), round(sublon, 3)],
            "height_max_m": ZMAX, "gfs": gfs.label if gfs else None,
            "city": {k: city[k] for k in ("label", "lat", "lon", "tz")},
            "sources": {k: round(100 * v / tot, 1) for k, v in stats.items()}, "settings": settings,
            "files": {k: os.path.basename(v) for k, v in paths.items() if k not in ("meta", "html") and os.path.exists(v) or k in ("texture",)}}
    def write_bytes(f, b):
        with open(f, "wb") as fh: fh.write(b)
    def write_json(f, obj):
        with open(f, "w", encoding="utf-8") as fh: json.dump(obj, fh, indent=1)
    put("texture", lambda f: write_bytes(f, buf.getvalue()))   # after the layers: texture marks completion
    title = f"Earth, {t:%d %b %Y %H:%M} UTC"
    sub = f"{city['label']} {ctime:%d %b %Y %I:%M %p %Z} · drag to spin"
    put("html", lambda f: write_html(f, buf.getvalue(), title, sub, city))
    put("meta", lambda f: write_json(f, meta))
    report()
    print("Wrote " + ", ".join(os.path.basename(paths[k]) for k in ("texture", "ground", "alpha", "height", "meta", "html")) + f"  in {out}/")


if __name__ == "__main__":
    main()
