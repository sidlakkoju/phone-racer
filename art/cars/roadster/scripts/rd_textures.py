# /// script
# dependencies = ["numpy", "pillow"]
# ///
"""Generate original tileable material maps and print artwork. Run with uv run rd_textures.py."""
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "textures"
FONTS = ROOT.parents[2] / "game/ui/fonts"


def font(size, weight=500, mono=False):
    f = ImageFont.truetype(str(FONTS / ("JetBrainsMono.ttf" if mono else "InterTight.ttf")), size)
    f.set_variation_by_axes([weight])
    return f


def grey(name, v):
    Image.fromarray(np.clip(v, 0, 255).astype('uint8')).convert("RGB").save(OUT / (name + '.png'))


def normal(name, h):
    x = np.roll(h, 1, 1) - np.roll(h, -1, 1)
    y = np.roll(h, -1, 0) - np.roll(h, 1, 0)
    a = np.dstack((x, y, np.ones_like(y)))
    a /= np.linalg.norm(a, axis=2)[..., None]
    Image.fromarray(np.rint(127.5 + a * 127.5).astype('uint8')).save(OUT / (name + '_n.png'))


def carbon():
    # A seamless two-over, two-under twill. Offset the crossover by one
    # tow per row. Vary the highlight along the individual filaments.
    y, x = (np.indices((512, 512)) + .5) / 32
    warp = (np.floor(x) - np.floor(y)) % 4 < 2
    across = np.where(warp, x, y)
    along = np.where(warp, (np.floor(x)+1-y) % 4, (np.floor(y)+3-x) % 4)
    crown = np.sin(np.pi*(across % 1)) ** .38
    roll = np.sin(np.pi*along/2)
    fibre = np.cos(math.tau*(across*9 + .06*roll))
    value = 24 + crown*(13 + 8*roll + 3*fibre + np.where(warp, 7, 0))
    grey("carbon_weave", value)
    normal("carbon_weave", crown*(.48+.53*roll+.025*fibre))


