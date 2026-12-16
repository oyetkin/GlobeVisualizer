#!/usr/bin/env bash
# package_globe.sh - make ONE self-contained, shareable HTML5 file of the spinnable globe.
# Everything is embedded: the Earth texture (base64 JPEG) and three.js + OrbitControls
# (base64 ES modules via an import map). No network, no server: email it, open it from disk.
#
# Usage:
#   ./package_globe.sh [options] [TEXTURE.jpg]
#     TEXTURE.jpg        equirectangular texture (default: newest globe_*/texture_*.jpg here)
#   -o, --out FILE      output html (default: earth_<stamp>.html next to this script's cwd)
#   -t, --title TEXT    caption title   (default derived from the YYYYMMDDTHHMMZ stamp in the name)
#   -s, --sub TEXT      caption subtitle
#   -w, --width N       downscale texture to N px wide before embedding (e.g. 4096 for email)
#   -q, --quality N     JPEG quality when re-encoding (default 88)
#   -b, --build ARGS..  run ./build_globe.py ARGS first, then package its texture (must be last option)
# Examples:
#   ./package_globe.sh --build --dallas "2023-12-17 21:00"
#   ./package_globe.sh -w 4096 globe_20231218T0300Z/texture_20231218T0300Z.jpg
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENDOR="$HERE/vendor"; THREE_VER=0.160.0
TEX=""; OUT=""; TITLE=""; SUB=""; WIDTH=""; QUALITY=88; BUILD=(); DOBUILD=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--out) OUT="$2"; shift 2;;
    -t|--title) TITLE="$2"; shift 2;;
    -s|--sub) SUB="$2"; shift 2;;
    -w|--width) WIDTH="$2"; shift 2;;
    -q|--quality) QUALITY="$2"; shift 2;;
    -b|--build) shift; DOBUILD=1; BUILD=("$@"); break;;
    -h|--help) sed -n '2,18p' "$0"; exit 0;;
    *) TEX="$1"; shift;;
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

# three.js: use the vendored copies; fetch from npm CDN only if missing
mkdir -p "$VENDOR"
for f in three.module.min.js OrbitControls.js; do
  if [[ ! -s "$VENDOR/$f" ]]; then
    case $f in
      three.module.min.js) URL="https://cdn.jsdelivr.net/npm/three@$THREE_VER/build/three.module.min.js";;
      OrbitControls.js)    URL="https://cdn.jsdelivr.net/npm/three@$THREE_VER/examples/jsm/controls/OrbitControls.js";;
    esac
    echo ">> fetching $URL"; curl -fsSL -o "$VENDOR/$f" "$URL"
  fi
done

STAMP=$(basename "$TEX" | grep -oE '[0-9]{8}T[0-9]{4}Z' || true)
[[ -n "$OUT" ]] || OUT="earth_${STAMP:-globe}.html"

python3 - "$TEX" "$OUT" "$VENDOR" "$STAMP" "$TITLE" "$SUB" "$WIDTH" "$QUALITY" <<'PY'
import base64, datetime as dt, html, io, sys
from pathlib import Path
tex, out, vendor, stamp, title, sub, width, quality = sys.argv[1:9]
vendor = Path(vendor)

