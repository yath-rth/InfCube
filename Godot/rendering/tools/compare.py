"""Renders the demo scene and compares it with the Unity captures, region by region (8-bit sRGB levels).
usage: compare.py <godot_console_exe> <ref_dir> <out_dir> [--no-render]
Regions are classified by colour in both images, one pixel away from any edge: geometry edges are reported separately.
Needs numpy and Pillow. Exits 1 if a region's mean error exceeds its limit."""
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageFilter

PROJECT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SIZES = ["540x960", "1280x720"]
LIMITS = {"sky": 1.0, "tile top": 2.0, "tile side": 3.0, "outline": 4.0, "cube": 2.0}


def cases(size):
    for c in range(6):
        yield f"sky{c}", f"sky/sky_color{c}.png", [f"--state=menu_{size}", "--sky-only", f"--color={c}"]
        yield f"sky{c}_no_post", f"sky/sky_color{c}_no_post.png", [f"--state=menu_{size}", "--sky-only", "--no-post", f"--color={c}"]
    yield "menu", "menu/menu_world_only.png", [f"--state=menu_game_view_{size}"]
    yield "game", "match1/game_turn8.png", [f"--state=game_turn8_{size}"]


def load(path):
    return np.asarray(Image.open(path).convert("RGB")).astype(int)


def grow(mask, n):
    return np.asarray(Image.fromarray((mask * 255).astype("uint8")).filter(ImageFilter.MaxFilter(2 * n + 1))) > 0


def classify(img, sky):
    """0 = sky, 1 = tile top, 2 = tile side, 3 = outline, 4 = cube (player colour), 5 = other; for palette 5."""
    lo, hi = img.min(2), img.max(2)
    r, g, b = img[..., 0], img[..., 1], img[..., 2]
    out = np.full(lo.shape, 5)
    grey = hi - lo < 32
    out[grey & (lo > 200) & (hi < 235)] = 1
    out[grey & (lo > 120) & (lo <= 200)] = 2
    out[hi < 60] = 3
    out[(g > r + 15) & (g >= b) & (b > r) & (g > 90)] = 4
    out[abs(img - sky).max(2) <= 6] = 0
    return out


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    exe, ref, out = args
    failed = False
    os.makedirs(out, exist_ok=True)
    for size in SIZES:
        w, h = map(int, size.split("x"))
        ui = np.zeros((h, w), bool)
        ui[-40:, -150:] = True  # development build watermark
        for name, png, extra in cases(size):
            path = os.path.abspath(os.path.join(out, f"{name}_{size}.png"))
            if "--no-render" not in sys.argv:
                subprocess.run([exe, "--path", PROJECT, "--windowed", "--resolution", size, "res://rendering/demo/demo.tscn",
                                "--", f"--out={path}", *extra], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)
            a, b = load(path), load(os.path.join(ref, size, png))
            err = abs(a - b)
            if name.startswith("sky"):
                regions = {"sky": ~ui}
            else:
                sky = load(os.path.join(ref, size, "sky/sky_color5.png"))
                ca, cb = classify(a, sky), classify(b, sky)
                mask = ui.copy()
                if name == "game":
                    mask[int(h * .88):] = True  # score label
                edge = np.zeros_like(mask)
                for c in range(6):
                    edge |= grow(ca != c, 1) & (ca == c) | grow(cb != c, 1) & (cb == c)
                same = ~mask & ~edge & (ca == cb)
                regions = {n: same & (ca == i) for i, n in enumerate(LIMITS)}
                regions["edges and differing"] = ~mask & ~same
            for region, m in regions.items():
                if not m.any():
                    continue
                e = err[m]
                bad = region in LIMITS and e.mean() > LIMITS[region]
                failed |= bad
                print(f"{size:9}{name:14}{region:21}{m.sum():8} px  mean {e.mean():6.2f}  p99 {np.percentile(e.max(1), 99):5.0f}  max {e.max():4}"
                      f"  bias {np.round((a - b)[m].mean(0), 2)}{'  FAIL' if bad else ''}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
