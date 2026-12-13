"""Bake twelve original tree cutouts for the distant circuit landscape.

Run with Python 3, NumPy and Pillow. Work in 3D, growing individual limbs
and sprays of leaves. Integrate the density of the crown towards the sky to
bake soft self-shadowing, then rasterise the view in depth order. The engine
only needs one quad per tree. Units are fractions of total tree height.

The lower row packs slender trees two to a square. Giving them a similar
number of texels per metre on both axes keeps mip selection from blurring away
the tops. Preserve the species order for Woodland.ASPECT and Woodland.build.
The first row has four broadleaf trees. The second has two poplars, two birches,
then two pines and two cedars.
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
    (126, 145, 68), (103, 133, 68), (132, 148, 70), (116, 140, 73),
    (123, 142, 79), (137, 152, 81), (129, 146, 64), (150, 158, 88),
    (91, 114, 69), (98, 122, 78), (92, 114, 85), (84, 111, 68),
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
        elif species < 8:
            self.birch()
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
        bottom = 7 if self.species == 4 else 12
        for p, i in self.trunk(0.98, 56, 0.020, 0.0015):
            if i < bottom:
                continue
            f = (i - bottom) / (56 - bottom)
            # The boughs reach their full span low on the crown. Let the upper
            # branches shorten *and* narrow around the leader, including the
            # side twigs. Long twigs at the very top make a flat-topped hedge.
            taper = (1 - f ** 2) ** 0.85
            angle = i * GOLDEN_ANGLE + rand(-0.48, 0.48)
            length = rand(0.105, 0.22) * taper
            d = radial(angle, rand(0.069, 0.129) * taper, length)
            path = self.stem(p, d, 0.005, 8)
            for k in range(2, 9):
                twig = radial(angle + rand(-1.5, 1.5), rand(0.02, 0.06), rand(0.03, 0.075))
                self.bough(path[k], twig * taper, 0.0025, 1)

    def birch(self):
        rand = self.rng.uniform
        # Light through the gaps between hanging sprays and slender stems.
        for p, i in self.trunk(0.95, 34, 0.021, 0.006):
            if i < (4 if self.species == 6 else 10):
                continue
            f = i / 34
            angle = i * GOLDEN_ANGLE + rand(-0.55, 0.55)
            taper = (1 - f ** 2) ** 0.59
            d = radial(angle, rand(0.106, 0.185) * taper, rand(0.04, 0.21) * taper)
            path = self.stem(p, d, 0.009 * taper, 7)
            for k in range(3, 8):
                a = angle + rand(-1.5, 1.5)
                b = radial(a, rand(0.022, 0.065), rand(-0.11, -0.005))
                self.bough(path[k], b * taper, 0.0028, 2)

    def conifer(self):
        rand = self.rng.uniform
        pine = self.species < 10
        bottom = (14, 10, 8, 5)[self.species - 8]
        for p, i in self.trunk(1, 36, 0.023, 0.004 if pine else 0.002):
            if i < bottom:
                continue
            f = (i - bottom) / (36 - bottom)
            # An open underside and distinct whorls of branches. Vary the
            # silhouette of each tier and let it break up in places.
            extent = (1 - f ** (2.4 if pine else 1.2)) ** (0.69 if pine else 0.88)
            tier = rand(0.68, 1.24) * (0.64 if i % 3 == 0 else 1.0)
            if pine:
                tier *= 0.58 + 0.42 * min(f * 5, 1.0)
            for j in range(3 if pine else 5):
                angle = i * GOLDEN_ANGLE + j * 1.57 + rand(-0.4, 0.4)
                r = 0.205 * extent * tier * rand(0.55, 1.04)
                slope = rand(-0.14, 0.34) if pine else rand(-0.24, 0.22)
                d = radial(angle, r, r * slope)
                path = self.stem(p, d, 0.005, 10)
                for k in range(2, 11):
                    a = angle + (-1) ** k * rand(0.5, 1.2)
                    reach = r * rand(0.16, 0.34)
                    up = rand(0.012, 0.06) if pine else rand(-0.035, 0.035) * extent
                    self.bough(path[k], radial(a, reach, up), 0.0018, 1 if pine else 0)

    def leaves(self):
        """Cluster leaves into little shoots around the terminal twigs."""
        rand = self.rng
        tips = np.array(self.tips)
        a, b = tips[:, 0], tips[:, 1]
        shoots = a[:, None] + (b - a)[:, None] * rand.uniform(0.1, 1.2, (len(a), 6, 1))
        radius = 0.013 if self.species < 4 else 0.007
        if self.species in (6, 7):
            radius = 0.0085
        if self.species >= 10:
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
        # Smaller leaves let more light through the birches.
        extinction = 0.022 if self.species in (6, 7) else 0.034
        for dx, dz, weight in ((-0.28, 0.6, 0.46), (0.85, -0.25, 0.22), (0.1, 1.65, 0.32)):
            xyz = np.stack((x - y * dx, z - y * dz, -y))
            cell = 0.015
            ix = ((xyz - xyz.min(axis=1, keepdims=True)) / cell).astype(int)
            size = ix.max(axis=1) + 1
            index = np.ravel_multi_index(ix, size)
            vol = np.bincount(index, minlength=size.prod()).reshape(size)
            above = np.cumsum(vol, axis=2) - 0.5 * vol
            light += weight * np.exp(-extinction * above.ravel()[index])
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
        width = SIZE if self.species < 4 else SIZE // 2
        # Transparent gutters isolate the cutouts at the coarsest mip the
        # shader samples. Keep the tree's foot close to the bottom edge.
        scale = SS * np.array([(width / 2 - 22) / (abs(x).max() + 0.004), -476 / y.max()])
        offset = SS * np.array([width / 2, 504])
        image = Image.new("RGBA", (SS * width, SS * SIZE))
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
        if self.species in (6, 7):
            grain += 48
        pixels[mask, :3] = np.clip(pixels[mask, :3] + grain[mask, None], 0, 255)
        image = Image.fromarray(pixels)
        image = image.resize((width, SIZE), Image.Resampling.LANCZOS)
        # Leave a green bleed in empty texels so distant mip levels don't have a black outline.
        pixels = np.array(image)
        pixels[pixels[:, :, 3] == 0, :3] = (58, 75, 41)
        return Image.fromarray(pixels)


if __name__ == "__main__":
    atlas = Image.new("RGBA", (4 * SIZE, 2 * SIZE))
    for i in range(len(SUNLIT)):
        pos = (i * SIZE, 0) if i < 4 else ((i - 4) * SIZE // 2, SIZE)
        atlas.paste(Tree(i).render(), pos)
    atlas.save(ATLAS)
