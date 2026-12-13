"""Bake a seamless ring of distant foothills for sky.gdshader (NumPy, Pillow).

The RGB channels hold distance through the haze, diffuse light at midday and
diffuse light at sunset. Keeping these separate lets the game match the hills
to the atmosphere and the light direction, without rendering distant geometry.
"""
from pathlib import Path

import numpy as np
from PIL import Image

W, H = 4096, 256
OUT = Path(__file__).resolve().parents[3] / "game/env/sky/ridgelines.png"


def terrain(r, az):
    # Ridged fractal noise sampled on concentric circles, in kilometres.
    rng = np.random.default_rng(811)
    grid = rng.normal(size=(256, 256)).astype("f")
    x, y = r * np.cos(az), r * np.sin(az)
    height = np.zeros_like(x)
    for i in range(9):
        u, v = x * 0.48, y * 0.48
        a, b = np.floor(u).astype(int), np.floor(v).astype(int)
        u, v = u - a, v - b
        u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
        row = lambda j: grid[j % 256, a % 256] * (1 - u) + grid[j % 256, (a + 1) % 256] * u
        n = row(b) * (1 - v) + row(b + 1) * v
        height += (0.66 - np.abs(n)) * 0.54**i
        x, y = 1.7 * x - 1.17 * y + 2, 1.17 * x + 1.7 * y - 5
    # Leave a saddle under the low afternoon sun at azimuth 120 degrees.
    saddle = 1 - 0.49 * np.exp(7 * (np.cos(az - np.deg2rad(120)) - 1))
    valleys = 0.85 + 0.15 * np.cos(3.0 * az + 0.5)
    return np.maximum(0, (r - 1.8) * (0.132 + height * 0.062)) * saddle * valleys


def bake():
    r = np.linspace(1.8, 11, 900, dtype="f")[:, None]
    az = np.arange(W, dtype="f")[None, :] * (np.pi * 2 / W)
    z = terrain(r, az)
    radial = np.gradient(z, axis=0) / (r[1] - r[0])
    tangent = (np.roll(z, -1, 1) - np.roll(z, 1, 1)) * (W / (4 * np.pi)) / r
    length = np.sqrt(radial**2 + tangent**2 + 1)

    def diffuse(azimuth, elevation):
        phi = np.deg2rad(azimuth) - az
        el = np.deg2rad(elevation)
        slope = radial * np.cos(phi) + tangent * np.sin(phi)
        return np.maximum(0, (np.sin(el) - np.cos(el) * slope) / length)

    # Walk each radial profile from near to far, keeping the first slope
    # to obscure each elevation. Store the lighting at those intersections.
    top = np.maximum.accumulate(np.arctan2(z, r), axis=0)
    angles = np.linspace(0.29, 0, H)
    depth = np.array([np.searchsorted(col, angles) for col in top.T]).T
    index = (depth.clip(max=len(r) - 1), np.arange(W))
    haze = 1 - np.exp(-0.14 * (r[:, 0][index[0]] - 1.7))
    rgba = np.stack([haze, diffuse(315, 48)[index], diffuse(120, 10)[index], depth < len(r)], -1)
    rgba[depth == len(r)] = 0
    Image.fromarray(np.rint(rgba * 255).astype("uint8")).save(OUT)


if __name__ == "__main__":
    bake()
