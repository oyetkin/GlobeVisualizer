#!/usr/bin/env bash
# world_get.sh - fetch a world data pack made by world_fetch.sh and unpack it into worlds/<name>/.
#   Needs only github.com (the pack is a file on this repository's "worlds" release), so it works where
#   the data hosts themselves are out of reach. Then make the page from it with package_globe_v2.sh.
#
# Usage:
#   ./world_get.sh --list            # the packs that exist (name, made, first and last time, times, width)
#   ./world_get.sh NAME              # download and unpack that pack ("newest" = the last one made)
#   ./world_get.sh NAME --raw        # also its raw downloads, unpacked into cache/ (for --offline rebuilds)
#   ./world_get.sh FILE.tar.gz       # unpack a pack you already have (e.g. made on a laptop)
# Environment: WORLD_REPO=owner/name (default: this checkout's origin, else oyetkin/GlobeVisualizer)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; PY="${PYTHON:-python3}"
REPO="${WORLD_REPO:-$(git -C "$HERE" remote get-url origin 2>/dev/null | sed -E 's#^(git@github\.com:|https://github\.com/)##; s#\.git$##; s#/$##' || true)}"
[[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || REPO="oyetkin/GlobeVisualizer"
BASE="${WORLD_BASE:-https://github.com/$REPO/releases/download/${WORLD_TAG:-worlds}}"
WHAT=""; RAW=0
for a in "$@"; do case "$a" in --raw) RAW=1;; --list) WHAT="--list";; -h|--help) sed -n '2,11p' "$0"; exit 0;; -*) echo "unknown option: $a" >&2; exit 2;; *) WHAT="$a";; esac; done
[[ -n "$WHAT" ]] || { sed -n '2,11p' "$0"; exit 2; }
get() { curl -fsSL --retry 3 -o "$2" "$BASE/$1" || { echo "world_get: could not download $BASE/$1" >&2; return 1; }; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

if [[ "$WHAT" == "--list" ]]; then
  get worlds_index.tsv "$TMP/i" || { echo "(no packs published yet: run Actions > Fetch world data on GitHub)" >&2; exit 1; }
  printf 'NAME\tMADE\tFIRST (UTC)\tLAST (UTC)\tTIMES\tWIDTH\n'; cut -f1-6 "$TMP/i"; exit 0
fi

if [[ -f "$WHAT" ]]; then PACK="$WHAT"; NAME=""; else
  [[ "$WHAT" == newest || "$WHAT" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$ ]] || { echo "world_get: not a pack name: $WHAT" >&2; exit 2; }
  LINE=""
  if get worlds_index.tsv "$TMP/i" 2>/dev/null; then
    if [[ "$WHAT" == newest ]]; then LINE="$(tail -n 1 "$TMP/i")"; else LINE="$(awk -F'\t' -v n="$WHAT" '$1 == n' "$TMP/i" | tail -n 1)"; fi
  fi
  [[ "$WHAT" != newest || -n "$LINE" ]] || { echo "world_get: no packs published yet" >&2; exit 1; }
  NAME="${LINE%%$'\t'*}"; NAME="${NAME:-$WHAT}"
  PACK="$TMP/world_$NAME.tar.gz"; echo ">> downloading world_$NAME.tar.gz"; get "world_$NAME.tar.gz" "$PACK"
  if [[ $RAW -eq 1 ]]; then
    PARTS="$(printf '%s' "$LINE" | cut -f7 | tr ',' '\n' | grep '_raw\.tar\.part-' | sort || true)"
    [[ -n "$PARTS" ]] || { echo "world_get: $NAME has no raw pack (fetch it again with --raw)" >&2; exit 1; }
    for p in $PARTS; do echo ">> downloading $p"; get "$p" "$TMP/$p"; done
  fi
fi

# unpack: one top folder, nothing absolute, nothing climbing out
LIST="$(tar -tzf "$PACK")"
if printf '%s\n' "$LIST" | grep -Eq '(^/|(^|/)\.\.(/|$))'; then echo "world_get: unsafe paths in the pack; not unpacked" >&2; exit 1; fi
TOP="$(printf '%s\n' "$LIST" | sed 's#/.*##' | sort -u)"
[[ "$(printf '%s\n' "$TOP" | grep -c .)" == 1 && "$TOP" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$ ]] || { echo "world_get: unexpected layout in the pack" >&2; exit 1; }
mkdir -p "$HERE/worlds"; rm -rf "$HERE/worlds/$TOP"; tar -xzf "$PACK" -C "$HERE/worlds"
W="$HERE/worlds/$TOP"
"$PY" - "$W" <<'PY'
import hashlib, json, os, sys
d = sys.argv[1]; m = json.load(open(os.path.join(d, "MANIFEST.json"))); bad = []
for rel, info in m["files"].items():
    p = os.path.join(d, rel)
    if not os.path.isfile(p) or hashlib.sha256(open(p, "rb").read()).hexdigest() != info["sha256"]: bad.append(rel)
if bad: sys.exit("world_get: damaged or missing in the pack: " + ", ".join(bad[:8]))
c = m["city"]; print(f">> {m['name']}: {c['label']}, {len(m['built'])} time(s) {m['times'][0]} .. {m['times'][-1]} UTC, {m['width']} px, "
                     f"made {m['made']} from kit {m['kit_commit'][:7]}; orbits {m['orbits']}, satellite pictures {m['sat_images']}; {len(m['files'])} files verified")
tle = " --tle worlds/%s/orbits.json" % m["name"] if m["orbits"] == "ok" else " --no-satellites"
tex = " ".join(f"worlds/{m['name']}/globe_{s}/texture_{s}.jpg" for s in m["built"])
print(">> make the page with:")
print(f"   ./package_globe_v2.sh{' --animate' if len(m['built']) > 1 else ''} -c \"{c['label']}\"{tle} -o docs/{m['name']}.html {tex}")
PY
if [[ $RAW -eq 1 && -n "${PARTS:-}" ]]; then
  ( cd "$TMP" && cat $PARTS ) > "$TMP/raw.tar"
  if tar -tf "$TMP/raw.tar" | grep -Evq '^cache(/|$)' || tar -tf "$TMP/raw.tar" | grep -Eq '(^|/)\.\.(/|$)'; then echo "world_get: unexpected paths in the raw pack; not unpacked" >&2; exit 1; fi
  CACHE="${GLOBE_CACHE:-$HERE/cache}"; mkdir -p "$CACHE"; tar -xf "$TMP/raw.tar" -C "$TMP"; cp -R "$TMP/cache/." "$CACHE/"
  echo ">> raw downloads unpacked into $CACHE (build_globe.py --offline can use them)"
fi
