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
A satellite is left out when its nearest element set is too old for that moment (ISS: 10 days; the others: 45 days),
or when it was not yet in orbit. No source answering is never an error: the page is then built without satellites.
"""
import argparse, datetime as dt, json, os, pathlib, ssl, sys, time, urllib.error, urllib.parse, urllib.request

UTC = dt.timezone.utc
# kind picks the 3D model in the page; colours are the path colours
SATS = [
    dict(name="ISS", id=25544, kind="iss", color="#ffd27a", launched="1998-11-20", max_age=10),
    dict(name="Landsat 8", id=39084, kind="landsat", color="#ff9d6e", launched="2013-02-11", max_age=45),
    dict(name="Landsat 9", id=49260, kind="landsat", color="#ff6f91", launched="2021-09-27", max_age=45),
    dict(name="Sentinel-2A", id=40697, kind="sentinel2", color="#7ee08a", launched="2015-06-23", max_age=45),
    dict(name="Sentinel-2B", id=42063, kind="sentinel2", color="#4fd1c5", launched="2017-03-07", max_age=45),
    dict(name="Sentinel-2C", id=60989, kind="sentinel2", color="#b8e986", launched="2024-09-05", max_age=45),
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
        try: text = "\n".join(f"{r['l1']}\n{r['l2']}" for r in json.loads(text))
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
    lists = [f"https://celestrak.org/NORAD/elements/{u}" for g in ("stations", "resource") for u in (f"gp.php?GROUP={g}&FORMAT=tle", f"{g}.txt")]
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
    want = [s for s in SATS if dt.datetime.fromisoformat(s["launched"]).replace(tzinfo=UTC) < when]
    best = {}                                           # id -> (age in days, l1, l2, source)
    def take(found, src):
        for s in want:
            for l1, l2 in found.get(s["id"], []):
                age = abs((tle_epoch(l1) - when).total_seconds()) / 86400
                if s["id"] not in best or age < best[s["id"]][0]: best[s["id"]] = (age, l1, l2, src)
    missing = lambda: [s["id"] for s in want if s["id"] not in best or best[s["id"]][0] > s["max_age"]]
    cache = pathlib.Path(cache_dir) / "tle" / f"tle_{when:%Y%m%dT%H}Z.json" if cache_dir else None
    if tle_file: take(parse_tles(pathlib.Path(tle_file).read_text(encoding="utf-8", errors="replace")), "file " + pathlib.Path(tle_file).name)
    if cache and cache.exists() and missing():
        try:
            for r in json.loads(cache.read_text()): take({r["id"]: [(r["l1"], r["l2"])]}, r.get("src", "cache"))
        except Exception: pass
    recent = abs((dt.datetime.now(UTC) - when).total_seconds()) < 14 * 86400
    for name, fn in ([("CelesTrak", from_celestrak)] if recent else []) + [("SatChecker", from_satchecker), ("Space-Track", from_spacetrack),
                                                                              ("CelesTrak list kept by the Internet Archive", from_archive)]:
        if not missing(): break
        take(fn(missing(), when, say), name)
    out = []
    for s in want:
        if s["id"] not in best: say(f"   {s['name']}: no orbital elements found, left out"); continue
        age, l1, l2, src = best[s["id"]]
        if age > s["max_age"]: say(f"   {s['name']}: nearest elements are {age:.0f} days from that moment (limit {s['max_age']}), left out"); continue
        out.append(dict(name=s["name"], id=s["id"], kind=s["kind"], color=s["color"], l1=l1, l2=l2,
                        epoch=tle_epoch(l1).strftime("%Y-%m-%dT%H:%M:%SZ"), src=src, age_days=round(age, 2)))
    if cache and out:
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
    here = pathlib.Path(__file__).resolve().parent
    res = get_tles(when, os.environ.get("GLOBE_CACHE") or here / "cache", a.tle)
    for r_ in res: print(f"{r_['name']:<12} {r_['id']:>6}  elements of {r_['epoch']}  ({r_['age_days']:.1f} days away)  from {r_['src']}")
    print(f"{len(res)} satellite(s) for {when:%Y-%m-%d %H:%M} UTC" + (f"; saved in {here / 'cache' / 'tle'}" if res else ""))
    if a.out and res: pathlib.Path(a.out).write_text(json.dumps(res, indent=1)); print("wrote", a.out)
