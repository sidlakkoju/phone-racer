"""Textures for the bridge and tunnel kit (see build_structures.py).

    python art/env/scripts/texgen_structures.py     (needs numpy and Pillow)

Writes struct_concrete, struct_stone, struct_brick (each tiles both ways) and the
structures atlas (strips that tile along U) to art/env/source/textures/. The CC0 sources
(ambientCG Concrete034, Bricks076A, Bricks054, Tiles107, Metal041B, Rust009) go in
art/env/source/cc0/<id>/.
"""
import os
import sys
import numpy as np
from PIL import Image, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import texgen
from texgen import Atlas, cc0, tiled, noise, ss, vgrad, streaks, discs, mix, h2n, nadd, ndec, soften, rust_layer


def square(ident, kind, size, gray=False):
    """A CC0 map resampled to size x size, whatever its own shape."""
    a = cc0(ident, kind)
    im = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((size, size), Image.LANCZOS)
    out = np.asarray(im, dtype=np.float32) / 255.0
    return out[..., 0] if gray else out


def rep(a, n):
    return np.tile(a, (n, n) + (1,) * (a.ndim - 2))


def blur(a, r):
    im = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r))
    return np.asarray(im, dtype=np.float32) / 255.0


def build_struct_concrete():
    """Board-marked in-situ concrete, 4 m x 4 m: 0.25 m boards, a pour joint every 2 m, tie holes."""
    A = Atlas("struct_concrete")
    W = 2048
    c = rep(square("Concrete034", "Color", 1024), 2)
    alb = (c - c.mean()) * 0.6 + np.array([0.6, 0.59, 0.56], np.float32)
    rough = rep(square("Concrete034", "Roughness", 1024, True), 2) * 0.4 + 0.52
    nrm = ndec(rep(square("Concrete034", "NormalGL", 1024), 2), 0.5)
    hm = np.zeros((W, W), np.float32)
    rng = np.random.default_rng(411)
    yy = np.arange(W, dtype=np.float32)[:, None] * np.ones((1, W), np.float32)
    xx = np.arange(W, dtype=np.float32)[None, :] * np.ones((W, 1), np.float32)
    board = 128
    tone = np.zeros((W, W), np.float32)
    for b in range(W // board):
        tone[b * board:(b + 1) * board] = rng.uniform(-0.035, 0.035)
    grain = noise(W, W, 6, 256, 412, 4, contrast=2.2)
    alb *= (1.0 + tone + (grain - 0.5) * 0.09)[..., None]
    hm += (grain - 0.5) * 0.6
    fy = (yy % board) / board
    seam = np.exp(-(np.minimum(fy, 1 - fy) * board / 1.6) ** 2)
    lip = ss(0.0, 0.08, fy) * (1 - ss(0.08, 0.5, fy)) * 0.25
    alb = mix(alb, (0.3, 0.29, 0.27), seam * 0.55)
    alb *= (1.0 - lip * 0.12)[..., None]
    hm -= seam * 2.2
    hm += lip * 1.5
    fx = (xx % 1024) / 1024
    joint = np.exp(-(np.minimum(fx, 1 - fx) * 1024 / 3.0) ** 2)
    alb = mix(alb, (0.24, 0.23, 0.22), joint * 0.7)
    hm -= joint * 3.5
    pts = [(256 + 512 * i, 256 + 512 * j, 9.0) for i in range(4) for j in range(4)]
    hole = discs(W, W, pts, 9, 1.2)
    rim = np.clip(discs(W, W, pts, 14, 2.5) - hole, 0, 1)
    alb = mix(alb, (0.14, 0.135, 0.13), hole * 0.9)
    alb = mix(alb, (0.7, 0.69, 0.66), rim * 0.25)
    hm -= hole * 4.0
    pores = discs(W, W, [(rng.uniform(0, W), rng.uniform(0, W), 0) for _ in range(900)], 2, 0.6)
    alb = mix(alb, (0.25, 0.24, 0.23), pores * 0.7)
    hm -= pores * 1.5
    n1 = noise(W, W, 4, 4, 413, 5)
    n2 = noise(W, W, 24, 24, 414, 3)
    alb *= (0.9 + n1 * 0.2)[..., None]
    drip = streaks(W, W, 415, 220, 60, 420, 9, (0, W)) / max(texgen.WEAR, 1e-6)
    alb = mix(alb, (0.3, 0.29, 0.26), np.clip(drip * (0.3 + n2), 0, 1) * 0.22)
    lime = streaks(W, W, 416, 60, 40, 300, 6, (0, W)) / max(texgen.WEAR, 1e-6)
    alb = mix(alb, (0.8, 0.79, 0.75), np.clip(lime * n1, 0, 1) * 0.18)
    A.alb[:] = np.clip(alb, 0, 1)
    A.rough[:] = np.clip(rough + seam * 0.1, 0, 1)
    A.nrm[:] = nadd(nrm, h2n(_wrap_blur(hm), 0.9))
    A.save()


def _wrap_blur(hm):
    return soften(hm, 1)


def build_struct_stone():
    """Rock-faced coursed ashlar, 3 m x 3 m."""
    A = Atlas("struct_stone")
    W = 2048
    c = square("Bricks076A", "Color", W)
    ao = square("Bricks076A", "AmbientOcclusion", W, True)
    n1 = noise(W, W, 3, 3, 421, 4)
    alb = (c - c.mean(axis=(0, 1))) * 0.95 + np.array([0.43, 0.42, 0.38], np.float32)
    alb *= (0.55 + 0.45 * ao)[..., None] * (0.9 + n1 * 0.2)[..., None]
    A.alb[:] = np.clip(alb, 0, 1)
    A.rough[:] = np.clip(square("Bricks076A", "Roughness", W, True) * 0.5 + 0.45, 0, 1)
    A.nrm[:] = ndec(square("Bricks076A", "NormalGL", W), 1.0)
    A.save()


def build_struct_brick():
    """Weathered red stock brick in stretcher bond, 2.1 m x 2.1 m."""
    A = Atlas("struct_brick")
    W = 2048
    c = rep(square("Bricks054", "Color", 1024), 2)
    ao = rep(square("Bricks054", "AmbientOcclusion", 1024, True), 2)
    n1 = noise(W, W, 3, 3, 431, 4)
    n2 = noise(W, W, 12, 12, 432, 3)
    alb = c * (0.6 + 0.4 * ao)[..., None]
    alb = alb * (0.84 + n1 * 0.3)[..., None]
    soot = ss(0.55, 0.9, n2 * 0.6 + n1 * 0.5)
    alb = mix(alb, alb * np.array([0.5, 0.48, 0.47], np.float32), soot * 0.5)
    lime = np.clip(streaks(W, W, 433, 50, 60, 380, 10, (0, W)) / max(texgen.WEAR, 1e-6), 0, 1) * n2
    alb = mix(alb, (0.78, 0.76, 0.72), lime * 0.25)
    A.alb[:] = np.clip(alb * 0.92, 0, 1)
    A.rough[:] = np.clip(rep(square("Bricks054", "Roughness", 1024, True), 2) * 0.4 + 0.55, 0, 1)
    A.nrm[:] = ndec(rep(square("Bricks054", "NormalGL", 1024), 2), 1.0)
    A.save()


def build_structures():
    A = Atlas("structures")
    W = 2048

    # Tunnel wall: glazed tiles above a dark dado, grime rising from the kerb and soot under the roof.
    h = 768
    v = vgrad(W, h)
    t = square("Tiles107", "Color", 512)
    tiles = np.tile(t, (2, 4, 1))[:h, :W]
    tn = ndec(np.tile(square("Tiles107", "NormalGL", 512), (2, 4, 1))[:h, :W], 0.9)
    tr = np.tile(square("Tiles107", "Roughness", 512, True), (2, 4))[:h, :W]
    n1 = noise(W, h, 12, 4, 441, 5)
    n2 = noise(W, h, 80, 30, 442, 3)
    n3 = noise(W, h, 4, 1, 443, 3)
    alb = tiles * np.array([0.8, 0.8, 0.76], np.float32)
    grout = ss(0.86, 0.6, tiles.mean(axis=2))
    alb = mix(alb, (0.28, 0.27, 0.25), grout * 0.8)
    rough = tr * 0.25 + 0.12 + grout * 0.6
    dado = ss(0.2, 0.19, v)
    band = np.exp(-((v - 0.2) / 0.012) ** 2)
    alb = mix(alb, (0.11, 0.12, 0.13), dado)
    alb = mix(alb, (0.75, 0.5, 0.08), band * 0.9)
    rough = mix(rough, 0.6, dado)
    nrm = tn * (1 - dado[..., None]) + texgen.flatn(W, h) * dado[..., None]
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
    splash = ss(0.42, 0.0, v - (n1 - 0.5) * 0.18) * (0.5 + n3 * 0.7)
    alb = mix(alb, (0.2, 0.19, 0.17), np.clip(splash, 0, 1) * 0.6)
    rough = mix(rough, 0.85, np.clip(splash, 0, 1) * 0.8)
    soot = ss(0.72, 1.0, v + (n1 - 0.5) * 0.2)
    alb = mix(alb, (0.1, 0.1, 0.1), soot * 0.65)
    rough = mix(rough, 0.9, soot * 0.7)
    dr = np.clip(streaks(W, h, 444, 120, 80, 420, 9, (0, 200)) / max(texgen.WEAR, 1e-6), 0, 1)
    alb = mix(alb, (0.22, 0.2, 0.17), dr * (0.4 + n2 * 0.6) * 0.45)
    alb *= (0.9 + n3 * 0.15)[..., None]
    A.put("st_tile_wall", alb, rough, np.zeros((h, W), np.float32), nrm)

    # Tunnel roof: sooty concrete soffit.
    h = 256
    c = tiled("Concrete034", "Color", W, h, 0.5)
    n1 = noise(W, h, 10, 2, 451, 5)
    n2 = noise(W, h, 60, 8, 452, 3)
    alb = (c - c.mean()) * 0.5 + np.array([0.3, 0.295, 0.285], np.float32)
    alb *= (0.7 + n1 * 0.5)[..., None]
    alb = mix(alb, (0.07, 0.07, 0.07), ss(0.5, 0.9, n2) * 0.5)
    A.put("st_ceiling", alb, np.full((h, W), 0.92, np.float32), np.zeros((h, W), np.float32),
          ndec(tiled("Concrete034", "NormalGL", W, h, 0.5), 0.5))

    # Painted riveted steel plate: rivet rows along both edges, chipped paint and rust runs.
    for reg, h, rows, seed in (("st_steel", 384, (0.07, 0.93), 461), ("st_steel_plain", 128, (0.5,), 462)):
        fine = tiled("Metal041B", "NormalGL", W, h, 0.5)
        n1 = noise(W, h, 10, max(1, 10 * h // W), seed, 5)
        n2 = noise(W, h, 90, max(2, 90 * h // W), seed + 1, 3)
        n3 = noise(W, h, 3, 1, seed + 2, 3)
        v = vgrad(W, h)
        alb = np.ones((h, W, 3), np.float32) * np.array([0.09, 0.2, 0.15], np.float32)
        alb *= (0.8 + n1 * 0.3 + (n2 - 0.5) * 0.12)[..., None]
        rough = 0.42 + n1 * 0.2
        metal = np.zeros((h, W), np.float32)
        hm = np.zeros((h, W), np.float32)
        pts = [(64 + 128 * i, (1 - r) * h, 0) for i in range(16) for r in rows]
        head = discs(W, h, pts, 11, 1.0)
        shade = np.clip(discs(W, h, [(p[0], p[1] + 5, 0) for p in pts], 14, 2.5) - head, 0, 1)
        alb = mix(alb, alb * 0.55, shade * 0.6)
        alb = mix(alb, alb * 1.25, head * 0.5)
        hm += discs(W, h, pts, 11, 2.2) * 5.0
        rust = rust_layer(W, h, seed % 7)
        chip = ss(0.72, 0.86, n2 * 0.7 + n1 * 0.4) * (0.4 + 0.6 * np.maximum(np.exp(-((v - 0.03) / 0.07) ** 2), np.exp(-((v - 0.97) / 0.07) ** 2)))
        run = np.zeros((h, W), np.float32)
        yy = np.arange(h, dtype=np.float32)[:, None]
        rng = np.random.default_rng(seed)
        for p in pts:
            if rng.random() < 0.45:
                continue
            ln = rng.uniform(30, 150)
            xs = np.arange(int(p[0] - 9), int(p[0] + 10)) % W
            prof = np.exp(-(np.arange(len(xs)) - 9) ** 2 / 20.0)[None, :]
            fade = np.clip(1 - (yy - p[1]) / ln, 0, 1) ** 1.4 * (yy >= p[1])
            run[:, xs] = np.maximum(run[:, xs], fade * prof * rng.uniform(0.3, 0.8))
        m = np.clip(chip + run * (0.5 + n2 * 0.5), 0, 1)
        alb = mix(alb, rust * 0.75, m * 0.75)
        rough = mix(rough, 0.9, m)
        grime = ss(0.3, 0.0, v) * (0.4 + n3 * 0.6)
        alb = mix(alb, (0.1, 0.1, 0.09), grime * 0.45)
        A.put(reg, alb, rough, metal, nadd(ndec(fine, 0.25), h2n(hm, 0.9)))

    # Planting soil.
    h = 256
    n1 = noise(W, h, 40, 5, 471, 5, contrast=2.4)
    n2 = noise(W, h, 300, 38, 472, 3, contrast=2.6)
    alb = np.ones((h, W, 3), np.float32) * np.array([0.16, 0.12, 0.085], np.float32)
    alb *= (0.55 + n1 * 0.5 + n2 * 0.5)[..., None]
    A.put("st_soil", alb, np.full((h, W), 0.95, np.float32), np.zeros((h, W), np.float32), h2n(n2 * 4 + n1 * 2, 1.0))

    A.save()


if __name__ == "__main__":
    for k in sys.argv[1:] or ["struct_concrete", "struct_stone", "struct_brick", "structures"]:
        globals()["build_" + k]()
        print("built", k)
