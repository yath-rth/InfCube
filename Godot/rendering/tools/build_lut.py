"""Rebuilds the 1024x32 R8G8B8A8 linear grading LUT that URP's LutBuilderLdr.shader produces for the
project's volume profiles (everything neutral), including its rounding quirks. Output: ../grading_lut.png"""
import os
import numpy as np
from PIL import Image

N = 32


def linear_to_logc(x):
    return 0.244161 * np.log10(np.maximum(5.555556 * x + 0.047996, 0)) + 0.386036


def logc_to_linear(x):
    return (10 ** ((x - 0.386036) / 0.244161) - 0.047996) / 5.555556


def color_balance():
    x = 0.31271
    y = 2.87 * x - 3 * x * x - 0.27509507
    X, Z = x / y, (1 - x - y) / y
    w2 = np.array([0.7328 * X + 0.4296 - 0.1624 * Z, -0.7036 * X + 1.6975 + 0.0061 * Z, 0.0030 * X + 0.0136 + 0.9834 * Z])
    return np.array([0.949237, 1.03542, 1.08728]) / w2


def luminance(c):
    return c @ np.array([0.2126729, 0.7151522, 0.0721750])


def curve(t):
    """128 texel identity curve texture, linearly filtered and clamped."""
    texels = (np.arange(128) / 128.0).astype(np.float16).astype(float)
    return np.interp(t * 128 - 0.5, np.arange(128), texels)


def grade(c):
    to_lms = np.array([[3.90405e-1, 5.49941e-1, 8.92632e-3], [7.08416e-2, 9.63172e-1, 1.35775e-3], [2.31082e-2, 1.28021e-1, 9.36245e-1]])
    to_lin = np.array([[2.85847, -1.62879, -2.48910e-2], [-2.10182e-1, 1.15820, 3.24281e-4], [-4.18120e-2, -1.18169e-1, 1.06867]])
    c = ((c @ to_lms.T) * color_balance()) @ to_lin.T
    c = np.maximum(logc_to_linear(linear_to_logc(c)), 0)
    g = c ** (1 / 2.2)
    g = 2 * g * (1 - 0.5)                      # SoftLight with a 0.5 blend: t = step(0.5, 0.5) = 1
    c = (2 * g * (1 - 0.5)) ** 2.2
    # HSV round trip (saturation and hue curves are neutral; the 1e-4 epsilon stays)
    mx, mn = c.max(-1), c.min(-1)
    d = mx - mn
    s = d / (mx + 1e-4)
    safe = 6 * d + 1e-4
    r, gg, b = c[..., 0], c[..., 1], c[..., 2]
    p = np.where((b <= gg)[..., None], np.stack([gg, b, 0 * b, 0 * b - 1 / 3], -1), np.stack([b, gg, 0 * b - 1, 0 * b + 2 / 3], -1))
    q = np.where((p[..., 0] <= r)[..., None], np.stack([r, p[..., 1], p[..., 2], p[..., 0]], -1), np.stack([p[..., 0], p[..., 1], p[..., 3], r], -1))
    h = np.abs(q[..., 2] + (q[..., 3] - q[..., 1]) / safe)
    k = np.abs(np.mod(h[..., None] + np.array([1, 2 / 3, 1 / 3]), 1) * 6 - 3)
    c = mx[..., None] * (1 + (np.clip(k - 1, 0, 1) - 1) * s[..., None])
    half = 1 / 256
    c = curve(c + half)
    c = curve(c + half)
    return np.clip(c, 0, 1)


def build():
    i = np.arange(N) / (N - 1)
    b, g, r = np.meshgrid(i, i, i, indexing="ij")
    out = np.round(grade(np.stack([r, g, b], -1)) * 255).astype(np.uint8)   # [b][g][r]
    return out


def main():
    lut = build()
    strip = np.concatenate(list(lut), axis=1)   # v = green (row 0 = green 0), x = blue * 32 + red
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "grading_lut.png")
    Image.fromarray(strip, "RGB").save(path)


if __name__ == "__main__":
    main()
