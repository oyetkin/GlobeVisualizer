"""Shared part of the cloud experiments: read a cloud PNG, prepare its maps, write one self-contained HTML5 page.

A cloud PNG is grey + alpha: alpha = cloud opacity, grey = cloud-top height (0..255 = 0..zmax). Optional text fields:
km_per_px, zmax_m, sun_az, sun_el, name (extract_sample.py writes them). A PNG without an alpha channel also works:
its brightness is then used as opacity, and brighter cloud is assumed to be taller.

Every experiment's make.py calls main(); the page is  viewer.js (shared runtime)  +  the experiment's experiment.js.
"""
import argparse, base64, io, json, pathlib
import numpy as np
from PIL import Image
from scipy import ndimage as ndi

LAB = pathlib.Path(__file__).resolve().parent


def load_cloud_png(path):
    im = Image.open(path); info = dict(im.info)
    if im.mode in ("LA", "RGBA", "PA"):
        rgba = im.convert("RGBA"); a = np.asarray(rgba.split()[3], np.float32) / 255
        h = np.asarray(rgba.convert("RGB").convert("L"), np.float32) / 255
    else:                                   # a plain picture of clouds: brightness = opacity, brighter = taller
        g = np.asarray(im.convert("L"), np.float32) / 255
        a = np.clip((g - .15) / .6, 0, 1); h = .15 + .55 * a
    num = lambda k, d: float(info[k]) if k in info else d
    return a, h, dict(km_per_px=num("km_per_px", 10.0), zmax_m=num("zmax_m", 20000.0), sun_az=num("sun_az", 135.0),
                      sun_el=num("sun_el", 35.0), name=str(info.get("name", pathlib.Path(path).stem)),
                      time=str(info.get("time", "")), lat=info.get("lat"), lon=info.get("lon"))


def prepare_maps(a, h, zmax_m, size=512):
    """-> (RGB uint8 maps, highest top 0..1).  R = coverage, G = cloud-top height, B = estimated cloud-base height (of zmax)."""
    n = min(a.shape); a, h = a[:n, :n], h[:n, :n]; k = size / n
    up = lambda x: np.asarray(Image.fromarray(x.astype(np.float32), "F").resize((size, size), Image.BICUBIC), np.float32)
    g = lambda x, s: ndi.gaussian_filter(x, s * k, mode="nearest")
    A = np.clip(up(a), 0, 1); HA = up(h * a)
    top = np.clip(g(HA, 1.3) / np.maximum(g(A, 1.3), 1e-3), 0, 1)          # opacity-weighted, lightly smoothed tops
    # cloud base is not measured. Estimate thickness from opacity and height, in the spirit of the ISCCP cloud classes:
    # opaque + high = deep convection (base near the ground); faint + high = cirrus (a thin sheet under the top);
    # low cloud = a layer a few hundred metres to ~1.5 km thick
    ab = np.clip(g(A, 1.6), 0, 1); s = np.clip((ab - .25) / .65, 0, 1); s = s * s * (3 - 2 * s)
    thick = np.maximum(top * (.14 + .76 * s), np.minimum(top * .9, 700.0 / zmax_m))
    base = np.clip(top - thick, 250.0 / zmax_m, 1)
    edge = np.minimum(1, np.minimum(np.arange(size), np.arange(size)[::-1]) / (.05 * size)); edge = edge * edge * (3 - 2 * edge)
    A = A * edge[:, None] * edge[None, :]                                   # fade out at the border of the sample
    rgb = np.stack([A, top, np.minimum(base, top)], -1)
    return (np.clip(rgb, 0, 1) * 255 + .5).astype(np.uint8), float(top[A > .1].max()) if (A > .1).any() else .5


def data_uri(img, fmt, **kw):
    buf = io.BytesIO(); img.save(buf, fmt, **kw)
    return f"data:image/{fmt.lower()};base64," + base64.b64encode(buf.getvalue()).decode()


