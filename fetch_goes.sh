#!/usr/bin/env bash
# Fetch GOES-18 (West) and GOES-19 (East) full-disk imagery for one time.
# Default: 2026-12-17 21:00 CST (Dallas) = 2026-12-18 03:00 UTC.
# Usage: ./fetch_goes.sh [YYYY-MM-DDTHH:MM]   (UTC, minutes rounded down to 10)
set -euo pipefail
T="${1:-2026-12-18T03:00}"
OUT="goes_${T//[:]/}"; mkdir -p "$OUT"; cd "$OUT"

DATE="${T%T*}"; HH="${T#*T}"; HH="${HH%:*}"; MM="${T##*:}"; MM=$(printf '%02d' $(( 10#$MM / 10 * 10 )))
DOY=$(date -u -d "$DATE" +%j); YEAR="${DATE%%-*}"
STAMP="${YEAR}${DOY}${HH}${MM}"            # NOAA CDN filename stamp: YYYYDDDHHMM
ISO="${DATE}T${HH}:${MM}:00Z"
echo "UTC $ISO  (stamp $STAMP)"

# 1) Raw full-disk GeoColor JPGs from NOAA STAR CDN (only kept for a few days).
#    Drop these into goes_globe.html with Image type = "Full-disk".
for SAT in GOES19 GOES18; do
  BASE="https://cdn.star.nesdis.noaa.gov/${SAT}/ABI/FD/GEOCOLOR/"
  F=$(curl -fsS "$BASE" | grep -oE "${STAMP}[0-9]*_${SAT}-ABI-FD-GEOCOLOR-5424x5424\.jpg" | head -1 || true)
  if [[ -n "$F" ]]; then
    echo "CDN  $SAT: $F"; curl -fsS -o "${SAT}_FD_GEOCOLOR_${STAMP}.jpg" "$BASE$F"
  else
    echo "CDN  $SAT: no file for $STAMP (not yet produced, or already rolled off)"
  fi
done

# 2) Already-reprojected equirectangular PNGs from NASA GIBS (kept ~a month).
#    Drop these into goes_globe.html with Image type = "Equirectangular".
W=8192; H=4096
for L in GOES-East_ABI_GeoColor GOES-West_ABI_GeoColor; do
  URL="https://gibs.earthdata.nasa.gov/wms/epsg4326/best/wms.cgi?SERVICE=WMS&REQUEST=GetMap&VERSION=1.1.1&LAYERS=${L}&STYLES=&SRS=EPSG:4326&BBOX=-180,-90,180,90&WIDTH=${W}&HEIGHT=${H}&FORMAT=image/png&TRANSPARENT=TRUE&TIME=${ISO}"
  echo "GIBS $L"; curl -fsS -o "${L}_${STAMP}_eq.png" "$URL" || echo "  failed"
done
ls -lh
