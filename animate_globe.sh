#!/usr/bin/env bash
# animate_globe.sh - an animated globe of the last few hours (or any span you choose).
#   Builds one globe per satellite time with build_globe.py (downloads are cached, so re-runs and overlapping
#   spans are quick), then packages them with package_globe_v2.sh --animate into ONE self-contained page that
#   plays them in a loop. In-between moments are interpolated along the cloud motion, and the sun and the star
#   map move with the time. Desktop: play/pause, time slider and speed at the top left. VR: Play and a time
#   slider on the panel.
#
# Usage:
#   ./animate_globe.sh [options] [-- PACKAGER OPTIONS]
#   -c, --city NAME     city to pin; its local time is used for --end and the caption (default Dallas)
#   -H, --hours N       span of the animation in hours (default 6)
#   -m, --step MIN      minutes between satellite times (default 60). GOES and Himawari update every 10 minutes,
#                       but Europe, Africa and the Indian Ocean come from an hourly mosaic, so steps under 60
#                       only add detail over the Americas, the Pacific and East Asia
#   -e, --end TIME      last satellite time, local time in the city, "YYYY-MM-DD HH:MM"
#                       (default: the latest normally available, about 90 minutes ago, rounded down to the step)
#   -w, --width N       texture width of each frame (default 2048; 4096 makes the page about twice as big)
#   -j, --jobs N        builds to run at once (default 1; each needs up to ~1.5 GB of memory)
#   -o, --out FILE      output page (default earth_<first>-<last>_<city>_anim.html)
#       --strict        stop if any time fails to build (default: leave it out with a warning, e.g. when the
#                       newest data is not published yet)
#       --offline, --no-goes-imagery, --no-official   passed to build_globe.py
#       --no-satellites     leave the satellites (ISS, Landsat 8 and 9, Sentinel-2) out of the page
#       --tle FILE          take their orbital elements from this file first (see package_globe_v2.sh --help)
#   Anything after -- goes to package_globe_v2.sh, e.g.  -- --terrain-on --exag 30 --stars-off
# Frames are built into frames_w<WIDTH>/globe_<stamp>/ (kept, so a later run reuses them).
# Examples:
#   ./animate_globe.sh --city Izmir                              # the last 6 hours, hourly
#   ./animate_globe.sh --city Seattle --hours 3 --step 20        # the last 3 hours every 20 minutes
#   ./animate_globe.sh --city Izmir --end "2026-12-18 15:00" --hours 12 -- --terrain-on
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CITY="Dallas"; HOURS=6; STEP=60; END=""; WIDTH=2048; JOBS=1; OUT=""; STRICT=0
BOPTS=(); POPTS=(); PFIRST=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -c|--city) CITY="$2"; shift 2;;
    -H|--hours) HOURS="$2"; shift 2;;
    -m|--step) STEP="$2"; shift 2;;
    -e|--end) END="$2"; shift 2;;
    -w|--width) WIDTH="$2"; shift 2;;
    -j|--jobs) JOBS="$2"; shift 2;;
    -o|--out) OUT="$2"; shift 2;;
    --strict) STRICT=1; shift;;
    --offline|--no-goes-imagery|--no-official) BOPTS+=("$1"); shift;;
    --no-satellites|--no-satellite) PFIRST+=(--no-satellites); shift;;
    --tle) PFIRST+=(--tle "$2"); shift 2;;
    --) shift; POPTS=("$@"); break;;
    -h|--help) sed -n '2,31p' "$0"; exit 0;;
    *) echo "unknown option: $1 (try --help)" >&2; exit 2;;
  esac
done
[[ "$HOURS" =~ ^[0-9]+([.][0-9]+)?$ && "$STEP" =~ ^[0-9]+$ && "$STEP" -ge 1 && "$JOBS" =~ ^[0-9]+$ && "$JOBS" -ge 1 ]] \
  || { echo "--hours, --step and --jobs need positive numbers" >&2; exit 2; }