# texture -> JPEG bytes (optionally downscaled / re-encoded)
raw = Path(tex).read_bytes()
if width or not raw[:3] == b"\xff\xd8\xff":
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None
    im = Image.open(io.BytesIO(raw)).convert("RGB")
    if width and im.width > int(width):
        w = int(width); im = im.resize((w, w // 2), Image.LANCZOS)
    b = io.BytesIO(); im.save(b, "JPEG", quality=int(quality)); raw = b.getvalue()

if stamp and not (title and sub):
    from zoneinfo import ZoneInfo
    t = dt.datetime.strptime(stamp, "%Y%m%dT%H%MZ").replace(tzinfo=dt.timezone.utc)
    d = t.astimezone(ZoneInfo("America/Chicago"))
    title = title or f"Earth · {t:%d %b %Y %H:%M} UTC"
    sub = sub or f"Dallas {d:%d %b %Y %I:%M %p %Z} · geostationary IR clouds over Blue/Black Marble"
title = title or "Earth"; sub = sub or ""

def data_js(p):  # ES module as a data: URL
    return "data:text/javascript;base64," + base64.b64encode(p.read_bytes()).decode()

page = r"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>__TITLE__</title>
<style>
html,body{margin:0;height:100%;background:#03060c;color:#d6e2f0;font:15px/1.5 system-ui,sans-serif;overflow:hidden}
#c{position:fixed;inset:0;width:100%;height:100%;display:block;touch-action:none}
#cap{position:fixed;left:16px;right:16px;bottom:14px;pointer-events:none;text-shadow:0 1px 4px #000}
#cap h1{font:600 clamp(22px,4vw,34px)/1.05 system-ui,sans-serif;margin:0 0 4px;color:#fff}
#ui{position:fixed;top:12px;right:12px;display:flex;flex-wrap:wrap;gap:8px}
button{background:#163a5e;color:#fff;border:0;border-radius:8px;padding:0 14px;min-height:44px;font:inherit;cursor:pointer}
button:focus-visible{outline:2px solid #4fb3e8;outline-offset:2px}
#load{position:fixed;inset:0;display:grid;place-items:center;color:#8aa}
</style></head><body>
<canvas id="c"></canvas><div id="load">loading…</div>
<div id="cap"><h1>__TITLE__</h1><div>__SUB__</div></div>
<div id="ui"><button id="spin">Pause</button><button id="dal">Dallas</button><button id="grid">Grid</button></div>
<script type="importmap">{"imports":{"three":"__THREE__","orbit":"__ORBIT__"}}</script>
<script type="module">
import * as THREE from 'three'; import { OrbitControls } from 'orbit';
const $ = id => document.getElementById(id);
const r = new THREE.WebGLRenderer({ canvas: $('c'), antialias: true }); r.setPixelRatio(Math.min(devicePixelRatio, 2));
const sc = new THREE.Scene(), cam = new THREE.PerspectiveCamera(35, 1, .01, 100); cam.position.set(0, .5, 3.6);
const ctl = new OrbitControls(cam, r.domElement);
ctl.enableDamping = true; ctl.enablePan = false; ctl.minDistance = 1.25; ctl.maxDistance = 10;
ctl.autoRotate = !matchMedia('(prefers-reduced-motion: reduce)').matches; ctl.autoRotateSpeed = .5;
const tex = new THREE.TextureLoader().load($('earth').src, () => $('load').remove());
tex.colorSpace = THREE.SRGBColorSpace; tex.anisotropy = r.capabilities.getMaxAnisotropy();
sc.add(new THREE.Mesh(new THREE.SphereGeometry(1, 256, 128), new THREE.MeshBasicMaterial({ map: tex })));
// lat/lon grid overlay (15 deg)
const gc = document.createElement('canvas'); gc.width = 2048; gc.height = 1024; const g = gc.getContext('2d');
g.strokeStyle = 'rgba(255,210,90,.55)'; g.lineWidth = 1.5;
for (let x = 0; x <= 2048; x += 2048 / 24) { g.beginPath(); g.moveTo(x, 0); g.lineTo(x, 1024); g.stroke(); }
for (let y = 0; y <= 1024; y += 1024 / 12) { g.beginPath(); g.moveTo(0, y); g.lineTo(2048, y); g.stroke(); }
const grid = new THREE.Mesh(new THREE.SphereGeometry(1.001, 128, 64), new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(gc), transparent: true, depthWrite: false }));
grid.visible = false; sc.add(grid);
sc.add(new THREE.Mesh(new THREE.SphereGeometry(1.025, 96, 48), new THREE.ShaderMaterial({
  side: THREE.BackSide, transparent: true, blending: THREE.AdditiveBlending, depthWrite: false,
  vertexShader: 'varying vec3 n,v;void main(){n=normalize(normalMatrix*normal);vec4 m=modelViewMatrix*vec4(position,1.);v=normalize(-m.xyz);gl_Position=projectionMatrix*m;}',
  fragmentShader: 'varying vec3 n,v;void main(){float k=pow(1.-abs(dot(n,v)),3.);gl_FragColor=vec4(.35,.6,1.,1.)*k*1.3;}' })));
{ const gg = new THREE.BufferGeometry(), p = new Float32Array(9000);
  for (let i = 0; i < 3000; i++) { const v = new THREE.Vector3().randomDirection().multiplyScalar(40 + Math.random() * 20); p.set([v.x, v.y, v.z], i * 3); }
  gg.setAttribute('position', new THREE.BufferAttribute(p, 3)); sc.add(new THREE.Points(gg, new THREE.PointsMaterial({ size: .08, color: 0x8899aa }))); }
const rs = () => { r.setSize(innerWidth, innerHeight, false); cam.aspect = innerWidth / innerHeight; cam.updateProjectionMatrix(); };
addEventListener('resize', rs); rs();
(function f() { ctl.update(); r.render(sc, cam); requestAnimationFrame(f); })();
const sp = $('spin'); sp.onclick = () => { ctl.autoRotate = !ctl.autoRotate; sp.textContent = ctl.autoRotate ? 'Pause' : 'Spin'; };
$('grid').onclick = () => grid.visible = !grid.visible;
$('dal').onclick = () => { const la = 32.78 * Math.PI / 180, lo = -96.8 * Math.PI / 180, d = cam.position.length();
  cam.position.set(Math.cos(la) * Math.cos(lo) * d, Math.sin(la) * d, -Math.cos(la) * Math.sin(lo) * d); ctl.autoRotate = false; sp.textContent = 'Spin'; };
</script>
<img id="earth" hidden alt="" src="__TEX__">
</body></html>"""
page = (page.replace("__TITLE__", html.escape(title)).replace("__SUB__", html.escape(sub))
            .replace("__THREE__", data_js(vendor / "three.module.min.js"))
            .replace("__ORBIT__", data_js(vendor / "OrbitControls.js"))
            .replace("__TEX__", "data:image/jpeg;base64," + base64.b64encode(raw).decode()))
import os
tmp_out = f"{out}.tmp{os.getpid()}"
Path(tmp_out).write_text(page, encoding="utf-8"); os.replace(tmp_out, out)   # atomic
print(f"wrote {out}  ({len(page)/1e6:.1f} MB, texture {len(raw)/1e6:.1f} MB)")
PY
