"""Bake eight original tree cutouts for the distant circuit landscape.

Run with Python 3, NumPy and Pillow. Work in 3D, growing individual limbs
and sprays of leaves. Integrate the density of the crown towards the sky to
bake soft self-shadowing, then rasterise the view in depth order. The engine
only needs one quad per tree. Units are fractions of total tree height.

Cells are square with a centred root at (256, 504). Woodland.ASPECT restores
their natural widths. Preserve row order for the groves in Woodland.build.
The first row has four broadleaf trees, the second two poplars and two conifers.
"""

from math import cos, pi, sin
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw


SIZE = 512
SS = 3
GOLDEN_ANGLE = 2.399963
LEAVES_PER_SHOOT = 17
SUNLIT = (
    (129, 149, 65), (108, 140, 65), (139, 153, 73), (121, 145, 75),
    (125, 145, 77), (145, 156, 82), (103, 129, 80), (88, 117, 72),
)
ATLAS = Path(__file__).resolve().parents[3] / "game/env/surfaces/woodland.png"


def radial(angle, radius, up):
    return np.array([radius * cos(angle), up, radius * sin(angle)])


class Tree:
    def __init__(self, species):
        self.species = species
        self.rng = np.random.default_rng(211 + 31 * species)
        self.bark = []
        self.tips = []
        if species < 4:
            self.broadleaf()
        elif species < 6:
            self.poplar()
        else:
            self.conifer()

    def stem(self, root, direction, width, steps=4, taper=0.7, bend=0.036):
        """Taper a branch and wander either side of its axis."""
        offset = self.rng.normal(0, bend * np.linalg.norm(direction), (steps + 1, 3))
        offset[0] = offset[-1] = 0
        path = root + np.linspace(0, 1, steps + 1)[:, None] * direction + offset
        widths = width * np.linspace(1, 1 - taper, steps + 1)
        for i in range(steps):
            self.bark.append((path[i], path[i + 1], widths[i], widths[i + 1]))
        return path

    def trunk(self, height, branches, width, sway):
        p = np.zeros(3)
        w = 1.58 * width
        for i in range(branches):
            q = p + radial(self.rng.uniform(0, 2 * pi), sway, height / branches)
            tip = width * ((1 - (i + 1) / branches) ** 0.7 + (0.12 if i == 0 else 0))
            self.bark.append((p, q, w, tip))
            w = tip
            p = q
            yield p, i

    def bough(self, root, d, width, order):
        """A scaffold limb divides into finer, upward-reaching sprays."""
        rand = self.rng.uniform
        path = self.stem(root, d, width)
        if order == 0:
            self.tips.append((root, path[-1]))
            return
        length = np.linalg.norm(d)
        for k in range(5):
            start = path[min(1 + k, 4)]
            angle = k * GOLDEN_ANGLE + 17 * root[0] + rand(-0.8, 0.8)
            side = radial(angle, rand(0.24, 0.48), rand(-0.2, 0.38))
            delta = d * rand(0.22, 0.36) + length * side
            self.bough(start, delta, width * 0.46, order - 1)

    def broadleaf(self):
        rand = self.rng.uniform
        if self.species in (0, 3):
            # Fork low into several heavy scaffold limbs, then crown each one.
            oak = self.species == 0
            height = 0.21 if oak else 0.32
            base = self.stem(np.zeros(3), np.array([0.008, height, 0]), 0.055 if oak else 0.044, 8, taper=0.38, bend=0.006)[-1]
            for j in range(4 if oak else 3):
                angle = j * GOLDEN_ANGLE + 0.35
                direction = radial(angle, rand(0.17, 0.27) if oak else rand(0.07, 0.17), rand(0.29, 0.45))
                path = self.stem(base, direction, 0.026 if oak else 0.020, 9, bend=0.017)
                for k in range(2, 10):
                    a = angle + rand(-1.4, 1.4)
                    r = rand(0.1, 0.19) * (1.6 - k / 9)
                    b = radial(a, r, rand(0.035, 0.17) if oak else rand(0.07, 0.21))
                    self.bough(path[k], b, 0.013, 3)
            if oak:
                leader = self.stem(base, np.array([0, 0.51, 0.03]), 0.026, 8, bend=0.022)
                for k in range(4, 9):
                    self.bough(leader[k], radial(k * GOLDEN_ANGLE, 0.13, 0.105), 0.014, 3)
            return
        height, count, bottom, width, sweep = (
            (0.92, 30, 3, 0.036, 0.21) if self.species == 1 else (0.85, 24, 5, 0.039, 0.28)
        )
        for p, i in self.trunk(height, count, width, 0.006):
            if i < bottom:
                continue
            f = (i - bottom) / (count - bottom)
            angle = i * GOLDEN_ANGLE + rand(-0.42, 0.42)
            extent = (1 - f ** 1.6) ** 0.48
            rise = rand(0.08, 0.21) * (1 - 0.53 * f)
            d = radial(angle, sweep * extent * rand(0.80, 1.1), rise)
            self.bough(p, d, 0.018 * (1 - 0.66 * f), 3)

    def poplar(self):
        rand = self.rng.uniform
        for p, i in self.trunk(0.96, 68, 0.019, 0.0008):
            if i < (8 if self.species == 4 else 15):
                continue
            f = i / 68
            angle = i * GOLDEN_ANGLE + rand(-0.6, 0.6)
            length = rand(0.12, 0.24) * min(1, (1 - f) * 5)
            d = radial(angle, rand(0.037, 0.075) * (1 - f ** 3), length)
            path = self.stem(p, d, 0.005, 8)
            for k in range(2, 9):
                twig = radial(angle + rand(-1.5, 1.5), rand(0.01, 0.03), rand(0.02, 0.062))
                self.bough(path[k], twig, 0.0025, 1)

    def conifer(self):
        rand = self.rng.uniform
        pine = self.species == 6
        for p, i in self.trunk(1, 32, 0.026, 0.003 if pine else 0.001):
            if i < (16 if pine else 5):
                continue
            f = i / 32
            extent = 0.26 * sin((f - 0.37) * 4.9) ** 0.7 if pine else 0.28 * (1 - f) ** 1.15
            for j in range(3 if pine else 6):
                angle = i * GOLDEN_ANGLE + j * 1.57 + rand(-0.4, 0.4)
                r = extent * rand(0.54, 1.04)
                slope = rand(-0.12, 0.22) if pine else rand(-0.56, 0.06)
                d = radial(angle, r, r * slope)
                path = self.stem(p, d, 0.006, 10)
                for k in range(2, 11):
                    a = angle + (-1) ** k * rand(0.5, 1.2)
                    reach = r * rand(0.12, 0.32)
                    up = rand(0.015, 0.064) if pine else rand(-0.038, 0.012) * min(1, (1 - f) * 6)
                    b = radial(a, reach, up)
                    self.bough(path[k], b, 0.0018, 1 if pine else 0)

    def leaves(self):
        """Cluster leaves into little shoots around the terminal twigs."""
        rand = self.rng
        tips = np.array(self.tips)
        a, b = tips[:, 0], tips[:, 1]
        shoots = a[:, None] + (b - a)[:, None] * rand.uniform(0.1, 1.2, (len(a), 6, 1))
        radius = 0.013 if self.species < 4 else 0.007
        if self.species == 7:
            radius *= np.clip((1 - a[:, 1]) * 6, 0.68, 1)[:, None, None]
        shoots += rand.normal(0, radius, shoots.shape)
        shape = (*shoots.shape[:2], LEAVES_PER_SHOOT, 3)
        scatter = np.expand_dims(radius, -1) * 0.53
        leaves = shoots[:, :, None] + rand.normal(0, scatter, shape)
        return leaves.reshape(-1, 3)

    def shade(self, leaves):
        """Optical depth towards three areas of sky. Skew the voxel grid so
        each column follows the light direction, then sum down the column."""
        x, y, z = leaves.T
        light = np.zeros(len(leaves))
        for dx, dz, weight in ((-0.28, 0.6, 0.46), (0.85, -0.25, 0.22), (0.1, 1.65, 0.32)):
            xyz = np.stack((x - y * dx, z - y * dz, -y))
            cell = 0.015
            ix = ((xyz - xyz.min(axis=1, keepdims=True)) / cell).astype(int)
            size = ix.max(axis=1) + 1
            index = np.ravel_multi_index(ix, size)
            vol = np.bincount(index, minlength=size.prod()).reshape(size)
            above = np.cumsum(vol, axis=2) - 0.5 * vol
            light += weight * np.exp(-0.034 * above.ravel()[index])
        if self.species >= 4:
            light *= 1.14
        light *= self.rng.uniform(0.58, 1.36, len(leaves))
        count = len(leaves) // LEAVES_PER_SHOOT
        light *= self.rng.uniform(0.77, 1.25, count).repeat(LEAVES_PER_SHOOT)
        rgb = np.array([17, 28, 18]) + light[:, None] * (np.array(SUNLIT[self.species]) - [17, 28, 18])
        rgb += self.rng.normal(0, 1, (count, 1)).repeat(LEAVES_PER_SHOOT, axis=0) * [6, 3, 1]
        return np.clip(rgb, 0, 255).astype(np.uint8)

    @staticmethod
    def wood(draw, a, b, w, tip, scale, offset):
        ab = b - a
        p, q = a * scale + offset, b * scale + offset
        if w * SS * SIZE < 3:
            draw.line([tuple(p), tuple(q)], (49, 43, 34), max(1, round(w * SS * SIZE)))
            return
        if abs(ab[0]) < 0.45 * abs(ab[1]):
            n = np.array([0.5, 0.0])
        else:
            n = np.array([ab[1], -ab[0]]) * (0.5 / np.linalg.norm(ab))
        n *= scale
        # A narrow overlap hides seams where a branch changes direction.
        q += (q - p) * 0.04
        for left, right, level in [(-1, 1, 44), (-0.87, 0.5, 59), (-0.71, 0.02, 77), (-0.63, -0.38, 91)]:
            xy = [p + n * w * left, p + n * w * right, q + n * tip * right, q + n * tip * left]
            draw.polygon([tuple(v) for v in xy], (level, level - 6, level - 14))

    def render(self):
        leaves = self.leaves()
        color = self.shade(leaves)
        x, y, z = leaves.T
        scale = SS * np.array([240 / (abs(x).max() + 0.004), -488 / y.max()])
        offset = SS * np.array([256, 504])
        image = Image.new("RGBA", (SS * SIZE, SS * SIZE))
        draw = ImageDraw.Draw(image)
        # Flatten the projected leaf sprays into small, individually angled blades.
        pos = leaves[:, :2] * scale + offset
        length = self.rng.uniform(0.0013, 0.0033, len(leaves))
        angle = self.rng.normal(0, 0.8, len(leaves))
        d = np.stack([np.cos(angle), np.sin(angle)], axis=1) * length[:, None]
        n = d[:, ::-1] * [-0.5, 0.5]
        blade = np.stack([pos + v * scale for v in (d, n, -d, -n)], axis=1).astype(int)
        blades = blade.reshape(-1, 8).tolist()
        colors = color.tolist()
        bark_depth = [(a[2] + b[2]) / 2 for a, b, w, tip in self.bark]
        for i in np.argsort(np.concatenate((z, bark_depth))):
            if i < len(z):
                draw.polygon(blades[i], tuple(colors[i]))
            else:
                a, b, w, tip = self.bark[i - len(z)]
                self.wood(draw, a[:2], b[:2], w, tip, scale, offset)
        # Bark has a stronger red channel than green. Add long vertical fissures.
        pixels = np.array(image)
        mask = (pixels[:, :, 0] > pixels[:, :, 1]) & (pixels[:, :, 3] > 0)
        grain = np.zeros(mask.shape)
        for w, h, amount in ((430, 38, 14), (1010, 350, 12), (164, 88, 9)):
            rough = self.rng.normal(0, amount, (h, w)).astype(np.float32)
            grain += np.asarray(Image.fromarray(rough).resize(image.size, Image.Resampling.BICUBIC))
        pixels[mask, :3] = np.clip(pixels[mask, :3] + grain[mask, None], 0, 255)
        image = Image.fromarray(pixels)
        image = image.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
        # Leave a green bleed in empty texels so distant mip levels don't have a black outline.
        pixels = np.array(image)
        pixels[pixels[:, :, 3] == 0, :3] = (58, 75, 41)
        return Image.fromarray(pixels)


if __name__ == "__main__":
    atlas = Image.new("RGBA", (4 * SIZE, 2 * SIZE))
    for i in range(len(SUNLIT)):
        atlas.paste(Tree(i).render(), (i % 4 * SIZE, i // 4 * SIZE))
    atlas.save(ATLAS)
