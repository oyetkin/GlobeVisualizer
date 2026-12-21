#!/usr/bin/env python3
"""Orbital elements (TLEs) of the satellites the globe can show, for a given moment.

  ./satellites.py --time 2024-07-24T09:00Z            # print what was found and save it in cache/tle/
  ./satellites.py --time now -o my_tles.json

package_globe_v2.sh calls this by itself (skip with --no-satellites, or give your own elements with --tle FILE).
The page then works out each satellite's position and path with the standard SGP4 model.

Where the elements come from, first one that works:
  1. --tle FILE: a text file of two- or three-line element sets, or a JSON file this script saved
     (the satellites in the list below are picked out)
  2. cache/tle/ (or $GLOBE_CACHE/tle): an earlier answer for the same hour
  3. CelesTrak (celestrak.org), when the moment is within 14 days of now: current elements, no account needed
  4. IAU CPS SatChecker (satchecker.cps.iau.org): the element set nearest in time, back to October 2023, no account needed
  5. Space-Track (space-track.org), if SPACETRACK_USER and SPACETRACK_PASS are set: the official history
  6. the Internet Archive (web.archive.org): CelesTrak's public lists as they were saved nearest to that moment, no
     account needed. The Archive saves them every few days to weeks, so these elements can be that far from the moment;
     the positions drawn are then less exact (typically tens of kilometres along the path after two weeks)
A satellite is left out when its nearest element set is too old for that moment (ISS: 10 days; low orbits: 45 days;
geostationary: 120 days), when it was not yet in orbit, or when it was not the one doing its job then (GOES-East, GOES-West,
Himawari and the two Meteosat positions are chosen by date, as build_globe.py chooses them). A geostationary satellite
without usable elements is still drawn, at its station longitude on the equator, and its card says so. No source answering is never an error: the page is then built without satellites.
"""
import argparse, datetime as dt, json, os, pathlib, ssl, sys, time, urllib.error, urllib.parse, urllib.request

