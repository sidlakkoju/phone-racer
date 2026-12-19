"""Render the desktop forest atlas from the five Poly Haven models in CREDITS.md.

Run with Python 3, Numba, NumPy and Pillow. Downloads about 600 MB of CC0
geometry and textures to art/env/source on first use. The CPU rasterizer only
needs a depth buffer, the diffuse map, and the alpha cutout. Twelve skylight
directions bake the contact shadows inside each spray. The game shades the
larger branches and whole trees dynamically.
"""

import json
import os
from math import cos, floor, sin, sqrt
from pathlib import Path
from shutil import copyfileobj
from urllib.request import urlopen

# For very tall arrays with only three columns the threading overhead
# exceeds the cost of the matrix products.
os.environ["OPENBLAS_NUM_THREADS"] = "1"

import numpy as np
from numba import njit
from PIL import Image

ROOT = Path(__file__).resolve().parents[3]
CACHE = ROOT / "art/env/source/branches"
ATLAS = ROOT / "game/tools/woodland/branches.webp"


def download(path):
    target = CACHE / Path(path).name
    if not target.is_file():
        url = "https://dl.polyhaven.org/file/ph-assets/Models/" + path
        partial = target.with_suffix(".partial")
        with urlopen(url, timeout=120) as src, partial.open("wb") as dst:
            copyfileobj(src, dst)
        partial.replace(target)
    return target


def model(name, index):
    """Read positions, UVs and triangle indices of a single unplaced plant."""
    gltf = json.loads(download(f"gltf/1k/{name}/{name}_1k.gltf").read_bytes())
    resolution = "4k" if name == "shrub_03" else "8k"
    binary = download(f"gltf/{resolution}/{name}/{name}.bin")
    data = np.memmap(binary, mode="r", dtype=np.uint8)

    def array(i):
        accessor = gltf["accessors"][i]
        view = gltf["bufferViews"][accessor["bufferView"]]
        start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        dtype = {5125: np.uint32, 5123: np.uint16, 5126: np.float32}[
            accessor["componentType"]
        ]
        columns = {"VEC2": 2, "VEC3": 3, "SCALAR": 1}[accessor["type"]]
        count = accessor["count"] * columns
        return np.frombuffer(data, dtype=dtype, offset=start, count=count).reshape(
            -1, columns
        )

    for part in gltf["meshes"][index]["primitives"]:
        attributes = part["attributes"]
        if "TEXCOORD_0" not in attributes:
            continue
        material = gltf["materials"][part["material"]]["name"]
        yield (
            material,
            array(attributes["POSITION"]),
            array(attributes["TEXCOORD_0"]),
            array(part["indices"]).reshape(-1, 3),
        )


def source(name, index):
    parts = []
    bark = np.array([[[90, 75, 61, 255]]], np.uint8)
    prefix = {"tree_small_02": "leaves_", "fir_tree_01": "twig_"}.get(name, "")

    def texture(channel):
        return download(f"jpg/1k/{name}/{name}_{prefix}{channel}_1k.jpg")

    foliage = np.array(Image.open(texture("diff")).convert("RGBA"))
    foliage[:, :, 3] = np.asarray(Image.open(texture("alpha")).convert("L"))
    for key, vertices, uv, faces in model(name, index):
        if prefix and prefix[:-1] not in key:
            rgba = bark
        elif key == "searsia_lucida":
            rgba = foliage.copy()
            rgba[:, :, 3] = 255
        else:
            rgba = foliage
        parts.append((vertices, uv, faces.astype(np.int32), rgba))
    return parts


@njit
def raster(v, u, tris, texture, depth, color, emit):
    size = depth.shape[0]
    for a, b, c in tris:
        ax, ay, az = v[a]
        bx, by, bz = v[b]
        cx, cy, cz = v[c]
        x0 = max(0, int(min(ax, bx, cx)) + 1)
        y0 = max(0, int(min(ay, by, cy)) + 1)
        x1 = min(size, int(max(ax, bx, cx)) + 1)
        y1 = min(size, int(max(ay, by, cy)) + 1)
        if x1 <= x0 or y1 <= y0:
            continue
        denom = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        if abs(denom) < 1e-8:
            continue
        for y in range(y0, y1):
            for x in range(x0, x1):
                v1 = ((x - ax) * (cy - ay) - (y - ay) * (cx - ax)) / denom
                if v1 < 0 or v1 > 1:
                    continue
                v2 = ((y - ay) * (bx - ax) - (x - ax) * (by - ay)) / denom
                if v2 < 0 or v2 > 1 - v1:
                    continue
                v0 = 1 - v1 - v2
                z = v0 * az + v1 * bz + v2 * cz
                if z < depth[y, x]:
                    continue
                tx = (
                    floor(
                        (u[a, 0] * v0 + u[b, 0] * v1 + u[c, 0] * v2) * texture.shape[1]
                    )
                    % texture.shape[1]
                )
                ty = (
                    floor(
                        (u[a, 1] * v0 + u[b, 1] * v1 + u[c, 1] * v2) * texture.shape[0]
                    )
                    % texture.shape[0]
                )
                if texture[ty, tx, 3] < 112:
                    continue
                depth[y, x] = z
                if emit:
                    for k in range(4):
                        color[y, x, k] = texture[ty, tx, k]