def textiles():
    rng = np.random.default_rng(408)
    # Periodic value noise across several scales for the nap and the underlying grain.
    def nap(n):
        a = rng.standard_normal((n, n))
        k = np.arange(512) * n / 512
        i, t = k.astype(int), k % 1
        t = t * t * (3 - 2 * t)
        for _ in range(2):
            a = (a[:, i] * (1 - t) + a[:, (i + 1) % n] * t).T
        return a

    fibre = nap(512)
    grain = 0.52 * nap(170) + 0.26 * nap(48) + 0.19 * nap(11) + 0.12 * nap(5)
    grey('microsuede', 190 + 28 * grain + 18 * fibre)
    normal('microsuede', (grain + 0.52 * fibre)[::2, ::2] * 0.095)
    y, x = np.indices((256, 256)) + 0.5
    # Offset perforations in the white seat insert.
    r = np.hypot((x + (y // 16) * 8) % 16 - 8, y % 16 - 8)
    grey('nappa', 237 + 4 * fibre[:256, :256] - 202 * np.clip((3.1 - r) / 1.6, 0, 1))
    normal('nappa', fibre[:256, :256] * 0.023 - 0.95 * np.exp(-(r / 2.6) ** 2))

    # Hoop winding over a pair of helical windings. Keep the fibre direction
    # continuous over the wrap, including where the UV closes on the domes.
    t, u = np.indices(fibre.shape) / 512
    p, q = (16*u + 24*t) % 1, (16*u - 24*t) % 1
    wound = np.where(p + q > 1, p, q)
    tape = np.sin(2*math.pi*wound) + 0.8 * (wound < 0.09)
    hoop = 0.75*np.sin(2*math.pi*48*t) + 0.7*((t*16)%1 < 0.06)
    h = tape * 0.48 + hoop + 0.16 * np.sin(2*math.pi*190*t) + 0.08*fibre
    grey('copv_wind', 32 + 8*h + 2*grain)
    normal('copv_wind', 0.24*h)


def rubber():
    """Unroll the sidewall (first 128 rows) and the shoulder/tread into a single map."""
    img = Image.new("L", (4096, 512), 95)
    d = ImageDraw.Draw(img)
    for y, h in ((5, 125), (12, 70), (15, 140), (103, 130), (107, 72), (119, 138)):
        d.line((0, y, 4095, y), h, 2)
    for start in (0, 2048):
        for i in range(16, 120, 9):
            d.line((start+i, 28, start+i+34, 91), 131, 4)
        for x, size, text in ((178, 66, "P ZERO"), (483, 52, "TROFEO"), (723, 55, "RS"),
                              (984, 29, "ELECT"), (1490, 61, "PIRELLI")):
            d.text((start+x, 60), text, font=font(size, 850), anchor="lm", fill=191)
        d.rectangle((start+1470, 25, start+1768, 28), fill=191)
        d.text((start+1140, 49), "RADIAL    TUBELESS", font=font(18, 650), anchor="lm", fill=157)
        d.text((start+1140, 78), "HIGH PERFORMANCE", font=font(18, 650), anchor="lm", fill=149)
        for x in range(1850, 1990, 7):
            d.line((start+x, 30, start+x-14, 90), 122, 2)
    # Transverse sipes meet the two modelled main grooves.
    for i in range(64):
        x = i*64
        for side in (-1, 1):
            u = x + (29 if side > 0 else 0)
            d.line((u, 320+side*172, u+12, 320+side*125, u+15, 320+side*71), 0, 5)
            if i % 2 == 0:
                d.line((u+14, 320+side*70, u+18, 320+side*42), 28, 3)
    a = np.asarray(img, dtype=float)
    col = 33 + 0.12*(a-95)
    col[a < 45] = 12
    col[:128] += 4
    grey("tyre_sidewall", col)
    normal("tyre_sidewall", (a-95)*.006)


def prints():
    # UV rectangles are in print pixels, with (0,0) at the upper left.
    art = Image.new('RGB', (1024, 512), '#1b2026')
    d = ImageDraw.Draw(art)
    white, muted, orange = '#eef1f2', '#abb1b6', '#ff7534'
    def label(x, y, s, size, fill=white, w=500, mono=False):
        d.text((x, y), s, font=font(size, w, mono), fill=fill, anchor='lt')

    # ID plate on the driver-facing side.
    d.rounded_rectangle((7, 7, 1016, 351), 14, outline=muted, width=3)
    d.rounded_rectangle((28, 28, 995, 102), 6, fill='#d8dadd')
    label(49, 48, 'R O A D S T E R', 45, '#171a1e', 770)
    label(764, 51, 'R O C K E T', 38, '#171a1e', 720)
    label(38, 133, 'COPV', 86, white, 620)
    label(307, 133, '400 L', 86, white, 390)
    d.line((37, 220, 983, 220), muted, 2)
    label(38, 244, 'COMPOSITE OVERWRAPPED PRESSURE VESSEL', 26, muted, 630)
    label(38, 291, 'P/N  RD-400-CF    •    S/N  000084', 24, white, 450, True)
    d.polygon([(623,199), (663,122), (703,199)], fill=orange)
    label(656, 146, '!', 52, '#161a1e', 800)
    label(726, 133, 'CAUTION', 44, orange, 730)
    label(726, 176, 'HIGH PRESSURE', 25, white, 600)
    rng = np.random.default_rng(42)
    x = 704
    while x < 977:
        w = int(rng.integers(2, 8))
        d.rectangle((x, 246, x+w, 318), white)
        x += w + int(rng.integers(3, 7))

    d.rectangle((0, 362, 1023, 511), '#070809')
    d.text((512, 435), 'R O A D S T E R', font=font(102, 590), fill='#ff2131', anchor='mm')
    art.save(OUT / 'insignia.png')


if __name__ == '__main__':
    carbon()
    textiles()
    prints()
    rubber()