UTC = dt.timezone.utc
# kind picks the 3D model in the page; colours are the path colours.
# used: (from, to) dates when this satellite did the job that puts it on the globe; outside that span it is left out
#   (GOES-East, GOES-West, Himawari and the two Meteosat positions change satellite over the years). None: always.
# slot: longitude (degrees east) of a geostationary satellite's station, where it is drawn if no orbital elements are found
# info: the card shown when you go to the satellite; role: what it gives this visualization (None: shown for interest)
SATS = [
    dict(name="ISS", id=25544, kind="iss", color="#ffd27a", launched="1998-11-20", max_age=10, used=None, slot=None,
         info="International Space Station. First module launched 20 Nov 1998; crewed since Nov 2000. A laboratory about "
              "400 km up, run by NASA, Roscosmos, ESA, JAXA and CSA; it circles the Earth every 93 minutes.",
         role=None),
    dict(name="Landsat 8", id=39084, kind="landsat", color="#ff9d6e", launched="2013-02-11", max_age=45, used=None, slot=None,
         info="Landsat 8 (NASA/USGS). Launched 11 Feb 2013. Its OLI and TIRS instruments give 30 m medium-resolution "
              "multispectral imagery (15 m panchromatic, 100 m thermal) of land and coasts, each place every 16 days.",
         role=None),
    dict(name="Landsat 9", id=49260, kind="landsat", color="#ff6f91", launched="2021-09-27", max_age=45, used=None, slot=None,
         info="Landsat 9 (NASA/USGS). Launched 27 Sep 2021. OLI-2 and TIRS-2 give 30 m medium-resolution multispectral "
              "imagery for land-use, agriculture, forest and water studies; with Landsat 8, each place every 8 days.",
         role=None),
    dict(name="Sentinel-2A", id=40697, kind="sentinel2", color="#7ee08a", launched="2015-06-23", max_age=45, used=None, slot=None,
         info="Sentinel-2A (ESA, EU Copernicus). Launched 23 Jun 2015. Its MultiSpectral Instrument images a 290 km swath "
              "in 13 bands at 10, 20 and 60 m, for crops, forests, water quality and disaster mapping.",
         role=None),
    dict(name="Sentinel-2B", id=42063, kind="sentinel2", color="#4fd1c5", launched="2017-03-07", max_age=45, used=None, slot=None,
         info="Sentinel-2B (ESA, EU Copernicus). Launched 7 Mar 2017. The twin of Sentinel-2A: 13 bands at 10-60 m over a "
              "290 km swath; together they revisit each place about every 5 days.",
         role=None),
    dict(name="Sentinel-2C", id=60989, kind="sentinel2", color="#b8e986", launched="2024-09-05", max_age=45, used=None, slot=None,
         info="Sentinel-2C (ESA, EU Copernicus). Launched 5 Sep 2024; took over Sentinel-2A's place in the constellation "
              "on 21 Jan 2025. 13 bands at 10-60 m over a 290 km swath.",
         role=None),
    # ---- the satellites whose data make this globe
    dict(name="GOES-16", id=41866, kind="goes", color="#8ab4ff", launched="2016-11-19", max_age=120, used=("2017-12-18", "2025-04-07"), slot=-75.2,
         info="GOES-16 (NOAA/NASA). Launched 19 Nov 2016; GOES-East at 75.2\u00b0W from 18 Dec 2017 to 7 Apr 2025. Its Advanced "
              "Baseline Imager sees the Americas and the Atlantic in 16 bands at 0.5-2 km, a full disk every 10 minutes.",
         role="Cloud mask, cloud-top height and 10.3 \u00b5m infrared for the Americas and the Atlantic (ABI L2 ACM, ACHA, CMIP)"),
    dict(name="GOES-19", id=60133, kind="goes", color="#8ab4ff", launched="2024-06-25", max_age=120, used=("2025-04-07", None), slot=-75.2,
         info="GOES-19 (NOAA/NASA). Launched 25 Jun 2024; GOES-East at 75.2\u00b0W since 7 Apr 2025. Advanced Baseline Imager: "
              "16 bands at 0.5-2 km, a full disk every 10 minutes; also carries the CCOR-1 coronagraph for space weather.",
         role="Cloud mask, cloud-top height and 10.3 \u00b5m infrared for the Americas and the Atlantic (ABI L2 ACM, ACHA, CMIP)"),
    dict(name="GOES-17", id=43226, kind="goes", color="#6fd0ff", launched="2018-03-01", max_age=120, used=("2019-02-12", "2023-01-04"), slot=-137.2,
         info="GOES-17 (NOAA/NASA). Launched 1 Mar 2018; GOES-West at 137.2\u00b0W from 12 Feb 2019 to 4 Jan 2023. Advanced "
              "Baseline Imager over the Pacific and western Americas; a cooling fault limited some infrared bands at night.",
         role="Cloud mask, cloud-top height and 10.3 \u00b5m infrared for the eastern Pacific (ABI L2 ACM, ACHA, CMIP)"),
    dict(name="GOES-18", id=51850, kind="goes", color="#6fd0ff", launched="2022-03-01", max_age=120, used=("2023-01-04", None), slot=-137.0,
         info="GOES-18 (NOAA/NASA). Launched 1 Mar 2022; GOES-West at 137.0\u00b0W since 4 Jan 2023. Its Advanced Baseline "
              "Imager watches the Pacific and western Americas in 16 bands at 0.5-2 km, a full disk every 10 minutes.",
         role="Cloud mask, cloud-top height and 10.3 \u00b5m infrared for the eastern Pacific (ABI L2 ACM, ACHA, CMIP)"),
    dict(name="Himawari-8", id=40267, kind="himawari", color="#ff8ad8", launched="2014-10-07", max_age=120, used=("2015-07-07", "2022-12-13"), slot=140.7,
         info="Himawari-8 (Japan Meteorological Agency). Launched 7 Oct 2014; operational at 140.7\u00b0E from 7 Jul 2015 to "
              "13 Dec 2022. Advanced Himawari Imager: 16 bands at 0.5-2 km over Asia and the western Pacific every 10 minutes.",
         role="Cloud mask and cloud-top height for Asia, Australia and the western Pacific (AHI L2, NOAA enterprise)"),
    dict(name="Himawari-9", id=41836, kind="himawari", color="#ff8ad8", launched="2016-11-02", max_age=120, used=("2022-12-13", None), slot=140.7,
         info="Himawari-9 (Japan Meteorological Agency). Launched 2 Nov 2016; operational at 140.7\u00b0E since 13 Dec 2022. "
              "Advanced Himawari Imager: 16 bands at 0.5-2 km over Asia and the western Pacific, a full disk every 10 minutes.",
         role="Cloud mask and cloud-top height for Asia, Australia and the western Pacific (AHI L2, NOAA enterprise)"),
    dict(name="Meteosat-11", id=40732, kind="msg", color="#c69cff", launched="2015-07-15", max_age=120, used=("2018-02-20", "2023-03-21"), slot=0.0,
         info="Meteosat-11 (EUMETSAT/ESA, MSG-4). Launched 15 Jul 2015; prime satellite at 0\u00b0 from 20 Feb 2018 to 21 Mar 2023. "
              "A spinning drum whose SEVIRI imager scans Europe and Africa in 12 channels (3 km, 1 km HRV) every 15 minutes.",
         role="Infrared for Europe and Africa, through NOAA's GMGSI global mosaic"),
    dict(name="Meteosat-10", id=38552, kind="msg", color="#c69cff", launched="2012-07-05", max_age=120, used=("2023-03-21", None), slot=0.0,
         info="Meteosat-10 (EUMETSAT/ESA, MSG-3). Launched 5 Jul 2012; full-disk satellite at 0\u00b0 since 21 Mar 2023 (Meteosat-12 "
              "took over the prime service in 2025). SEVIRI: 12 channels, 3 km (1 km HRV), Europe and Africa every 15 minutes.",
         role="Infrared for Europe and Africa, through NOAA's GMGSI global mosaic"),
    dict(name="Meteosat-8", id=27509, kind="msg", color="#a98bff", launched="2002-08-28", max_age=120, used=(None, "2022-06-01"), slot=41.5,
         info="Meteosat-8 (EUMETSAT/ESA, MSG-1). Launched 28 Aug 2002; Indian Ocean coverage from 41.5\u00b0E until 1 Jun 2022, "
              "retired 1 Jul 2022 after two decades. SEVIRI: 12 channels, 3 km, every 15 minutes.",
         role="Infrared for the Indian Ocean, the Middle East and Central Asia, through NOAA's GMGSI global mosaic"),
    dict(name="Meteosat-9", id=28912, kind="msg", color="#a98bff", launched="2005-12-21", max_age=120, used=("2022-06-01", None), slot=45.5,
         info="Meteosat-9 (EUMETSAT/ESA, MSG-2). Launched 21 Dec 2005; Indian Ocean Data Coverage from 45.5\u00b0E since 1 Jun 2022. "
              "Its orbit is no longer held to the equator, so it swings several degrees north and south each day. SEVIRI: 12 channels, 3 km.",
         role="Infrared for the Indian Ocean, the Middle East and Central Asia, through NOAA's GMGSI global mosaic"),
    dict(name="Terra", id=25994, kind="terra", color="#f5e663", launched="1999-12-18", max_age=45, used=None, slot=None,
         info="Terra (NASA). Launched 18 Dec 1999; the flagship of NASA's Earth Observing System, about 705 km up. MODIS sees the "
              "whole Earth every 1-2 days in 36 bands at 250 m-1 km; ASTER, MISR, CERES and MOPITT fly with it.",
         role="The daytime surface: NASA's Blue Marble Next Generation, a cloud-free mosaic of 2004 Terra MODIS imagery"),
    dict(name="Suomi NPP", id=37849, kind="npp", color="#9ef0ff", launched="2011-10-28", max_age=45, used=None, slot=None,
         info="Suomi NPP (NASA/NOAA). Launched 28 Oct 2011, about 830 km up. Its VIIRS imager has a day/night band sensitive "
              "enough to see city lights, gas flares and moonlit clouds at about 750 m.",
         role="City lights on the night side: NASA's Black Marble 2016, from VIIRS day/night band imagery"),
]
UA = {"User-Agent": "GlobeVisualizer (github.com/oyetkin/GlobeVisualizer)"}