# satellite times (UTC), oldest first, and the city's label
TIMES=$(GLOBE_KIT="$HERE" python3 - "$CITY" "$HOURS" "$STEP" "$END" <<'PY'
import datetime as dt, os, sys
from zoneinfo import ZoneInfo
sys.path.insert(0, os.environ["GLOBE_KIT"]); import cities
name, hours, step, end = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
try:
    c = cities.lookup(name, online=True)
except LookupError as e:
    sys.exit(f"{e}")
if not c["tz"]:
    sys.exit(f"no time zone known for {c['label']}")
s = dt.timedelta(minutes=step)
if end:
    try:
        t1 = dt.datetime.strptime(end.strip(), "%Y-%m-%d %H:%M").replace(tzinfo=ZoneInfo(c["tz"])).astimezone(dt.timezone.utc)
    except ValueError:
        sys.exit(f'--end must look like "2026-12-18 15:00" (got {end!r})')
else:
    t1 = dt.datetime.now(dt.timezone.utc) - dt.timedelta(minutes=90)
day = t1.replace(hour=0, minute=0, second=0, microsecond=0)
t1 = day + s * int((t1 - day) / s)                        # round down to the step
n = int(hours * 60 // step)
if n < 1:
    sys.exit("--hours must cover at least one --step")
print(f">> {c['label']} ({c['tz']})", file=sys.stderr)
for k in range(n, -1, -1):
    print((t1 - k * s).strftime("%Y-%m-%dT%H:%M"))
PY
)
N=$(printf '%s\n' "$TIMES" | grep -c .)
FD="frames_w$WIDTH"; mkdir -p "$FD"
echo ">> $N satellite times, $(printf '%s\n' "$TIMES" | head -1) .. $(printf '%s\n' "$TIMES" | tail -1) UTC, every $STEP min, $WIDTH px -> $FD/"

build_one() {   # $1 = UTC time; writes $FD/status_<stamp> with the exit code, log in $FD/log_<stamp>.txt
  local T="$1" st; st="$(echo "$T" | tr -d ':-')Z"
  if python3 "$HERE/build_globe.py" --utc "$T" --width "$WIDTH" --out "$FD/globe_$st" ${BOPTS[@]+"${BOPTS[@]}"} \
       > "$FD/log_$st.txt" 2>&1; then echo 0 > "$FD/status_$st"; else echo $? > "$FD/status_$st"; fi
}
i=0
for T in $TIMES; do
  i=$((i + 1)); st="$(echo "$T" | tr -d ':-')Z"; rm -f "$FD/status_$st"
  echo ">> [$i/$N] building $T UTC  (log: $FD/log_$st.txt)"
  if [[ "$JOBS" -le 1 ]]; then build_one "$T"; else
    build_one "$T" &
    while [[ $(jobs -rp | wc -l) -ge "$JOBS" ]]; do sleep 1; done
  fi
done
wait

TEXTURES=(); FAILED=0
for T in $TIMES; do
  st="$(echo "$T" | tr -d ':-')Z"; tex="$FD/globe_$st/texture_$st.jpg"
  if [[ "$(cat "$FD/status_$st" 2>/dev/null)" == 0 && -f "$tex" ]]; then TEXTURES+=("$tex"); else
    FAILED=$((FAILED + 1))
    echo ">> $T UTC did not build (last lines of $FD/log_$st.txt):" >&2
    tail -n 4 "$FD/log_$st.txt" 2>/dev/null | sed 's/^/     /' >&2 || true
  fi
done
if [[ $FAILED -gt 0 && $STRICT -eq 1 ]]; then echo ">> stopping (--strict): $FAILED time(s) failed" >&2; exit 1; fi
[[ ${#TEXTURES[@]} -ge 2 ]] || { echo ">> need at least two built times for an animation, got ${#TEXTURES[@]}" >&2; exit 1; }
[[ $FAILED -eq 0 ]] || echo ">> leaving out $FAILED time(s); animating ${#TEXTURES[@]}"

exec "$HERE/package_globe_v2.sh" --animate -c "$CITY" -w "$WIDTH" ${OUT:+-o "$OUT"} ${PFIRST[@]+"${PFIRST[@]}"} ${POPTS[@]+"${POPTS[@]}"} "${TEXTURES[@]}"
