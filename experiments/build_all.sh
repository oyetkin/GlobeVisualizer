#!/usr/bin/env bash
# Build every experiment for every sample in samples/ into gallery/ (or the folder given), with an index page.
#   ./build_all.sh [out_dir] [sample names...]
set -euo pipefail
cd "$(dirname "$0")"
OUT="${1:-gallery}"; shift || true
SAMPLES=("$@"); [ ${#SAMPLES[@]} -gt 0 ] || SAMPLES=($(ls samples/*.png | xargs -n1 basename | sed 's/\.png$//'))
mkdir -p "$OUT"
{ echo '<!DOCTYPE html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Cloud experiments</title>'
  echo '<style>body{background:#02040a;color:#d6e2f0;font:16px/1.5 system-ui,sans-serif;max-width:760px;margin:24px auto;padding:0 16px}a{color:#9cc3ff}h1{font-size:22px}td,th{padding:6px 14px 6px 0;text-align:left}</style>'
  echo '<h1>Cloud experiments</h1><p>Each page draws the same satellite cloud sample a different way. Drag to orbit, scroll or pinch to zoom. The frame rate is shown top right.</p><table><tr><th>Experiment</th>'
  for s in "${SAMPLES[@]}"; do echo "<th>$s</th>"; done; echo '</tr>'; } > "$OUT/index.html"
for e in [0-9][0-9]_*/; do e="${e%/}"
  echo "<tr><td>${e//_/ }</td>" >> "$OUT/index.html"
  for s in "${SAMPLES[@]}"; do python3 "$e/make.py" "samples/$s.png" -o "$OUT/${s}_$e.html"; echo "<td><a href=\"${s}_$e.html\">open</a></td>" >> "$OUT/index.html"; done
  echo '</tr>' >> "$OUT/index.html"
done
echo '</table></html>' >> "$OUT/index.html"