def checksum_ok(line):
    s = sum(int(c) if c.isdigit() else (1 if c == "-" else 0) for c in line[:68])
    return len(line) >= 69 and line[68].isdigit() and s % 10 == int(line[68])


def tle_epoch(l1):
    yy, doy = int(l1[18:20]), float(l1[20:32])
    return dt.datetime((2000 if yy < 57 else 1900) + yy, 1, 1, tzinfo=UTC) + dt.timedelta(days=doy - 1)


def parse_tles(text):
    """-> {catalog number: [(line1, line2), ...]} from any text holding element sets; lines failing their checksum are dropped."""
    if text.lstrip().startswith("["):                   # a file saved by this script (cache/tle/*.json)
        try: text = "\n".join(f"{r['l1']}\n{r['l2']}" for r in json.loads(text) if r.get("l1"))
        except (ValueError, KeyError, TypeError): pass
    lines = [ln.rstrip() for ln in text.replace("\r", "").split("\n")]
    out = {}
    for a, b in zip(lines, lines[1:]):
        if a.startswith("1 ") and b.startswith("2 ") and a[2:7] == b[2:7] and checksum_ok(a) and checksum_ok(b):
            try: out.setdefault(int(a[2:7]), []).append((a[:69], b[:69]))
            except ValueError: pass
    return out