@njit
def shadow(d, shade, ao, m, shift):
    """Project each visible sample into a sky-facing depth buffer."""
    for y in range(d.shape[0]):
        for x in range(d.shape[1]):
            z = d[y, x]
            if z < -1e3:
                continue
            a = int(x * m[0, 0] + y * m[1, 0] + z * m[2, 0] + shift[0])
            b = int(x * m[0, 1] + y * m[1, 1] + z * m[2, 1] + shift[1])
            h = x * m[0, 2] + y * m[1, 2] + z * m[2, 2] + shift[2]
            if 0 <= a < shade.shape[0] and 0 <= b < shade.shape[1]:
                ao[y, x] += shade[b, a] < h + 2


def render(parts, angle, clip=None, thick=1):
    """Render a tree or an individual spray selected by a sphere in model space."""
    angle = np.deg2rad(angle)
    m = np.array(
        [[cos(angle), 0, sin(angle)], [0, -1, 0], [-sin(angle), 0, cos(angle)]],
        np.float32,
    )
    planes = []
    lo = np.full(3, np.inf)
    hi = -lo
    for p, uv, f, t in parts:
        if clip is not None:
            x, y, z, r = clip
            mask = np.sum((p - [x, y, z]) ** 2, axis=1) < r * r
            f = f[mask[f[:, 0]]]
            if not len(f):
                continue
            keys, remap = np.unique(f.reshape(-1), return_inverse=True)
            p, uv, f = p[keys], uv[keys], remap.astype(np.int32).reshape(-1, 3)
        v = p @ m
        lo = np.minimum(lo, v.min(0))
        hi = np.maximum(hi, v.max(0))
        planes.append((v, uv, f, t))
    ext = hi - lo
    centre = (hi + lo) / 2
    planes = [
        (np.ascontiguousarray(p - centre, dtype=np.float32), u, f, t)
        for p, u, f, t in planes
    ]

    def project(size, mtx, emit):
        offset = np.array([size * 0.5, size * 0.5, 0], np.float32)
        depth = np.full((size, size), -1e5, np.float32)
        color = np.zeros((size, size, 4), np.uint8)
        for p, uv, f, t in planes:
            raster(p @ mtx + offset, uv, f, t, depth, color, emit)
        return depth, color

    size = 1536
    p = np.diag(
        [size * 0.974 / ext[0], size * 0.974 / ext[1], size * 0.974 / ext.max()]
    ).astype(np.float32)
    d, color = project(size, p, True)
    ao = np.zeros_like(d)
    rays = 12
    N = 640
    for k in range(rays):
        a = 2.39996 * k
        c = (k + 0.3) / rays
        s = sqrt(1 - c * c)
        direction = [s * cos(a), -c, s * sin(a)]
        tangent = [sin(a), 0, -cos(a)]
        normal = np.cross(direction, tangent)
        sun = np.array([tangent, normal, direction], np.float32).T.copy() * np.float32(
            N / np.linalg.norm(ext)
        )
        zbuf, _ = project(N, sun, False)
        m = np.linalg.inv(p) @ sun
        shift = (
            np.array([N * 0.5, N * 0.5, 0]) - np.array([size * 0.5, size * 0.5, 0]) @ m
        )
        shadow(d, zbuf, ao, m, shift)
    lift = 0.47 + 0.76 * ao / rays
    color[:, :, :3] = np.minimum(color[:, :, :3] * lift[:, :, None], 255).astype(
        np.uint8
    )
    panel = Image.fromarray(color).resize((512, 512), Image.Resampling.BOX)
    data = np.array(panel)
    data[:, :, 3] = np.clip(data[:, :, 3] * float(thick), 0, 255)
    return Image.fromarray(data)


def panels():
    # Cells 0–3 wrap the tips of the deciduous branches. Exclude the
    # source trunk where it would create a disconnected branch stub.
    oak = source("tree_small_02", 0)
    yield render(oak, 36, (0.05, 4.15, 0.6, 1.1))
    yield render(oak[:2], 180, (0.25, 4.55, 0.72, 1.4), 1.05)
    yield render(oak[:2], 33, (-0.4, 4.24, -0.5, 1.1), 1.05)
    yield render(oak[:2], 100, (0.1, 4.6, 0.1, 1.5), 1.05)
    # Cells 4–7 form the horizon belt.
    yield render(oak, 35)
    yield render(oak, 105)
    del oak
    fir = source("fir_tree_01", 0)
    yield render(fir, 42, thick=1.32)
    yield render(source("fir_tree_01", 1), 60, thick=1.32)
    # Cells 8–11 cover the lower slope. The final row combines three
    # types of fir spray with a flowering stalk for the understory.
    for i in range(3):
        yield render(source("searsia_lucida", i), 25 + 93 * i, thick=1.25)
    yield render(source("fern_02", 0), 18, thick=1.28)
    yield render(fir, 16, (-2.6, 8.2, -0.4, 1.7), 1.2)
    yield render(fir, 45, (0, 17.4, 0.22, 2.4), 1.2)
    yield render(fir, 40, (0.3, 17, 0, 1.96), 1.22)
    yield render(source("shrub_03", 0), -12, thick=1.28)


if __name__ == "__main__":
    CACHE.mkdir(parents=True, exist_ok=True)
    atlas = Image.new("RGBA", (2048, 2048))
    for i, panel in enumerate(panels()):
        atlas.paste(panel, (i % 4 * 512, i // 4 * 512))
    atlas.save(ATLAS, quality=93, method=6)