PAGE = """<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>__TITLE__</title>
<style>
html,body{margin:0;height:100%;background:#02040a;color:#d6e2f0;font:14px/1.45 system-ui,sans-serif;overflow:hidden}
#c{position:fixed;inset:0;width:100%;height:100%;display:block;touch-action:none;cursor:grab}
#ui{position:fixed;top:10px;right:10px;width:250px;max-height:calc(100% - 20px);overflow:auto;background:rgba(8,16,30,.82);border:1px solid #1e3350;border-radius:10px;padding:8px 12px}
#ui h1{font:600 15px/1.3 system-ui,sans-serif;margin:2px 0 2px;color:#fff}#ui p{margin:4px 0;color:#9fb3c8;font-size:12.5px}
#ui label{display:grid;grid-template-columns:1fr 3.2em;align-items:center;gap:0 6px;margin:5px 0 0;font-size:13px}
#ui label input[type=range]{grid-column:1/3;width:100%;accent-color:#4fb3e8;margin:1px 0}#ui output{color:#9cc3ff;text-align:right;font-variant-numeric:tabular-nums}
#ui label.chk{display:flex;gap:8px}#ui label.chk input{accent-color:#4fb3e8}
#fps{font:600 13px ui-monospace,Menlo,monospace;color:#7ee08a;margin:6px 0 2px;white-space:pre}
#err{position:fixed;left:10px;bottom:10px;right:280px;color:#ff8a8a;font:12px ui-monospace,monospace;white-space:pre-wrap}
#cap{position:fixed;left:12px;top:10px;max-width:calc(100% - 300px);text-shadow:0 1px 4px #000;pointer-events:none}
#cap b{font:600 20px system-ui,sans-serif;color:#fff}#cap span{color:#8fa6c0;font-size:12.5px}
details summary{cursor:pointer;color:#9cc3ff;font-size:12.5px;margin-top:6px}
@media (max-width:640px){#ui{width:190px}#cap{max-width:calc(100% - 220px)}#cap b{font-size:16px}}
</style></head><body>
<canvas id="c"></canvas>
<div id="cap"><b>__TITLE__</b><br><span>__SUB__</span></div>
<div id="ui"><h1>__SHORT__</h1><div id="fps">…</div><div id="ctl"></div>
<details><summary>What this is</summary><p>__ABOUT__</p><p>__REFS__</p></details></div>
<div id="err"></div>
<img id="maps" hidden alt="" src="__MAPS__"><img id="ground" hidden alt="" src="__GROUND__">
<script id="cfg" type="application/json">__CFG__</script>
<script>
__VIEWER__
</script>
<script>
__EXPERIMENT__
</script>
</body></html>
"""


def main(make_file, title, about, refs, defaults=None, parts=None):
    """parts: folders of other experiments to combine; the page then runs lab/overlay.js with them (see 07-09)."""
    exp = pathlib.Path(make_file).resolve().parent
    ap = argparse.ArgumentParser(description=f"{title}: cloud PNG -> self-contained HTML5 page")
    ap.add_argument("cloud_png"); ap.add_argument("-o", "--out")
    ap.add_argument("--ground", help="picture of the surface under the clouds (default: NAME_ground.jpg next to the PNG, if there)")
    ap.add_argument("--km-per-px", type=float); ap.add_argument("--zmax", type=float, help="height that grey 255 stands for, metres")
    ap.add_argument("--exag", type=float, default=20, help="vertical exaggeration at start (default 20, like the globe)")
    ap.add_argument("--size", type=int, default=512, help="size of the maps in the page (default 512)")
    a = ap.parse_args()
    src = pathlib.Path(a.cloud_png); alpha, height, meta = load_cloud_png(src)
    if a.km_per_px: meta["km_per_px"] = a.km_per_px
    if a.zmax: meta["zmax_m"] = a.zmax
    maps, max_top = prepare_maps(alpha, height, meta["zmax_m"], a.size)
    gpath = pathlib.Path(a.ground) if a.ground else src.with_name(src.stem + "_ground.jpg")
    ground = data_uri(Image.open(gpath).convert("RGB").resize((512, 512), Image.BICUBIC), "JPEG", quality=85) if gpath.exists() else ""
    cfg = dict(exp=exp.name, name=meta["name"], widthKm=min(alpha.shape) * meta["km_per_px"], zmaxKm=meta["zmax_m"] / 1000, maxTop=max_top,
               sunAz=meta["sun_az"], sunEl=meta["sun_el"], exag=a.exag, hasGround=bool(ground), **(defaults or {}))
    where = f"{meta['name']}" + (f" · {meta['time']}" if meta["time"] else "") + f" · {cfg['widthKm']:.0f} km across"
    if parts:        # collect the parts' experiments without starting them, then run the overlay
        script = ("Lab.capture = true;\n" + "\n".join((exp.parent / p / "experiment.js").read_text(encoding="utf-8") for p in parts)
                  + "\nLab.capture = false;\n" + (LAB / "overlay.js").read_text(encoding="utf-8"))
    else:
        script = (exp / "experiment.js").read_text(encoding="utf-8")
    page = (PAGE.replace("__TITLE__", title).replace("__SHORT__", exp.name.replace("_", " ")).replace("__SUB__", where)
            .replace("__ABOUT__", about).replace("__REFS__", refs)
            .replace("__MAPS__", data_uri(Image.fromarray(maps, "RGB"), "PNG")).replace("__GROUND__", ground)
            .replace("__CFG__", json.dumps(cfg))
            .replace("__VIEWER__", (LAB / "viewer.js").read_text(encoding="utf-8"))
            .replace("__EXPERIMENT__", script))
    out = pathlib.Path(a.out) if a.out else pathlib.Path(f"{src.stem}_{exp.name}.html")
    out.write_text(page, encoding="utf-8")
    print(f"wrote {out}  ({len(page) / 1e3:.0f} kB)")