def http(url, data=None, timeout=40, headers=None):
    req = urllib.request.Request(url, data=data, headers={**UA, **(headers or {})})
    try:
        return urllib.request.urlopen(req, timeout=timeout).read().decode("utf-8", "replace")
    except urllib.error.URLError as e:                  # python.org Python on macOS may lack root certificates: retry with certifi's
        if not isinstance(e.reason, ssl.SSLCertVerificationError): raise
        import certifi
        return urllib.request.urlopen(req, timeout=timeout, context=ssl.create_default_context(cafile=certifi.where())).read().decode("utf-8", "replace")


def jd(t): return t.timestamp() / 86400 + 2440587.5


def from_celestrak(ids, when, say):
    got = {}
    for i in ids:
        try: got.update(parse_tles(http(f"https://celestrak.org/NORAD/elements/gp.php?CATNR={i}&FORMAT=TLE")))
        except Exception as e: say(f"   CelesTrak, {i}: {e}")
    return got


def from_satchecker(ids, when, say):
    got = {}
    def walk(o):                                        # the answer is nested JSON; take every record that carries both lines
        if isinstance(o, dict):
            if "tle_line1" in o and "tle_line2" in o: yield o["tle_line1"] + "\n" + o["tle_line2"]
            for v in o.values(): yield from walk(v)
        elif isinstance(o, list):
            for v in o: yield from walk(v)
    for i in ids:
        try:
            ans = json.loads(http(f"https://satchecker.cps.iau.org/tools/get-nearest-tle/?id={i}&id_type=catalog&epoch={jd(when):.5f}"))
            got.update(parse_tles("\n".join(walk(ans))))
        except Exception as e:
            say(f"   SatChecker, {i}: {e}")
            if not (isinstance(e, urllib.error.HTTPError) and e.code < 500): say("   SatChecker is not answering, moving on"); break
    return got


def from_archive(ids, when, say):
    got, stamp, tried = {}, f"{when:%Y%m%d%H%M%S}", 0
    lists = [f"https://celestrak.org/NORAD/elements/{u}" for g in ("stations", "resource", "weather") for u in (f"gp.php?GROUP={g}&FORMAT=tle", f"{g}.txt")]
    extra = [f"https://celestrak.org/NORAD/elements/{u}" for u in ("gp.php?GROUP=active&FORMAT=tle", "active.txt")]     # every active satellite: big
    for n, page in enumerate(lists + extra):
        if n >= len(lists) and all(i in got for i in ids): break
        try:
            if tried: time.sleep(1)                     # be gentle with the Archive
            tried += 1
            for k, v in parse_tles(http(f"https://web.archive.org/web/{stamp}id_/{page}", timeout=60)).items(): got.setdefault(k, []).extend(v)
        except Exception as e:
            say(f"   Internet Archive, {page.rsplit('/', 1)[1]}: {e}")
            if not isinstance(e, urllib.error.HTTPError): break          # not reachable at all
    return {i: got[i] for i in ids if i in got}


def from_spacetrack(ids, when, say):
    user, pw = os.environ.get("SPACETRACK_USER"), os.environ.get("SPACETRACK_PASS")
    if not (user and pw): return {}
    a, b = (when - dt.timedelta(days=6)).strftime("%Y-%m-%d"), (when + dt.timedelta(days=6)).strftime("%Y-%m-%d")
    q = ("https://www.space-track.org/basicspacedata/query/class/gp_history/NORAD_CAT_ID/" + ",".join(map(str, ids))
         + f"/EPOCH/{a}--{b}/orderby/EPOCH%20asc/format/tle")
    try:
        return parse_tles(http("https://www.space-track.org/ajaxauth/login", timeout=90,
                               data=urllib.parse.urlencode({"identity": user, "password": pw, "query": q}).encode()))
    except Exception as e:
        say(f"   Space-Track: {e}"); return {}


