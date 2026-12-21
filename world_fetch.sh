#!/usr/bin/env bash
# world_fetch.sh - download everything one "world" needs and pack it into one file.
#
#   This is the part of a build that needs the open internet (NOAA, NASA GIBS, CelesTrak, SatChecker, ...).
#   It is meant to be RUN BY A PERSON: on GitHub (Actions > "Fetch world data" > Run workflow) or on any
#   laptop. It runs the kit's own downloaders (build_globe.py, satellites.py, sat_images.py) and packs
#   their results, so a machine without that access (for example Claude's workspace, which may only reach
#   github.com) can make the pages from the pack with package_globe_v2.sh. See world_get.sh for that side.
#
# Usage:
#   ./world_fetch.sh --city NAME [--local "YYYY-MM-DD HH:MM" | --utc YYYY-MM-DDTHH:MM | --latest] [options]
#   -c, --city NAME      city the world is for (built-in list in cities.py, others via OpenStreetMap)
#   -l, --local TIME     moment of the picture, local time in the city, "YYYY-MM-DD HH:MM"
#   -u, --utc TIME       the same in UTC, YYYY-MM-DDTHH:MM
#       --latest         the newest data normally available (about 90 minutes ago; the default)
#   -H, --hours N        animation: also fetch the N hours before that moment (default 0 = one still picture)
#   -m, --step MIN       animation: minutes between satellite times (default 60)
#   -w, --width N        texture width (default 8192 for a still, 2048 for an animation)
#   -n, --name NAME      name of the pack (default <city>_<time>[_anim]_w<width>; letters, digits, _ . -)
#       --raw            also pack the raw downloads (GOES, GMGSI, GFS, Himawari, GIBS files; can be 1 GB or
#                        more), so build_globe.py / sat_images.py can be re-run --offline from the pack
#       --no-sat-images  skip the satellites' own pictures (sat_images.py; stills only)
#       --publish        upload the pack to this repository's GitHub release "worlds" (needs the gh tool,
#                        signed in; the workflow does this) and list it in worlds_index.tsv there
#   -o, --out DIR        where the pack is written (default worlds_out/ next to this script)
# Examples:
#   ./world_fetch.sh --city Hampton --local "2025-08-21 10:00"
#   ./world_fetch.sh --city Izmir --latest --hours 6
#   ./world_fetch.sh --city Dallas --utc 2026-12-20T18:00 --width 4096 --publish
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT="${WORLD_KIT:-$HERE}"                    # where build_globe.py and friends are
PY="${PYTHON:-python3}"; TAG="${WORLD_TAG:-worlds}"
CITY=""; LOCAL=""; UTC=""; HOURS=0; STEP=60; WIDTH=""; NAME=""; RAW=0; PUBLISH=0; SATIMG=1; OUT="$HERE/worlds_out"
while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--city) CITY="$2"; shift 2;;
    -l|--local) LOCAL="$2"; shift 2;;
    -u|--utc) UTC="$2"; shift 2;;
    --latest) LOCAL=""; UTC=""; shift;;
    -H|--hours) HOURS="$2"; shift 2;;
    -m|--step) STEP="$2"; shift 2;;
    -w|--width) WIDTH="$2"; shift 2;;
    -n|--name) NAME="$2"; shift 2;;
    --raw) RAW=1; shift;;
    --no-sat-images) SATIMG=0; shift;;
    --publish) PUBLISH=1; shift;;
    -o|--out) OUT="$2"; shift 2;;
    -h|--help) sed -n '2,29p' "$0"; exit 0;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2;;
  esac
done
die() { echo "world_fetch: $*" >&2; exit 2; }
[[ -n "$CITY" ]] || die "give a city: --city NAME"
[[ -z "$LOCAL" || -z "$UTC" ]] || die "give only one of --local and --utc"
[[ "$HOURS" =~ ^[0-9]+([.][0-9]+)?$ ]] || die "--hours needs a number"
[[ "$STEP" =~ ^[0-9]+$ && "$STEP" -ge 10 && "$STEP" -le 720 ]] || die "--step needs minutes between 10 and 720"
[[ -z "$WIDTH" || ( "$WIDTH" =~ ^[0-9]+$ && "$WIDTH" -ge 512 && "$WIDTH" -le 16384 ) ]] || die "--width must be between 512 and 16384"
[[ -z "$NAME" || "$NAME" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$ ]] || die "--name may hold letters, digits, _ . - only"
for f in build_globe.py satellites.py sat_images.py cities.py; do [[ -f "$KIT/$f" ]] || die "$f not found in $KIT"; done
if [[ $PUBLISH -eq 1 ]]; then command -v gh >/dev/null || die "--publish needs the GitHub tool 'gh' (https://cli.github.com)"; fi

mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
TMP="$(mktemp -d "$OUT/.fetch.XXXXXX")"; D=""
# With --publish, a small note status_<name>.txt on the release says "running", "done" or "failed" (with the ends of the
# logs), so whoever waits for the pack can tell without opening GitHub's pages.
status() {   # $1 = running | done | failed, $2 = more lines
  [[ $PUBLISH -eq 1 && -n "$NAME" ]] || return 0
  { echo "$1"; echo "name: $NAME"; echo "at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    [[ -z "${GITHUB_RUN_ID:-}" ]] || echo "run: ${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/$GITHUB_RUN_ID"
    [[ -z "${2:-}" ]] || printf '%s\n' "$2"; } > "$TMP/status_$NAME.txt"
  if ( cd "$KIT" && gh release upload "$TAG" "$TMP/status_$NAME.txt" --clobber ) >/dev/null 2>&1; then : > "$OUT/.status_written"
  else echo "   (could not publish the status note)" >&2; fi
}
finish() {
  rc=$?
  if [[ $rc -ne 0 && -n "$D" ]]; then status failed "$(tail -n 6 "$D"/logs/*.txt 2>/dev/null | tail -n 60)" || true; fi
  rm -rf "$TMP"; exit $rc
}
trap finish EXIT

# ---- the plan: which UTC moments, for which place, under which name
WORLD_KIT_DIR="$KIT" "$PY" - "$CITY" "$LOCAL" "$UTC" "$HOURS" "$STEP" "$WIDTH" "$NAME" "$TMP/plan.json" <<'PY'
import datetime as dt, json, os, re, sys
from zoneinfo import ZoneInfo
sys.path.insert(0, os.environ["WORLD_KIT_DIR"]); import cities
name, local, utc, hours, step, width, pack, planfile = sys.argv[1:9]
hours, step = float(hours), int(step); U = dt.timezone.utc
if len(name) > 60 or not all(ch.isalpha() or ch in " .,'_-" for ch in name):
    sys.exit(f"world_fetch: --city may hold letters, spaces and . , ' _ - only (got {name!r})")
if hours > 48: sys.exit("world_fetch: --hours can be 48 at most")
try: c = cities.lookup(name, online=True)
except LookupError as e: sys.exit(f"world_fetch: {e}")
s = dt.timedelta(minutes=step); now = dt.datetime.now(U)
try:
    if utc: t1 = dt.datetime.strptime(utc.strip().rstrip("Zz"), "%Y-%m-%dT%H:%M").replace(tzinfo=U)
    elif local:
        if not c["tz"]: sys.exit(f"world_fetch: no time zone known for {c['label']}; use --utc")
        t1 = dt.datetime.strptime(local.strip(), "%Y-%m-%d %H:%M").replace(tzinfo=ZoneInfo(c["tz"])).astimezone(U)
    else:
        t1 = now - dt.timedelta(minutes=90); day = t1.replace(hour=0, minute=0, second=0, microsecond=0)
        t1 = day + s * int((t1 - day) / s)
except ValueError:
    sys.exit('world_fetch: times look like --local "2025-08-21 10:00" or --utc 2025-08-21T14:00')
if t1 > now: sys.exit(f"world_fetch: {t1:%Y-%m-%d %H:%M} UTC is in the future")
n = int(hours * 60 // step)
times = [t1 - k * s for k in range(n, -1, -1)]
anim = len(times) > 1
w = int(width) if width else (2048 if anim else 8192)
slug = re.sub(r"[^a-z0-9]+", "_", cities.norm(c["label"]).lower()).strip("_") or "pin"
pack = pack or f"{slug}_{times[-1]:%Y%m%dT%H%MZ}{'_anim' if anim else ''}_w{w}"
mid = times[0] + (times[-1] - times[0]) / 2
json.dump({"name": pack, "city": {k: c.get(k) for k in ("label", "lat", "lon", "tz", "source")}, "width": w, "animation": anim,
           "step_min": step if anim else None, "times": [f"{t:%Y-%m-%dT%H:%M}" for t in times],
           "orbits_time": f"{mid:%Y-%m-%dT%H:%MZ}", "stamps": [f"{t:%Y%m%dT%H%MZ}" for t in times]}, open(planfile, "w"), indent=1)
PY
plan() { "$PY" -c 'import json,sys; v=json.load(open(sys.argv[1]))[sys.argv[2]]; print("\n".join(map(str, v)) if isinstance(v, list) else v)' "$TMP/plan.json" "$1"; }
NAME="$(plan name)"; WIDTH="$(plan width)"; TIMES="$(plan times)"; ORBT="$(plan orbits_time)"
N=$(printf '%s\n' "$TIMES" | grep -c .); LAST="$(printf '%s\n' "$TIMES" | tail -1)"
D="$TMP/$NAME"; mkdir -p "$D/logs"
if [[ $RAW -eq 1 ]]; then export GLOBE_CACHE="$TMP/cache"; mkdir -p "$GLOBE_CACHE"; fi   # a cache of its own, so the raw pack holds exactly this world
if [[ $PUBLISH -eq 1 ]]; then
  ( cd "$KIT"; gh release view "$TAG" >/dev/null 2>&1 || gh release create "$TAG" --latest=false --title "World data packs" \
      --notes "Data packs made by world_fetch.sh (run by a person: Actions > Fetch world data). Each holds the downloaded and prepared data for one globe; world_get.sh unpacks one. status_<name>.txt says how a fetch went. Safe to delete old ones." >/dev/null 2>&1 \
      || gh release view "$TAG" >/dev/null ) || { echo "world_fetch: could not find or make the release '$TAG'" >&2; exit 1; }
  status running "times: $(printf '%s\n' "$TIMES" | head -1) .. $LAST UTC, $WIDTH px"
fi
echo ">> world '$NAME': $N satellite time(s), $(printf '%s\n' "$TIMES" | head -1) .. $LAST UTC, $WIDTH px"

# ---- 1. the globe(s): imagery, clouds, day map, city lights
OK=0; i=0
for T in $TIMES; do
  i=$((i + 1)); st="$(echo "$T" | tr -d ':-')Z"
  echo ">> [$i/$N] build_globe.py $T UTC  (log: logs/build_$st.txt)"
  if "$PY" "$KIT/build_globe.py" --utc "$T" --width "$WIDTH" --out "$D/globe_$st" > "$D/logs/build_$st.txt" 2>&1 \
     && [[ -f "$D/globe_$st/texture_$st.jpg" ]]; then OK=$((OK + 1)); else
    echo "   did not build; last lines of the log:" >&2; tail -n 6 "$D/logs/build_$st.txt" | sed 's/^/     /' >&2
    rm -rf "$D/globe_$st"
  fi
done
rm -rf "$D"/globe_*/.locks "$D"/globe_*/globe_*.html
if [[ $N -eq 1 ]]; then MIN=1; else MIN=2; fi
[[ $OK -ge $MIN ]] || { echo "world_fetch: only $OK of $N time(s) built; nothing packed" >&2; mkdir -p "$OUT/failed_$NAME"; cp -R "$D/logs" "$OUT/failed_$NAME/"; exit 1; }

# ---- 2. where the satellites were (orbital elements)
ORB="$D/orbits.json"; SATS=ok
echo ">> satellites.py --time $ORBT  (log: logs/orbits.txt)"
"$PY" "$KIT/satellites.py" --time "$ORBT" -o "$ORB" > "$D/logs/orbits.txt" 2>&1 && [[ -s "$ORB" ]] || { SATS=failed; rm -f "$ORB"; echo "   no orbital elements found; the pack has none (see logs/orbits.txt)" >&2; }

# ---- 3. the satellites' own pictures (stills only)
IMGS=skipped
if [[ $N -eq 1 && $SATIMG -eq 1 && $SATS == ok ]]; then
  st="$(echo "$LAST" | tr -d ':-')Z"
  echo ">> sat_images.py  (log: logs/sat_images.txt)"
  if "$PY" "$KIT/sat_images.py" "$D/globe_$st/texture_$st.jpg" --tle "$ORB" > "$D/logs/sat_images.txt" 2>&1; then IMGS=ok; else
    IMGS=failed; echo "   satellite pictures failed; the pack has none (see logs/sat_images.txt)" >&2; fi
fi

# ---- 4. manifest and pack
( cd "$KIT" && git rev-parse HEAD 2>/dev/null || echo unknown ) > "$TMP/commit"
"$PY" - "$TMP/plan.json" "$D" "$(cat "$TMP/commit")" "$OK" "$SATS" "$IMGS" "$RAW" <<'PY'
import datetime as dt, hashlib, json, os, sys
plan, d, commit, ok, sats, imgs, raw = sys.argv[1:8]
m = json.load(open(plan)); files = {}
for root, _, names in os.walk(d):
    for f in sorted(names):
        p = os.path.join(root, f); h = hashlib.sha256()
        with open(p, "rb") as fh:
            for blk in iter(lambda: fh.read(1 << 20), b""): h.update(blk)
        files[os.path.relpath(p, d).replace(os.sep, "/")] = {"bytes": os.path.getsize(p), "sha256": h.hexdigest()}
built = sorted(k.split("/")[0][6:] for k in files if k.startswith("globe_") and "/texture_" in k)
m.update({"made": f"{dt.datetime.now(dt.timezone.utc):%Y-%m-%dT%H:%M:%SZ}", "kit_commit": commit, "built": built,
          "orbits": sats, "sat_images": imgs, "raw_pack": raw == "1",
          "made_by": "world_fetch.sh" + (" on GitHub Actions, run " + os.environ.get("GITHUB_RUN_ID", "") + " by " + os.environ.get("GITHUB_ACTOR", "")
                                         if os.environ.get("GITHUB_ACTIONS") else " on " + os.uname().sysname),
          "files": files})
json.dump(m, open(os.path.join(d, "MANIFEST.json"), "w"), indent=1, ensure_ascii=False)
PY
PACK="$OUT/world_$NAME.tar.gz"; FILES=("$PACK")
tar -czf "$PACK" -C "$TMP" "$NAME"
echo ">> packed $(basename "$PACK") ($(du -h "$PACK" | cut -f1 | tr -d ' '))"
if [[ $RAW -eq 1 ]]; then
  rm -rf "$GLOBE_CACHE/.locks"; rm -f "$OUT/world_${NAME}_raw.tar".part-*
  tar -cf - -C "$TMP" cache | split -b 1900m - "$OUT/world_${NAME}_raw.tar.part-"       # GitHub release files: 2 GB each at most
  for p in "$OUT/world_${NAME}_raw.tar".part-*; do FILES+=("$p"); echo ">> packed $(basename "$p") ($(du -h "$p" | cut -f1 | tr -d ' '))"; done
fi

# ---- 5. publish to the repository's "worlds" release (optional)
if [[ $PUBLISH -eq 1 ]]; then
  cd "$KIT"
  gh release upload "$TAG" "${FILES[@]}" --clobber
  IDX="$TMP/worlds_index.tsv"; : > "$IDX.old"
  gh release download "$TAG" -p worlds_index.tsv -O "$IDX.old" --clobber >/dev/null 2>&1 || : > "$IDX.old"
  awk -F'\t' -v n="$NAME" '$1 != n' "$IDX.old" > "$IDX"
  names=""; for p in "${FILES[@]}"; do names="$names${names:+,}$(basename "$p")"; done
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$NAME" "$(date -u +%Y-%m-%dT%H:%MZ)" "$(printf '%s\n' "$TIMES" | head -1)" "$LAST" "$OK" "$WIDTH" "$names" >> "$IDX"
  gh release upload "$TAG" "$IDX" --clobber
  status done "times built: $OK of $N; orbital elements: $SATS; satellites' pictures: $IMGS; files: $names"
  echo ">> published to release '$TAG' as: $NAME"
fi
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  { echo "### World pack \`$NAME\`"; echo; echo "- times built: $OK of $N ($(printf '%s\n' "$TIMES" | head -1) .. $LAST UTC), $WIDTH px"
    echo "- orbital elements: $SATS; satellites' pictures: $IMGS"; echo "- unpack with: \`./world_get.sh $NAME\`"; } >> "$GITHUB_STEP_SUMMARY"
fi
echo ">> done. To use it on a machine that can only reach GitHub:  ./world_get.sh $NAME"
