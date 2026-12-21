# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Bake the GT3 RS tyre mould. Run with uv run sidewall.py."""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

GAME = Path(__file__).resolve().parents[5] / "game"
FONT = GAME / "ui/fonts/InterTight.ttf"
OUT = GAME / "tools/rain/assets/gt3_sidewall.png"


def band(size):
    # Half a revolution, unrolled at about two pixels per millimetre.
    mould = Image.new("L", (2048, 128), 0)
    pen = ImageDraw.Draw(mould)

    def label(x, y, text, height, weight=800):
        face = ImageFont.truetype(str(FONT), height)
        face.set_variation_by_axes([weight])
        pen.text((x, y), text, fill=255, font=face, anchor="mm")

    label(358, 49, "MICHELIN", 60, 900)
    label(667, 53, size, 34)
    label(466, 90, "RADIAL    •    TUBELESS    •    EXTRA LOAD", 17)
    label(1360, 50, "PILOT SPORT CUP 2", 42)
    label(1350, 88, "OUTSIDE", 18)
    label(1774, 54, "MICHELIN", 44, 900)
    for start, count in ((14, 8), (832, 12)):
        for i in range(count):
            x, y = start + i * 22, 30 + i % 2 * 22
            pen.rectangle((x, y, x + 21, y + 21), 155)
    for i in range(1546, 1650, 7):
        pen.line((i, 33, i, 79), fill=125, width=2)
    for y in (11, 16, 108, 116):
        pen.line((0, y, 2047, y), fill=125, width=2)

    # Keep both slope channels and the height in a single mipmapped lookup.
    # Positive v runs towards the hub. The shader builds the frame on the tyre.
    skew = mould.transform(mould.size, Image.Transform.AFFINE,
                            (1, .21, -12, 0, 1, 0), resample=Image.Resampling.BICUBIC)
    h = np.asarray(skew, dtype=float)
    slopes = [(np.roll(h, 1, axis) - np.roll(h, -1, axis)) * .45 + 128 for axis in (1, 0)]
    packed = np.dstack((*slopes, h)).astype(np.uint8)
    packed[:, -128:] = (128, 128, 0)
    return packed


def cap():
    # Slanted, joined outline on the centre lock, separate from the tyre mould.
    stamp = Image.new("L", (128, 128))
    points = [(13, 75), (32, 52), (65, 52), (69, 53), (70, 56), (64, 65),
              (60, 67), (53, 67), (51, 70), (82, 70), (89, 67), (69, 66),
              (73, 60), (81, 54), (89, 52), (115, 52), (110, 58), (93, 58),
              (88, 60), (86, 62), (108, 62), (100, 71), (93, 74), (86, 75),
              (57, 75), (44, 72), (37, 70), (44, 61), (53, 61), (56, 58),
              (41, 58), (27, 75), (13, 75)]
    ImageDraw.Draw(stamp).line(points, fill=255, width=3, joint="curve")
    return stamp


if __name__ == "__main__":
    atlas = np.vstack((band("275/35 ZR 20"), band("335/30 ZR 21")))
    atlas[:128, -128:, 2] = np.asarray(cap())
    Image.fromarray(atlas).save(OUT)
