#!/usr/bin/env python3
"""Cut a small cloud sample out of a globe build (build_globe.py output) and save it as a "cloud PNG".

  ./extract_sample.py BUILD_DIR --lat 22.5 --lon 124 --name typhoon [--px 256] [-o samples/]

A cloud PNG is a grey + alpha PNG:  alpha = cloud opacity,  grey = cloud-top height (0..255 = 0..zmax).
Text fields in the file carry the scale (km_per_px, zmax_m), where it came from, and the sun's direction there.
A matching NAME_ground.jpg (the surface without clouds) is saved next to it.
"""
import argparse, glob, json, math, os, sys
import numpy as np
from PIL import Image
from PIL.PngImagePlugin import PngInfo

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("build"); ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True)
ap.add_argument("--name", required=True); ap.add_argument("--px", type=int, default=256, help="sample size in pixels (default 256)")
ap.add_argument("-o", "--out", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "samples"))
a = ap.parse_args()

one = lambda pat: (sorted(glob.glob(os.path.join(a.build, pat))) or sys.exit(f"no {pat} in {a.build}"))[0]
alpha = Image.open(one("cloudalpha_*.jpg")).convert("L"); height = Image.open(one("cloudheight_*.png")).convert("L")
ground = Image.open(one("ground_*.jpg")).convert("RGB"); meta = json.load(open(one("layers_*.json")))
W, H = alpha.size; height = height.resize((W, H), Image.BILINEAR); ground = ground.resize((W, H), Image.BILINEAR)
km_px = 40075.0 / W                                    # at the equator; the crop is widened by 1/cos(lat) to keep shapes true
cy = (90 - a.lat) / 180 * H; cx = (a.lon + 180) / 360 * W
hh = a.px / 2; hw = hh / max(math.cos(math.radians(a.lat)), .2)
def crop(im, resample):
    w = im.size[0]; tiled = Image.new(im.mode, (w * 3, im.size[1])); [tiled.paste(im, (w * i, 0)) for i in range(3)]   # wrap in longitude
    return tiled.resize((a.px, a.px), resample, box=(cx - hw + w, cy - hh, cx + hw + w, cy + hh))
A, T, G = crop(alpha, Image.BICUBIC), crop(height, Image.BICUBIC), crop(ground, Image.BICUBIC)

# sun direction at the sample centre from the subsolar point: azimuth clockwise from north, elevation above the horizon
sl, so = map(math.radians, meta["sun"]); la, lo = math.radians(a.lat), math.radians(a.lon)
e = math.cos(sl) * math.sin(so - lo); n = math.cos(la) * math.sin(sl) - math.sin(la) * math.cos(sl) * math.cos(so - lo)
u = math.sin(la) * math.sin(sl) + math.cos(la) * math.cos(sl) * math.cos(so - lo)
info = PngInfo()
stamp = os.path.basename(one("layers_*.json")).split("_")[1].split(".")[0]
for k, v in dict(km_per_px=f"{km_px:.3f}", zmax_m=str(meta.get("height_max_m", 20000)), name=a.name, lat=str(a.lat), lon=str(a.lon), time=stamp,
                 sun_az=f"{math.degrees(math.atan2(e, n)) % 360:.1f}", sun_el=f"{math.degrees(math.asin(max(-1, min(1, u)))):.1f}").items():
    info.add_text(k, v)
os.makedirs(a.out, exist_ok=True)
Image.merge("LA", (T, A)).save(os.path.join(a.out, a.name + ".png"), pnginfo=info)
G.save(os.path.join(a.out, a.name + "_ground.jpg"), quality=88)
print(f"{a.name}: {a.px}x{a.px} px, {a.px * km_px:.0f} km across, cloud cover {np.asarray(A).mean() / 255:.0%}, "
      f"highest top {np.asarray(T)[np.asarray(A) > 60].max() / 255 * meta.get('height_max_m', 20000) / 1000:.1f} km, sun el {math.degrees(math.asin(u)):.0f} deg")