def get_tles(when, cache_dir=None, tle_file=None, verbose=True):
    """-> list of dicts (name, id, kind, color, l1, l2, epoch, src, age_days) for the satellites in orbit at `when` (aware datetime)."""
    say = (lambda m: print(m, file=sys.stderr)) if verbose else (lambda m: None)
    day = lambda d: dt.datetime.fromisoformat(d).replace(tzinfo=UTC)
    want = [s for s in SATS if day(s["launched"]) < when
            and not (s["used"] and ((s["used"][0] and when < day(s["used"][0])) or (s["used"][1] and when >= day(s["used"][1]))))]
    best = {}                                           # id -> (age in days, l1, l2, source)
    def take(found, src):
        for s in want:
            for l1, l2 in found.get(s["id"], []):
                age = abs((tle_epoch(l1) - when).total_seconds()) / 86400
                if s["id"] not in best or age < best[s["id"]][0]: best[s["id"]] = (age, l1, l2, src)
    missing = lambda: [s["id"] for s in want if s["id"] not in best or best[s["id"]][0] > s["max_age"]]
    cache = pathlib.Path(cache_dir) / "tle" / f"tle_{when:%Y%m%dT%H}Z.json" if cache_dir else None
    if tle_file:
        txt, fname = pathlib.Path(tle_file).read_text(encoding="utf-8", errors="replace"), pathlib.Path(tle_file).name
        try: saved = json.loads(txt) if txt.lstrip().startswith("[") else None
        except ValueError: saved = None
        if isinstance(saved, list):                    # saved by this script: keep where each element set came from
            for r in saved:
                if isinstance(r, dict) and r.get("l1") and checksum_ok(r["l1"]) and checksum_ok(r["l2"]):
                    take({r["id"]: [(r["l1"], r["l2"])]}, f"{r.get('src', 'unknown source')}, kept in {fname}")
        else: take(parse_tles(txt), "file " + fname)
    if cache and cache.exists() and missing():
        try:
            for r in json.loads(cache.read_text()):
                if r.get("l1"): take({r["id"]: [(r["l1"], r["l2"])]}, r.get("src", "cache"))
        except Exception: pass
    recent = abs((dt.datetime.now(UTC) - when).total_seconds()) < 14 * 86400
    for name, fn in ([("CelesTrak", from_celestrak)] if recent else []) + [("SatChecker", from_satchecker), ("Space-Track", from_spacetrack),
                                                                              ("CelesTrak list kept by the Internet Archive", from_archive)]:
        if not missing(): break
        take(fn(missing(), when, say), name)
    out = []
    for s in want:
        meta = dict(name=s["name"], id=s["id"], kind=s["kind"], color=s["color"], launched=s["launched"], info=s["info"], role=s["role"],
                    slot=s["slot"])
        age, l1, l2, src = best.get(s["id"], (None, None, None, None))
        why = ("no orbital elements found" if age is None else
               f"nearest elements are {age:.0f} days from that moment (limit {s['max_age']})" if age > s["max_age"] else None)
        if why and s["slot"] is not None:          # geostationary: drawn at its station, on the equator, without a path
            say(f"   {s['name']}: {why}; drawn at its station, {abs(s['slot']):.1f}\u00b0{'E' if s['slot'] >= 0 else 'W'}")
            out.append(dict(meta, l1=None, l2=None, epoch=None, src="station longitude (no orbital elements)", age_days=None)); continue
        if why: say(f"   {s['name']}: {why}, left out"); continue
        out.append(dict(meta, l1=l1, l2=l2, epoch=tle_epoch(l1).strftime("%Y-%m-%dT%H:%M:%SZ"), src=src, age_days=round(age, 2)))
    if cache and any(r["l1"] for r in out):
        try: cache.parent.mkdir(parents=True, exist_ok=True); cache.write_text(json.dumps(out, indent=1))
        except OSError: pass
    return out


def parse_time(s):
    if s == "now": return dt.datetime.now(UTC)
    for f in ("%Y-%m-%dT%H:%MZ", "%Y-%m-%dT%H:%M:%SZ", "%Y%m%dT%H%MZ", "%Y-%m-%d"):
        try: return dt.datetime.strptime(s, f).replace(tzinfo=UTC)
        except ValueError: pass
    raise SystemExit(f"can't read the time {s!r}; use e.g. 2024-07-24T09:00Z or now")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--time", required=True, help="UTC moment, e.g. 2024-07-24T09:00Z, or now")
    ap.add_argument("--tle", help="text file with element sets to use first")
    ap.add_argument("-o", "--out", help="also write the result to this JSON file")
    a = ap.parse_args(); when = parse_time(a.time)
    here = pathlib.Path(__file__).resolve().parent; cdir = pathlib.Path(os.environ.get("GLOBE_CACHE") or here / "cache")
    res = get_tles(when, cdir, a.tle)
    for r_ in res: print(f"{r_['name']:<12} {r_['id']:>6}  " + (f"elements of {r_['epoch']}  ({r_['age_days']:.1f} days away)  from {r_['src']}"
                                                              if r_["l1"] else f"at its station, {r_['slot']:+.1f} deg east (no elements)"))
    print(f"{len(res)} satellite(s) for {when:%Y-%m-%d %H:%M} UTC" + (f"; saved in {cdir / 'tle'}" if res else ""))
    if a.out and res: pathlib.Path(a.out).write_text(json.dumps(res, indent=1)); print("wrote", a.out)
