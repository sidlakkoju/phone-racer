import os
import sys
import glob
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from atlas_layout import R, ATLAS_SIZE, SPONSORS

ENV = os.path.dirname(HERE)
CC0 = os.path.join(ENV, "source", "cc0")
OUT = os.path.join(ENV, "source", "textures")
FONTS = "/System/Library/Fonts/"
F_DIN = (FONTS + "Supplemental/DIN Condensed Bold.ttf", 0)
F_IMPACT = (FONTS + "Supplemental/Impact.ttf", 0)
F_FUTURA = (FONTS + "Supplemental/Futura.ttc", 2)
F_FUTURA_C = (FONTS + "Supplemental/Futura.ttc", 4)
F_AVENIR = (FONTS + "Avenir Next Condensed.ttc", 9)
F_ROCK = (FONTS + "Supplemental/Rockwell.ttc", 2)
F_GILL = (FONTS + "Supplemental/GillSans.ttc", 6)
F_HELV = (FONTS + "HelveticaNeue.ttc", 9)
F_MONO = (FONTS + "SFNSMono.ttf", 0)

_cache = {}
WEAR = 0.15


def font(f, size):
    return ImageFont.truetype(f[0], size, index=f[1])


def cc0(ident, kind, scale=1.0):
    k = (ident, kind, scale)
    if k not in _cache:
        p = glob.glob("%s/%s/*_%s.jpg" % (CC0, ident, kind))
        if not p:
            _cache[k] = None
        else:
            im = Image.open(p[0]).convert("RGB")
            if scale != 1.0:
                n = int(round(im.size[0] * scale))
                im = im.resize((n, n), Image.LANCZOS)
            _cache[k] = np.asarray(im, dtype=np.float32) / 255.0
    return _cache[k]


def tiled(ident, kind, w, h, scale=1.0, ox=0, oy=0, gray=False):
    a = cc0(ident, kind, scale)
    a = np.roll(a, (oy, ox), axis=(0, 1))
    ry = -(-h // a.shape[0])
    rx = -(-w // a.shape[1])
    a = np.tile(a, (ry, rx, 1))[:h, :w].copy()
    return a[..., 0] if gray else a


def noise(w, h, cx, cy, seed, octaves=4, gain=0.5, contrast=2.0):
    rng = np.random.default_rng(seed)
    out = np.zeros((h, w), np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        gx = max(1, min(cx * 2 ** o, w // 2))
        gy = max(1, min(cy * 2 ** o, h // 2))
        g = rng.random((gy, gx)).astype(np.float32)
        g = np.pad(g, ((2, 2), (2, 2)), mode="wrap")
        w2 = int(round(w * (gx + 4) / gx))
        h2 = int(round(h * (gy + 4) / gy))
        a = np.asarray(Image.fromarray(g).resize((w2, h2), Image.BICUBIC))
        x0 = int(round(2 * w / gx))
        y0 = int(round(2 * h / gy))
        out += a[y0:y0 + h, x0:x0 + w] * amp
        tot += amp
        amp *= gain
    return np.clip((out / tot - 0.5) * contrast + 0.5, 0, 1)


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def vgrad(w, h):
    return np.repeat((1.0 - (np.arange(h, dtype=np.float32) + 0.5) / h)[:, None], w, axis=1)


def streaks(w, h, seed, count, minlen, maxlen, maxw=6.0, y0=(0, 0)):
    rng = np.random.default_rng(seed)
    out = np.zeros((h, w), np.float32)
    yy = np.arange(h, dtype=np.float32)[:, None]
    for _ in range(count):
        x = int(rng.integers(0, w))
        ln = rng.uniform(minlen, maxlen)
        ww = rng.uniform(1.2, maxw)
        ys = rng.uniform(y0[0], y0[1])
        a = rng.uniform(0.3, 1.0)
        r = int(ww * 3) + 1
        xs = np.arange(x - r, x + r + 1) % w
        prof = np.exp(-(np.arange(-r, r + 1) / ww) ** 2)[None, :]
        fade = np.clip(1 - (yy - ys) / ln, 0, 1) ** 1.5 * (yy >= ys)
        out[:, xs] = np.maximum(out[:, xs], fade * prof * a)
    return out * WEAR


def scuffs(w, h, seed, count, vband, lenr=(40, 500), thick=(1, 5), slope=0.03, blur=0.7):
    rng = np.random.default_rng(seed)
    im = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(im)
    for _ in range(count):
        y = (1 - rng.uniform(vband[0], vband[1])) * h
        x = rng.uniform(0, w)
        ln = rng.uniform(lenr[0], lenr[1])
        sl = rng.uniform(-slope, slope)
        t = int(rng.integers(thick[0], thick[1] + 1))
        a = int(rng.uniform(0.25, 1.0) * 255)
        for dx in (-w, 0, w):
            d.line([(x + dx, y), (x + dx + ln, y + ln * sl)], fill=a, width=t)
    im = im.filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(im, dtype=np.float32) / 255.0 * WEAR


def discs(w, h, pts, r, blur=0.6, square=False):
    im = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(im)
    for p in pts:
        rr = p[2] if len(p) > 2 else r
        box = [p[0] - rr, p[1] - rr, p[0] + rr, p[1] + rr]
        if square:
            d.rectangle(box, fill=255)
        else:
            d.ellipse(box, fill=255)
    if blur:
        im = im.filter(ImageFilter.GaussianBlur(blur))
    return np.asarray(im, dtype=np.float32) / 255.0


def mix(a, b, m):
    if a.ndim == 3:
        return a * (1 - m[..., None]) + np.asarray(b, dtype=np.float32) * m[..., None]
    return a * (1 - m) + b * m


def h2n(hm, strength):
    dx = (np.roll(hm, -1, 1) - np.roll(hm, 1, 1)) * 0.5 * strength
    dy = np.zeros_like(hm)
    dy[1:-1] = (hm[2:] - hm[:-2]) * 0.5 * strength
    n = np.dstack([-dx, dy, np.ones_like(hm)])
    return n / np.linalg.norm(n, axis=2, keepdims=True)


def nadd(a, b, kb=1.0):
    n = np.dstack([a[..., 0] + b[..., 0] * kb, a[..., 1] + b[..., 1] * kb, a[..., 2]])
    return n / np.linalg.norm(n, axis=2, keepdims=True)


def ndec(img, k=1.0):
    n = img * 2 - 1
    n[..., 0] *= k
    n[..., 1] *= k
    return n / np.linalg.norm(n, axis=2, keepdims=True)


def flatn(w, h):
    n = np.zeros((h, w, 3), np.float32)
    n[..., 2] = 1
    return n


class Atlas:
    def __init__(self, name, emit=False, alpha=False):
        self.name = name
        W, H = ATLAS_SIZE[name]
        self.alb = np.zeros((H, W, 3), np.float32)
        self.rough = np.full((H, W), 0.7, np.float32)
        self.metal = np.zeros((H, W), np.float32)
        self.nrm = flatn(W, H)
        self.emit = np.zeros((H, W, 3), np.float32) if emit else None
        self.alpha = np.ones((H, W), np.float32) if alpha else None

    def put(self, reg, alb, rough=None, metal=None, nrm=None, emit=None):
        r = R[reg]
        s = (slice(r.y, r.y + r.h), slice(r.x, r.x + r.w))
        self.alb[s] = np.clip(alb, 0, 1)
        if rough is not None:
            self.rough[s] = np.clip(rough, 0.03, 1)
        if metal is not None:
            self.metal[s] = np.clip(metal, 0, 1)
        if nrm is not None:
            self.nrm[s] = nrm
        if emit is not None:
            self.emit[s] = np.clip(emit, 0, 1)

    def save(self, maps=("albedo", "orm", "normal")):
        os.makedirs(OUT, exist_ok=True)

        def u8(a):
            return (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)

        base = os.path.join(OUT, self.name)
        if self.alpha is not None:
            Image.fromarray(np.dstack([u8(self.alb), u8(self.alpha)])).save(base + "_albedo.png")
        else:
            Image.fromarray(u8(self.alb)).save(base + "_albedo.jpg", quality=92, subsampling=0)
        if "orm" in maps:
            orm = np.dstack([np.ones_like(self.rough), self.rough, self.metal])
            Image.fromarray(u8(orm)).save(base + "_orm.jpg", quality=92, subsampling=0)
        if "normal" in maps:
            Image.fromarray(u8(self.nrm * 0.5 + 0.5)).save(base + "_normal.jpg", quality=95, subsampling=0)
        if self.emit is not None:
            Image.fromarray(u8(self.emit)).save(base + "_emission.jpg", quality=92, subsampling=0)


def galv(w, h, seed, tone=0.64, scale=0.5):
    a = tiled("SheetMetal002", "Color", w, h, scale, ox=seed * 37 % 200)
    g = a.mean(axis=2)
    g = soften(g, 2)
    g = (g - g.mean()) * 0.22
    n = noise(w, h, 5, max(1, 5 * h // w), seed, 3)
    alb = np.dstack([tone + g + (n - 0.5) * 0.07] * 3) * np.array([0.97, 1.0, 1.03], np.float32)
    rough = 0.5 + (n - 0.5) * 0.22 + g * 0.3
    metal = np.full((h, w), 0.82, np.float32)
    nrm = h2n(noise(w, h, 40, max(2, 40 * h // w), seed + 77, 2), 0.35)
    return alb, rough, metal, nrm


def rust_layer(w, h, seed):
    r = tiled("Rust009", "Color", w, h, 0.5, ox=seed * 53 % 300)
    return (r * 0.6 + r.mean(axis=2, keepdims=True) * 0.25) * 0.7


def paint_bolts(alb, rough, metal, hm, pts, r, w, h, rust=None, seed=0, streak=60):
    head = discs(w, h, pts, r, 0.8)
    ring = np.clip(discs(w, h, pts, r + 3, 1.5) - head, 0, 1)
    alb[:] = mix(alb, (0.2, 0.19, 0.18), ring * 0.7)
    alb[:] = mix(alb, (0.62, 0.63, 0.64), head * 0.9)
    metal[:] = mix(metal, 0.9, head)
    rough[:] = mix(rough, 0.45, head)
    hm += discs(w, h, pts, r, 1.6) * 2.5
    if rust is not None:
        yy = np.arange(h, dtype=np.float32)[:, None]
        rng = np.random.default_rng(seed)
        m = np.zeros((h, w), np.float32)
        for p in pts:
            if rng.random() < 0.3:
                continue
            ln = rng.uniform(streak * 0.4, streak)
            xs = np.arange(int(p[0] - r), int(p[0] + r) + 1) % w
            prof = np.exp(-(np.arange(len(xs)) - r) ** 2 / (r * 0.55) ** 2)[None, :]
            fade = np.clip(1 - (yy - p[1]) / ln, 0, 1) ** 1.3 * (yy >= p[1])
            m[:, xs] = np.maximum(m[:, xs], fade * prof * rng.uniform(0.4, 0.9))
        m *= noise(w, h, 64, 16, seed + 1, 2) * 0.6 + 0.5
        m = np.clip(m, 0, 1)
        alb[:] = mix(alb, rust * 0.8, m * 0.8 * WEAR)
        metal[:] = mix(metal, 0.1, m)
        rough[:] = mix(rough, 0.85, m)


def hblur(a, r):
    k = 2 * r + 1
    p = np.concatenate([a[:, -r:], a, a[:, :r + 1]], axis=1)
    c = np.cumsum(p, axis=1, dtype=np.float64)
    return ((c[:, k:] - c[:, :-k]) / k).astype(np.float32)


def soften(a, r):
    for _ in range(2):
        a = hblur(a, r)
        a = np.ascontiguousarray(hblur(np.ascontiguousarray(a.T), r).T)
    return a


def smear(w, h, seed, count, vband, lenr, thick, r=14, slope=0.012):
    m = hblur(scuffs(w, h, seed, count, vband, lenr, thick, slope, 2.2), r * 2) * 1.5
    n = noise(w, h, 160, max(2, 40 * h // w), seed + 500, 3)
    n2 = noise(w, h, 8, max(1, 8 * h // w), seed + 501, 3)
    return np.clip(m * (0.45 + 0.55 * n) * ss(0.2, 0.6, n2), 0, 1)


def build_barriers():
    A = Atlas("barriers")
    W = 2048

    h = 256
    alb, rough, metal, nrm = galv(W, h, 1, 0.66)
    v = vgrad(W, h)
    n1 = noise(W, h, 16, 2, 11, 5)
    n2 = noise(W, h, 96, 12, 12, 3)
    n3 = noise(W, h, 5, 1, 13, 3)
    rust = rust_layer(W, h, 3)
    wr = ss(0.55, 0.85, noise(W, h, 40, 6, 14, 4)) * 0.5
    alb = mix(alb, (0.78, 0.79, 0.8), wr * 0.35)
    rough = mix(rough, 0.8, wr * 0.6)
    grime = np.exp(-((v - 0.5) / 0.07) ** 2) * 0.6 + np.exp(-((v - 0.02) / 0.05) ** 2) * 0.55 + np.exp(-((v - 0.98) / 0.04) ** 2) * 0.35
    grime = np.clip(grime * (0.35 + n1 * 0.9) * (0.5 + n3) + streaks(W, h, 5, 70, 30, 160, 7) * 0.2 * n1, 0, 1)
    wash = np.clip(noise(W, h, 7, 2, 15, 4) * 1.2 - 0.25, 0, 1)
    alb = mix(alb, (0.42, 0.36, 0.28), wash * 0.22)
    alb = mix(alb, (0.24, 0.22, 0.19), grime * 0.42)
    rough = mix(rough, 0.85, grime * 0.8)
    metal = mix(metal, 0.2, grime * 0.8)
    rm = ss(0.93, 1.0, n1 * 0.8 + n3 * 0.3) * (0.3 + 0.7 * np.exp(-((v - 0.5) / 0.15) ** 2))
    alb = mix(alb, rust, rm * 0.5 * WEAR)
    metal = mix(metal, 0.15, rm)
    rough = mix(rough, 0.85, rm)
    for vc in (0.25, 0.75):
        band = (vc - 0.05, vc + 0.05)
        sc = smear(W, h, int(vc * 100), 4, band, (200, 600), (4, 9), 24)
        alb = mix(alb, (0.06, 0.06, 0.065), sc * 0.6)
        rough = mix(rough, 0.6, sc)
        metal = mix(metal, 0.15, sc)
        for col, sd, cnt in (((0.78, 0.78, 0.76), 21, 2), ((0.6, 0.07, 0.05), 22, 1), ((0.1, 0.22, 0.55), 23, 1)):
            sc = smear(W, h, sd + int(vc * 10), cnt, band, (100, 300), (3, 6), 20)
            alb = mix(alb, col, sc * 0.4)
            metal = mix(metal, 0.1, sc)
            rough = mix(rough, 0.5, sc)
        sc = smear(W, h, 31 + int(vc * 10), 3, band, (100, 400), (2, 4), 12)
        alb = mix(alb, (0.8, 0.82, 0.84), sc * 0.25)
        rough = mix(rough, 0.35, sc * 0.6)
    A.put("galv_rail", alb, rough, metal, nrm)

    h = 192
    v = vgrad(W, h)
    alb, rough, metal, nrm = galv(W, h, 2, 0.58)
    n1 = noise(W, h, 24, 3, 31, 5)
    rust = rust_layer(W, h, 7)
    rm = ss(0.8, 0.98, n1 + (1 - v) * 0.2 + np.exp(-((v - 1) / 0.05) ** 2) * 0.35)
    rm = np.clip(rm * 0.6 + streaks(W, h, 9, 20, 30, 150, 8) * 0.25 * n1, 0, 1)
    alb = mix(alb, rust, rm * 0.6 * WEAR)
    metal = mix(metal, 0.1, rm)
    rough = mix(rough, 0.88, rm)
    mud = ss(0.2, 0.0, v - (n1 - 0.5) * 0.15)
    alb = mix(alb, (0.3, 0.26, 0.21), mud * 0.9)
    metal = mix(metal, 0.0, mud)
    rough = mix(rough, 0.95, mud)
    A.put("steel_post", alb, rough, metal, nrm)

    n1 = noise(W, h, 12, 2, 41, 5)
    n2 = noise(W, h, 200, 20, 42, 2)
    base = 0.07 + (n1 - 0.5) * 0.04 + (n2 - 0.5) * 0.02
    hm = np.zeros((h, W), np.float32)
    yy = np.arange(h)[:, None] * (256.0 / h)
    xx = np.arange(W)[None, :]
    tread = ((v > 0.16) & (v < 0.84)).astype(np.float32)
    groove = np.zeros((h, W), np.float32)
    for vc in (0.3, 0.44, 0.56, 0.7):
        groove = np.maximum(groove, (np.abs(v - vc) < 0.017).astype(np.float32))
    sipe = (((xx + yy * 0.6) % 32) < 3).astype(np.float32) * tread * (((v > 0.16) & (v < 0.3)) | ((v > 0.7) & (v < 0.84)) | ((v > 0.46) & (v < 0.54)))
    slot = ((xx % 64) < 10).astype(np.float32) * ((v < 0.16) | (v > 0.84)) * ((v > 0.05) & (v < 0.95))
    cut = np.clip(groove + sipe + slot, 0, 1)
    cut = np.asarray(Image.fromarray((cut * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8)), dtype=np.float32) / 255
    hm -= cut * 3
    dust = np.clip(cut * (0.3 + n1 * 0.7) + ss(0.5, 0.9, n1) * 0.55, 0, 1)
    alb = np.dstack([base, base, base * 1.02])
    alb = mix(alb, (0.02, 0.02, 0.02), cut * 0.6)
    alb = mix(alb, (0.3, 0.26, 0.21), dust * 0.45)
    edge = np.clip(1 - np.minimum(v, 1 - v) / 0.1, 0, 1) ** 1.5
    alb *= (1 - edge * 0.6)[..., None]
    rough = 0.82 + (n1 - 0.5) * 0.15 + dust * 0.1
    A.put("tyre_tread", alb, rough, np.zeros((h, W), np.float32), h2n(hm, 0.6))

    h = 128
    v = vgrad(W, h)
    n1 = noise(W, h, 16, 1, 51, 5)
    base = 0.07 + (n1 - 0.5) * 0.04
    hm = np.zeros((h, W), np.float32)
    for vc in (0.1, 0.16, 0.86, 0.92):
        hm += np.exp(-((v - vc) / 0.015) ** 2) * 1.5
    rng = np.random.default_rng(52)
    im = Image.new("L", (W, h), 0)
    d = ImageDraw.Draw(im)
    for x0 in (120, 1150):
        x = x0
        for _ in range(9):
            ww = rng.integers(14, 30)
            d.rectangle([x, h * 0.36, x + ww, h * 0.62], outline=255, width=4)
            x += ww + 9
    for x0 in (640, 1700):
        x = x0
        for _ in range(16):
            ww = rng.integers(4, 10)
            d.rectangle([x, h * 0.44, x + ww, h * 0.54], fill=255)
            x += ww + 4
    let = np.asarray(im.filter(ImageFilter.GaussianBlur(0.7)), dtype=np.float32) / 255
    hm += let * 1.2
    dust = np.clip(ss(0.35, 0.8, n1) * 0.7 + 0.15, 0, 1)
    alb = np.dstack([base, base, base * 1.02])
    alb = mix(alb, (0.33, 0.29, 0.24), dust * 0.5)
    alb = mix(alb, (0.03, 0.03, 0.03), ss(0.12, 0.0, v) * 0.8)
    rough = 0.8 + dust * 0.15
    A.put("tyre_side", alb, rough, np.zeros((h, W), np.float32), h2n(hm, 1.0))

    def belt(painted, seed):
        h = 384
        v = vgrad(W, h)
        n1 = noise(W, h, 10, 2, seed, 5)
        n2 = noise(W, h, 120, 22, seed + 1, 3)
        n4 = noise(W, h, 4, 1, seed + 9, 3)
        rb = tiled("Rubber004", "Color", W, h, 0.5).mean(axis=2)
        base = 0.085 + (rb - rb.mean()) * 0.08 + (n1 - 0.5) * 0.02
        alb = np.dstack([base, base, base * 1.03])
        rough = 0.78 + (n1 - 0.5) * 0.2
        hm = (n4 - 0.5) * 0.3
        weave = ndec(tiled("Fabric061", "NormalGL", W, h, 0.25), 0.1)
        worn0 = ss(0.55, 0.8, noise(W, h, 6, 2, seed + 2, 4)) * np.exp(-((v - 0.5) / 0.25) ** 2)
        if painted:
            xx = np.arange(W)[None, :] * np.ones((h, 1), np.float32)
            blk = ((xx // 512) % 2).astype(np.float32)
            pc = np.where(blk[..., None] > 0.5, np.array([0.8, 0.8, 0.77], np.float32), np.array([0.6, 0.06, 0.05], np.float32))
            pc = pc * (0.9 + n1[..., None] * 0.08)
            nf = noise(W, h, 340, 64, seed + 21, 2)
            flake = np.clip(ss(0.9, 0.97, nf) * (0.3 + n4) + ss(0.22, 0.0, v) * ss(0.78, 0.9, nf) + worn0 * ss(0.8, 0.92, nf), 0, 1)
            edge = np.minimum(xx % 512, 512 - xx % 512)
            cov = (1 - flake * WEAR * 0.5) * ss(0.0, 6.0, edge + (n2 - 0.5) * 3)
            alb = mix(alb, pc, cov * 0.95)
            rough = mix(rough, 0.55, cov)
            hm += cov * 0.6
        worn = ss(0.5, 0.8, noise(W, h, 6, 2, seed + 2, 4)) * np.exp(-((v - 0.5) / 0.25) ** 2)
        if not painted:
            alb = mix(alb, (0.11, 0.11, 0.115), worn * 0.6)
        rough = mix(rough, 0.62, worn * 0.8)
        for col, sd, cnt, ln, th, al, rr in (((0.02, 0.02, 0.02), 4, 7 if painted else 5, (200, 700), (6, 16), 0.6, 26), ((0.7, 0.7, 0.68), 5, 0 if painted else 4, (80, 400), (3, 6), 0.3, 18),
                                             ((0.6, 0.07, 0.05), 6, 1, (80, 300), (3, 5), 0.35, 16), ((0.08, 0.2, 0.55), 7, 1, (80, 300), (3, 5), 0.35, 16)):
            if not cnt:
                continue
            sc = smear(W, h, seed + sd, cnt, (0.25, 0.8), ln, th, rr)
            alb = mix(alb, col, sc * al)
            rough = mix(rough, 0.62 if col[0] < 0.05 else 0.7, sc)
        dustm = np.clip(ss(0.4, 0.0, v - (n1 - 0.5) * 0.25 - (n4 - 0.5) * 0.3) * 0.85 + streaks(W, h, seed + 10, 50, 60, 300, 14) * 0.25 * n1 + ss(0.45, 0.9, n1) * 0.25, 0, 1)
        alb = mix(alb, (0.36, 0.31, 0.25), dustm * 0.75 * WEAR)
        rough = mix(rough, 0.95, dustm * WEAR)
        top = ss(0.965, 0.985, v)
        alb = mix(alb, (0.2, 0.19, 0.17), top * (0.5 + 0.5 * ((np.arange(h)[:, None] % 4) < 2)))
        return alb, rough, np.zeros((h, W), np.float32), nadd(weave, h2n(hm, 1.0))

    A.put("belt", *belt(False, 61))
    A.put("belt_paint", *belt(True, 161))

    def concrete(hh, seed, wall=True):
        v = vgrad(W, hh)
        c = tiled("Concrete034", "Color", W, hh, 1.0, ox=seed * 91 % 500, oy=seed * 37 % 300)
        alb = (c - c.mean()) * 0.55 + np.array([0.56, 0.55, 0.52], np.float32)
        rough = tiled("Concrete034", "Roughness", W, hh, 1.0, ox=seed * 91 % 500, oy=seed * 37 % 300, gray=True) * 0.5 + 0.45
        nrm = ndec(tiled("Concrete034", "NormalGL", W, hh, 1.0, ox=seed * 91 % 500, oy=seed * 37 % 300), 0.4)
        n1 = noise(W, hh, 10, max(1, 10 * hh // W), seed, 5)
        n2 = noise(W, hh, 80, max(2, 80 * hh // W), seed + 1, 3)
        n4 = noise(W, hh, 3, 1, seed + 8, 3)
        alb *= (0.86 + n1 * 0.2 + n4 * 0.1)[..., None]
        hm = np.zeros((hh, W), np.float32)
        rng = np.random.default_rng(seed)
        pts = [(rng.uniform(0, W), rng.uniform(0, hh), rng.uniform(1.0, 2.6)) for _ in range(int(160 * hh / 512))]
        holes = discs(W, hh, pts, 2, 0.5)
        alb = mix(alb, (0.2, 0.19, 0.18), holes * 0.8)
        hm -= holes * 2
        if wall:
            st = streaks(W, hh, seed + 2, 70, 60, 380, 18) * (0.3 + n1 * 0.8) * (0.4 + n4)
            alb = mix(alb, (0.24, 0.23, 0.21), np.clip(st, 0, 1) * 0.4)
            st2 = streaks(W, hh, seed + 3, 20, 40, 220, 12)
            alb = mix(alb, (0.75, 0.74, 0.7), st2 * 0.2)
            for col, sd, cnt, ln, th, al, rr in (((0.03, 0.03, 0.03), 4, 6, (200, 700), (6, 16), 0.5, 28), ((0.75, 0.75, 0.75), 5, 2, (80, 300), (3, 5), 0.3, 16),
                                                 ((0.6, 0.08, 0.06), 6, 1, (80, 300), (3, 5), 0.35, 16), ((0.1, 0.22, 0.55), 7, 1, (80, 300), (3, 5), 0.35, 16)):
                sc = smear(W, hh, seed + sd, cnt, (0.2, 0.72), ln, th, rr)
                alb = mix(alb, col, sc * al)
            base = ss(0.2, 0.0, v - (n1 - 0.5) * 0.2 - (n4 - 0.5) * 0.2)
            alb = mix(alb, (0.27, 0.25, 0.19), base * 0.8 * WEAR)
            alb = mix(alb, (0.2, 0.25, 0.14), base * ss(0.5, 0.8, n2) * 0.5 * WEAR)
            rough = mix(rough, 0.95, base * WEAR)
        else:
            bl = ss(0.5, 0.9, n1)
            alb = mix(alb, (0.25, 0.23, 0.2), bl * 0.3)
        return alb, rough, np.zeros((hh, W), np.float32), nadd(nrm, h2n(hm, 0.8))

    A.put("concrete", *concrete(384, 81, True))
    A.put("concrete_top", *concrete(128, 82, False))
    A.save()

    F = Atlas("fence", alpha=True)
    S = 4
    n = 512 * S
    im = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(im)
    p = 51.2 * S
    for k in range(-12, 24):
        d.line([(k * p, 0), (k * p + n, n)], fill=255, width=int(5.5 * S))
        d.line([(k * p, 0), (k * p - n, n)], fill=255, width=int(5.5 * S))
    a = np.asarray(im.resize((512, 512), Image.LANCZOS), dtype=np.float32) / 255
    ga, gr, gm, gn = galv(512, 512, 9, 0.5)
    nz = noise(512, 512, 8, 8, 91, 4)
    ga = mix(ga, rust_layer(512, 512, 2), ss(0.7, 0.95, nz) * 0.4 * WEAR)
    F.alb[:] = np.clip(ga, 0, 1)
    F.alpha[:] = a
    F.rough[:] = 0.5
    F.metal[:] = 0.8
    F.save(maps=("albedo", "orm"))

    G = Atlas("grass", alpha=True)
    S = 4
    im = Image.new("RGBA", (512 * S, 256 * S), (70, 90, 40, 0))
    d = ImageDraw.Draw(im)
    rng = np.random.default_rng(97)
    for t in range(4):
        cx = (64 + t * 128) * S
        for b in range(70 + t * 12):
            x0 = cx + rng.normal(0, 14 + t * 3) * S
            ang = rng.normal(0, 0.35 + t * 0.05)
            ln = rng.uniform(60, 215 - t * 25) * S
            bend = rng.normal(0, 0.25)
            dry = rng.random()
            col = (int(70 + 90 * dry), int(105 + 50 * dry), int(38 + 30 * dry), 255) if dry > 0.35 else (int(52 + 40 * dry), int(92 + 40 * dry), int(30 + 20 * dry), 255)
            pts = []
            for s in range(7):
                f = s / 6
                a2 = ang + bend * f * f
                pts.append((x0 + np.sin(a2) * ln * f, 256 * S - 2 - np.cos(a2) * ln * f))
            for s in range(6):
                d.line([pts[s], pts[s + 1]], fill=col, width=max(1, int((3.2 - 2.6 * s / 6) * S)))
    im = im.resize((512, 256), Image.LANCZOS)
    arr = np.asarray(im, dtype=np.float32) / 255
    G.alb[:] = arr[..., :3] * (0.8 + 0.3 * vgrad(512, 256)[..., None])
    G.alpha[:] = arr[..., 3]
    G.rough[:] = 0.75
    G.save(maps=("albedo", "orm"))

    g = noise(1024, 1024, 5, 5, 99, 6, contrast=2.4) * 0.7 + streaks(1024, 1024, 98, 300, 100, 600, 14, (0, 900)) * 0.3
    Image.fromarray((np.clip(g, 0, 1) * 255).astype(np.uint8)).save(os.path.join(OUT, "world_grime_mask.png"))


def weather_sign(alb, seed, dirt=0.5, pts=(), base=True):
    h, w = alb.shape[:2]
    dirt *= WEAR
    v = vgrad(w, h)
    n1 = noise(w, h, 6, max(1, 6 * h // w), seed, 5)
    n2 = noise(w, h, 60, max(2, 60 * h // w), seed + 1, 3)
    alb = alb * (0.97 + 0.03 * n1[..., None])
    rough = 0.38 + n1 * 0.2
    st = streaks(w, h, seed + 2, int(w / 50), h * 0.2, h * 1.1, 9) * (0.3 + n1)
    alb = mix(alb, (0.3, 0.27, 0.22), np.clip(st, 0, 1) * 0.3 * dirt)
    if base:
        b = ss(0.3, 0.0, v - (n1 - 0.5) * 0.25)
        alb = mix(alb, (0.36, 0.32, 0.26), b * 0.7 * dirt)
        rough = mix(rough, 0.9, b * dirt)
    sp = ss(0.8, 0.95, n2) * ss(0.5, 0.8, n1)
    alb = mix(alb, (0.33, 0.3, 0.26), sp * 0.25 * dirt)
    sc = scuffs(w, h, seed + 3, int(w / 200), (0.05, 0.95), (20, 120), (2, 3), 0.3, 1.5)
    alb = mix(alb, (0.75, 0.75, 0.75), sc * 0.2)
    metal = np.zeros((h, w), np.float32)
    hm = np.zeros((h, w), np.float32)
    if len(pts):
        rust = rust_layer(w, h, seed)
        paint_bolts(alb, rough, metal, hm, list(pts), 4, w, h, rust, seed + 4, h * 0.3)
    return alb, rough, metal, h2n(hm, 1.0)


def pil_arr(im):
    return np.asarray(im.convert("RGB"), dtype=np.float32) / 255.0


def sponsor_art(i, w=1024, h=256):
    name = SPONSORS[i]
    S = 2
    W2, H2 = w * S, h * S
    specs = [
        dict(bg=(14, 28, 66), fg=(245, 245, 245), ac=(240, 120, 20), f=F_AVENIR, tag="LUBRICANTS"),
        dict(bg=(250, 205, 20), fg=(15, 15, 15), ac=(15, 15, 15), f=F_FUTURA, tag="ENERGY"),
        dict(bg=(200, 22, 28), fg=(250, 250, 250), ac=(250, 250, 250), f=F_IMPACT, tag="TYRES"),
        dict(bg=(244, 244, 240), fg=(0, 120, 130), ac=(240, 90, 40), f=F_GILL, tag="TIMING"),
        dict(bg=(16, 16, 18), fg=(170, 230, 30), ac=(170, 230, 30), f=F_AVENIR, tag="PRO TOOLS"),
        dict(bg=(235, 110, 15), fg=(255, 255, 255), ac=(20, 30, 80), f=F_ROCK, tag="RACE FUEL"),
    ]
    sp = specs[i]
    im = Image.new("RGB", (W2, H2), sp["bg"])
    d = ImageDraw.Draw(im)
    lx = int(150 * S)
    cy = H2 // 2
    if i == 0:
        for k in range(3):
            x = (50 + k * 42) * S
            d.polygon([(x, cy - 80 * S), (x + 36 * S, cy - 80 * S), (x + 86 * S, cy), (x + 36 * S, cy + 80 * S), (x, cy + 80 * S), (x + 50 * S, cy)], fill=sp["ac"] if k < 2 else sp["fg"])
        lx = 240 * S
    elif i == 1:
        d.ellipse([40 * S, cy - 88 * S, 216 * S, cy + 88 * S], fill=sp["ac"])
        d.polygon([(140 * S, cy - 70 * S), (95 * S, cy + 10 * S), (125 * S, cy + 10 * S), (105 * S, cy + 72 * S), (165 * S, cy - 14 * S), (132 * S, cy - 14 * S)], fill=sp["bg"])
        lx = 250 * S
    elif i == 2:
        d.ellipse([40 * S, cy - 90 * S, 220 * S, cy + 90 * S], outline=sp["ac"], width=26 * S)
        for k in range(12):
            import math
            a = k * math.pi / 6
            cx = 130 * S
            d.line([(cx + math.cos(a) * 62 * S, cy + math.sin(a) * 62 * S), (cx + math.cos(a + 0.25) * 92 * S, cy + math.sin(a + 0.25) * 92 * S)], fill=sp["bg"], width=6 * S)
        lx = 255 * S
    elif i == 3:
        d.ellipse([50 * S, cy - 80 * S, 210 * S, cy + 80 * S], outline=sp["fg"], width=10 * S)
        d.ellipse([104 * S, cy - 26 * S, 156 * S, cy + 26 * S], fill=sp["fg"])
        d.ellipse([180 * S, cy - 70 * S, 222 * S, cy - 28 * S], fill=sp["ac"])
        lx = 250 * S
    elif i == 4:
        d.polygon([(40 * S, cy + 80 * S), (110 * S, cy - 80 * S), (150 * S, cy - 80 * S), (190 * S, cy + 10 * S), (230 * S, cy - 80 * S), (250 * S, cy - 80 * S), (200 * S, cy + 80 * S), (170 * S, cy + 80 * S), (130 * S, cy - 20 * S), (80 * S, cy + 80 * S)], fill=sp["ac"])
        lx = 280 * S
    else:
        for k in range(5):
            x = (30 + k * 44) * S
            d.polygon([(x + 60 * S, 0), (x + 84 * S, 0), (x + 24 * S, H2), (x, H2)], fill=sp["ac"])
        lx = 290 * S
    fs = 150 * S
    f = font(sp["f"], fs)
    while d.textlength(name, font=f) > W2 - lx - 60 * S:
        fs -= 4
        f = font(sp["f"], fs)
    d.text((lx, cy - 22 * S), name, font=f, fill=sp["fg"], anchor="lm")
    ft = font(F_FUTURA_C, 40 * S)
    d.text((lx + 4 * S, cy + 82 * S), "  ".join(sp["tag"]), font=ft, fill=sp["ac"] if i not in (2, 4) else sp["fg"], anchor="lm")
    return im.resize((w, h), Image.LANCZOS)


def build_signage():
    A = Atlas("signage")
    for i in range(6):
        art = sponsor_art(i)
        im = Image.new("RGB", (2048, 256))
        im.paste(art, (0, 0))
        im.paste(art, (1024, 0))
        alb = pil_arr(im)
        alb, rough, metal, nrm = weather_sign(alb, 100 + i, 0.4, (), True)
        rough = np.clip(rough - 0.1 + ss(0.5, 0.9, noise(2048, 256, 8, 2, 170 + i, 3)) * 0.15, 0.2, 1)
        A.put("sponsor_%d" % (i + 1), alb, rough, metal, nrm)
    for n in (300, 200, 100):
        S = 2
        im = Image.new("RGB", (512 * S, 256 * S), (238, 238, 232))
        d = ImageDraw.Draw(im)
        d.rectangle([8 * S, 8 * S, 504 * S - 1, 248 * S - 1], outline=(12, 12, 12), width=10 * S)
        d.text((256 * S, 142 * S), str(n), font=font(F_DIN, 250 * S), fill=(12, 12, 12), anchor="mm")
        alb = pil_arr(im.resize((512, 256), Image.LANCZOS))
        pts = [(30, 28), (482, 28), (30, 228), (482, 228)]
        alb, rough, metal, nrm = weather_sign(alb, 200 + n, 0.7, pts)
        A.put("brake_%d" % n, alb, rough, metal, nrm)
    ga, gr, gm, gn = galv(512, 256, 6, 0.55)
    n1 = noise(512, 256, 6, 3, 301, 5)
    v = vgrad(512, 256)
    rm = ss(0.6, 0.85, n1 + (1 - v) * 0.15)
    ga = mix(ga, rust_layer(512, 256, 5), rm * 0.6 * WEAR)
    gm = mix(gm, 0.2, rm)
    gr = mix(gr, 0.85, rm)
    mud = ss(0.12, 0.0, v)
    ga = mix(ga, (0.3, 0.26, 0.21), mud * 0.8)
    gm = mix(gm, 0.0, mud)
    A.put("sign_metal", ga[:, :384], gr[:, :384], gm[:, :384], gn[:, :384])
    c = tiled("Concrete031", "Color", 128, 256, 0.5)
    cv = vgrad(128, 256)
    c = (c - c.mean()) + np.array([0.5, 0.49, 0.46], np.float32)
    c = mix(c, (0.3, 0.27, 0.22), ss(0.25, 0.0, cv) * 0.7)
    A.put("sign_conc", c, np.full((256, 128), 0.9, np.float32), np.zeros((256, 128), np.float32), ndec(tiled("Concrete031", "NormalGL", 128, 256, 0.5), 0.8))
    for i in range(16):
        S = 4
        im = Image.new("RGB", (128 * S, 256 * S), (16, 16, 18))
        d = ImageDraw.Draw(im)
        d.rectangle([5 * S, 5 * S, 123 * S - 1, 251 * S - 1], outline=(235, 235, 230), width=5 * S)
        d.text((64 * S, 48 * S), "TURN", font=font(F_DIN, 48 * S), fill=(235, 235, 230), anchor="mm")
        d.line([(18 * S, 74 * S), (110 * S, 74 * S)], fill=(235, 235, 230), width=3 * S)
        d.text((64 * S, 170 * S), str(i + 1), font=font(F_DIN, 170 * S), fill=(235, 235, 230), anchor="mm")
        alb = pil_arr(im.resize((128, 256), Image.LANCZOS))
        alb, rough, metal, nrm = weather_sign(alb, 400 + i, 0.6, [(14, 14), (114, 14), (14, 242), (114, 242)])
        A.put("corner_%d" % (i + 1), alb, rough, metal, nrm)
    A.save()


def build_buildings():
    A = Atlas("buildings")
    W = 4096
    A.alb[:] = 0.5

    def lines(h, xs, ys, wpx):
        m = np.zeros((h, W), np.float32)
        for x in xs:
            m[:, max(0, x - wpx // 2):x + (wpx + 1) // 2] = 1
        for y in ys:
            m[max(0, y - wpx // 2):y + (wpx + 1) // 2, :] = 1
        return m

    def groove(m, depth=3.0, blur=1.2):
        g = np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(blur)), dtype=np.float32) / 255
        return h2n(-g * depth, 1.0)

    def tones(h, seed, cols, rows, amp):
        rng = np.random.default_rng(seed)
        t = rng.uniform(-amp, amp, (rows, cols)).astype(np.float32)
        return np.repeat(t, h // rows, axis=0)[:, np.arange(W) * cols // W]

    def panels(reg, h, seed, base, tint, amp, rough0, metal0, jw, jcol, rows, edge=0.0, rain=0.0, cols=8):
        n1 = noise(W, h, 10, 2, seed, 4)
        ys = [0, h - 1] + [h * k // rows for k in range(1, rows)]
        joint = lines(h, [int(round(k * W / cols)) for k in range(cols + 1)], ys, jw)
        tn = tones(h, seed + 1, cols, rows, amp)
        warm = tones(h, seed + 2, cols, rows, amp * 0.35)
        alb = np.dstack([base + tn + warm + (n1 - 0.5) * 0.015, base + tn + (n1 - 0.5) * 0.015, base + tn - warm + (n1 - 0.5) * 0.015]) * np.array(tint, np.float32)
        if rain:
            st = np.zeros((h, W), np.float32)
            hh = h // rows
            for k in range(rows):
                st[k * hh:(k + 1) * hh] = streaks(W, hh, seed + 7 + k, 70, hh * 0.3, hh * 1.0, 5.0) / max(WEAR, 1e-3)
            n2 = noise(W, h, 3, 1, seed + 5, 3)
            alb *= (1.0 - rain * st * (0.5 + n2))[..., None]
            v2 = (np.arange(h) % hh) / float(hh)
            alb *= (1.0 - rain * 0.5 * np.clip(1.0 - v2 / 0.12, 0, 1) ** 2)[:, None, None]
        if edge:
            v = vgrad(W, h)
            alb *= (1.0 - edge * (ss(0.12, 0.0, v) + 0.6 * ss(0.9, 1.0, v)))[..., None]
        alb = mix(alb, jcol, joint * 0.85)
        rough = mix(rough0 + (n1 - 0.5) * 0.06, 0.7, joint)
        metal = mix(np.full((h, W), metal0, np.float32), 0.0, joint)
        A.put(reg, alb, rough, metal, groove(joint, 2.0, 1.0))

    panels("wall", 512, 501, 0.78, (1.0, 1.0, 1.005), 0.042, 0.36, 0.0, 3, (0.56, 0.57, 0.56), 2, rain=0.07)
    panels("cladding", 256, 511, 0.7, (0.99, 1.0, 1.01), 0.04, 0.34, 0.3, 3, (0.5, 0.51, 0.5), 1, rain=0.06, cols=5)
    panels("garage_wall", 256, 515, 0.66, (1.0, 1.0, 1.0), 0.025, 0.42, 0.0, 3, (0.36, 0.36, 0.36), 1, edge=0.3, cols=16)

    h = 512
    n1 = noise(W, h, 8, 1, 522, 3)
    rng = np.random.default_rng(523)
    pane = np.repeat(rng.uniform(-1, 1, 16), 256)[None, :].astype(np.float32)
    alb = np.zeros((h, W, 3), np.float32)
    alb[:] = np.array([0.227, 0.29, 0.333], np.float32)
    alb *= (0.97 + n1 * 0.06 + pane * 0.03)[..., None]
    rough = np.full((h, W), 0.09, np.float32) + pane * 0.015
    metal = np.full((h, W), 1.0, np.float32)
    frame = lines(h, list(range(0, W + 1, 512)), [0, 511], 14)
    fine = lines(h, list(range(256, W, 512)), [], 5)
    frame = np.clip(frame + fine, 0, 1)
    alb = mix(alb, (0.169, 0.18, 0.192), frame)
    rough = mix(rough, 0.45, frame)
    metal = mix(metal, 0.4, frame)
    fb = np.asarray(Image.fromarray((frame * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2)), dtype=np.float32) / 255
    A.put("glass", alb, rough, metal, h2n(fb * 3, 1.0))

    h = 256
    rng = np.random.default_rng(527)
    im = Image.new("RGB", (W, h), (9, 10, 12))
    d = ImageDraw.Draw(im)
    for k in range(32):
        x0 = k * 128
        wall = int(rng.integers(16, 40))
        tint = rng.uniform(0.85, 1.1)
        d.rectangle([x0, 60, x0 + 128, 205], fill=(wall, int(wall * tint), int(wall * tint * tint)))
        d.rectangle([x0, 205, x0 + 128, h], fill=(13, 13, 14))
        kind = int(rng.integers(0, 5))
        if kind == 0:
            for j in range(3):
                d.rectangle([x0 + 14 + j * 38, 16, x0 + 40 + j * 38, 22], fill=(255, 246, 228))
        elif kind == 1:
            d.rectangle([x0 + 10, 14, x0 + 118, 19], fill=(235, 240, 255))
        elif kind == 2:
            for j in range(2):
                d.ellipse([x0 + 28 + j * 56, 12, x0 + 40 + j * 56, 24], fill=(255, 236, 200))
        elif kind == 3:
            d.rectangle([x0 + 30, 30, x0 + 96, 34], fill=(200, 196, 185))
        if rng.random() < 0.55:
            c = int(rng.integers(40, 80))
            xa = x0 + int(rng.integers(8, 60))
            d.rectangle([xa, int(rng.integers(100, 150)), xa + int(rng.integers(24, 60)), 205], fill=(c, int(c * 0.94), int(c * 0.86)))
        if rng.random() < 0.5:
            xa = x0 + int(rng.integers(10, 100))
            d.rectangle([xa, 130, xa + 12, 205], fill=(6, 6, 7))
            d.ellipse([xa, 116, xa + 12, 130], fill=(6, 6, 7))
        if rng.random() < 0.3:
            d.rectangle([x0, 0, x0 + 10, h], fill=(36, 36, 38))
        if rng.random() < 0.45:
            c = int(rng.integers(74, 104))
            yb = int(rng.choice([40, 64, 64, 96, 128, 150, 200]))
            d.rectangle([x0, 0, x0 + 128, yb], fill=(c, c, int(c * 0.97)))
            for yl in range(4, yb, 6):
                d.line([(x0, yl), (x0 + 128, yl)], fill=(c - 16, c - 16, c - 17), width=1)
            d.rectangle([x0, yb, x0 + 128, yb + 2], fill=(c + 20, c + 20, c + 20))
    im = im.filter(ImageFilter.GaussianBlur(1.0))
    A.put("interior", pil_arr(im), np.full((h, W), 0.5, np.float32), np.zeros((h, W), np.float32), flatn(W, h))

    w, h = 1024, 768
    v = vgrad(w, h)
    yy = np.arange(h, dtype=np.float32)[:, None] * np.ones((1, w), np.float32)
    n1 = noise(w, h, 6, 5, 531, 4)
    slat = (yy % 24) / 24.0
    hm = np.sin(slat * np.pi) ** 0.5 * 5.0 - (slat < 0.12) * 5.0
    alb = np.dstack([0.66 + (n1 - 0.5) * 0.03] * 3) * np.array([0.99, 1.0, 1.01], np.float32)
    alb *= (0.88 + 0.2 * np.sin(np.clip((slat - 0.12) / 0.88, 0, 1) * np.pi) ** 0.7)[..., None]
    alb *= (1 + 0.1 * np.exp(-((slat - 0.42) / 0.07) ** 2))[..., None]
    alb *= (1 - (slat < 0.12) * 0.5)[..., None]
    alb *= (1 - ((slat > 0.12) & (slat < 0.18)) * 0.12)[..., None]
    alb *= (1.0 - 0.5 * scuffs(w, h, 535, 30, (0.03, 0.3), (30, 200), (1, 3)) / max(WEAR, 1e-3) * 0.25)[..., None]
    rng = np.random.default_rng(533)
    alb *= (1.0 + np.repeat(rng.uniform(-0.035, 0.035, h // 24), 24)[:, None])[..., None]
    alb *= (1.0 - 0.1 * streaks(w, h, 534, 40, 200, 700, 7.0) / max(WEAR, 1e-3))[..., None]
    rough = 0.42 + (n1 - 0.5) * 0.08
    metal = np.full((h, w), 0.35, np.float32)
    bar = (v < 0.045).astype(np.float32)
    alb = mix(alb, (0.16, 0.165, 0.17), bar)
    hm = hm * (1 - bar) + bar * 3
    A.put("door", alb, rough, metal, h2n(hm, 1.0))

    for i in range(20):
        r = R["garage_%d" % (i + 1)]
        S = 2
        im = Image.new("RGB", (r.w * S, r.h * S), (24, 26, 29))
        d = ImageDraw.Draw(im)
        d.text((r.w * S // 2, r.h * S // 2 + 10 * S), str(i + 1), font=font(F_DIN, 176 * S), fill=(240, 240, 238), anchor="mm")
        alb = pil_arr(im.resize((r.w, r.h), Image.LANCZOS))
        A.put("garage_%d" % (i + 1), alb, np.full((r.h, r.w), 0.42, np.float32), np.full((r.h, r.w), 0.1, np.float32), flatn(r.w, r.h))

    def text_board(reg, text, fg, bg, f, size):
        r = R[reg]
        S = 2
        im = Image.new("RGB", (r.w * S, r.h * S), bg)
        d = ImageDraw.Draw(im)
        d.text((r.w * S // 2, r.h * S // 2 + 6 * S), text, font=font(f, size * S), fill=fg, anchor="mm")
        alb = pil_arr(im.resize((r.w, r.h), Image.LANCZOS))
        A.put(reg, alb, np.full((r.h, r.w), 0.42, np.float32), np.full((r.h, r.w), 0.1, np.float32), flatn(r.w, r.h))

    text_board("text_control", "R A C E   C O N T R O L", (238, 238, 236), (24, 26, 29), F_FUTURA, 150)
    text_board("text_pitlane", "P I T   L A N E", (238, 238, 236), (24, 26, 29), F_FUTURA, 150)

    def swatch(reg, col, rough0, metal0=0.0, grain=0.0, seed=0):
        r = R[reg]
        n = noise(r.w, r.h, 24, 12, 600 + seed, 4) if grain else np.full((r.h, r.w), 0.5, np.float32)
        alb = np.array(col, np.float32)[None, None, :] * (1.0 + (n[..., None] - 0.5) * grain)
        A.put(reg, alb, np.full((r.h, r.w), rough0, np.float32) + (n - 0.5) * grain * 0.3, np.full((r.h, r.w), metal0, np.float32), h2n(n * 6 * grain, 1.0) if grain else flatn(r.w, r.h))

    swatch("red", (0.62, 0.05, 0.04), 0.4)
    swatch("green", (0.16, 0.3, 0.12), 0.9)
    swatch("galv", (0.553, 0.573, 0.588), 0.55, 0.0, 0.07, 1)
    swatch("hedge", (0.17, 0.3, 0.11), 0.92, 0.0, 1.3, 2)
    swatch("blue", (0.176, 0.353, 0.659), 0.5)
    swatch("orange", (0.91, 0.392, 0.118), 0.45, 0.0, 0.07, 9)
    ro = R["orange"]
    cn = noise(ro.w, ro.h, 40, 2, 931, 2, contrast=1.0)
    oa = np.array((0.902, 0.431, 0.118), np.float32)[None, None, :] * (1.0 + (cn[..., None] - 0.5) * 0.06)
    A.put("orange", oa, np.full((ro.h, ro.w), 0.38, np.float32), np.zeros((ro.h, ro.w), np.float32), flatn(ro.w, ro.h))
    swatch("tyre", (0.07, 0.07, 0.072), 0.82, 0.0, 0.25, 3)
    swatch("satin", (0.604, 0.62, 0.635), 0.55, 0.25, 0.03, 4)
    yy, xx = np.mgrid[0:128, 0:128]
    dm = np.minimum((xx * 2 + yy) % 32, (xx * 2 - yy) % 32).astype(np.float32)
    st = np.clip(1.0 - dm / 4.0, 0, 1)
    alb = np.array((0.4, 0.34, 0.27), np.float32)[None, None, :] * (1.0 - 0.5 * st[..., None]) * (0.9 + 0.2 * noise(128, 128, 12, 12, 771, 3)[..., None])
    A.put("bark", alb, np.full((128, 128), 0.9, np.float32), np.zeros((128, 128), np.float32), h2n(-st * 4.0, 1.0))
    for reg, col in (("quilt_red", (0.7, 0.07, 0.05)), ("quilt_blue", (0.1, 0.3, 0.72))):
        yy, xx = np.mgrid[0:128, 0:128]
        dm = np.minimum((xx + yy) % 32, (xx - yy) % 32).astype(np.float32)
        st = np.clip(1.0 - dm / 3.0, 0, 1)
        alb = np.array(col, np.float32)[None, None, :] * (1.0 - 0.45 * st[..., None])
        A.put(reg, alb, np.full((128, 128), 0.6, np.float32), np.zeros((128, 128), np.float32), h2n(-st * 3.0, 1.0))

    def steel(tone, seed, rough0, metal0):
        h = 128
        n1 = noise(W, h, 20, 2, seed, 4)
        alb = np.dstack([tone[0] + (n1 - 0.5) * 0.015, tone[1] + (n1 - 0.5) * 0.015, tone[2] + (n1 - 0.5) * 0.015])
        return alb, rough0 + (n1 - 0.5) * 0.06, np.full((h, W), metal0, np.float32), flatn(W, h)

    A.put("steel_white", *steel((0.8, 0.805, 0.81), 561, 0.38, 0.1))
    A.put("steel_dark", *steel((0.105, 0.11, 0.118), 571, 0.42, 0.3))

    h = 256
    v = vgrad(W, h)
    xx = (np.arange(W)[None, :] % 128) / 128.0 * np.ones((h, 1), np.float32)
    n1 = noise(W, h, 40, 3, 582, 3)
    shades = [(0.13, 0.27, 0.52), (0.115, 0.245, 0.48), (0.15, 0.295, 0.55), (0.12, 0.26, 0.5), (0.5, 0.52, 0.55)]
    rngs = np.random.default_rng(583)
    order = [int(k) for k in rngs.integers(0, 4, 32)]
    cols = np.array([shades[k] for k in order], np.float32)
    cols *= rngs.uniform(0.96, 1.04, (32, 1)).astype(np.float32)
    col = np.repeat(cols, 128, axis=0)[None, :, :]
    alb = col * (0.97 + n1[..., None] * 0.06)
    edge = np.clip(1 - np.minimum(xx, 1 - xx) / 0.06, 0, 1)
    alb *= (1 - edge * 0.35)[..., None]
    hm = -edge * 1.0
    rib = ((v > 0.6) & (v < 0.9) & (np.abs(xx - 0.5) < 0.3) & (((np.arange(h)[:, None]) % 12) < 3)).astype(np.float32)
    hm += rib * 0.3
    alb *= (1 - rib * 0.04)[..., None]
    A.put("seats", alb, 0.4 + n1 * 0.04, np.zeros((h, W), np.float32), h2n(hm, 1.0))

    n1 = noise(W, h, 6, 1, 591, 5)
    n2 = noise(W, h, 60, 6, 592, 3)
    alb = np.dstack([0.58 + (n1 - 0.5) * 0.03 + (n2 - 0.5) * 0.01] * 3)
    A.put("floor", alb, 0.1 + (n1 - 0.5) * 0.04, np.zeros((h, W), np.float32), flatn(W, h))

    seam = lines(h, list(range(0, W + 1, 128)), [], 6)
    n1 = noise(W, h, 10, 2, 595, 4)
    alb = np.dstack([0.74 + (n1 - 0.5) * 0.03] * 3)
    alb = mix(alb, (0.56, 0.57, 0.58), seam * 0.6)
    A.put("roof", alb, 0.45 + (n1 - 0.5) * 0.06, np.full((h, W), 0.2, np.float32), groove(seam, -3.0, 1.5))

    c = tiled("Concrete031", "Color", W, h, 1.0)
    n1 = noise(W, h, 8, 1, 597, 4)
    joint = lines(h, list(range(0, W + 1, 512)), [0, 255], 3)
    alb = (c - c.mean()) * 0.25 + np.array([0.47, 0.47, 0.46], np.float32) + tones(h, 598, 8, 1, 0.035)[..., None]
    alb *= (0.97 + n1 * 0.06)[..., None]
    alb = mix(alb, (0.27, 0.27, 0.27), joint * 0.8)
    nrm = nadd(ndec(tiled("Concrete031", "NormalGL", W, h, 1.0), 0.18), groove(joint, 2.0, 1.0))
    A.put("paving", alb, tiled("Concrete031", "Roughness", W, h, 1.0, gray=True) * 0.25 + 0.55, np.zeros((h, W), np.float32), nrm)

    c = tiled("Concrete034", "Color", W, h, 1.0)
    n1 = noise(W, h, 10, 1, 599, 4)
    alb = (c - c.mean()) * 0.2 + np.array([0.66, 0.66, 0.65], np.float32)
    alb *= (0.97 + n1 * 0.06)[..., None]
    nos = ss(0.9, 0.92, v)
    alb = mix(alb, (0.86, 0.86, 0.84), nos * 0.9)
    A.put("precast", alb, tiled("Concrete034", "Roughness", W, h, 1.0, gray=True) * 0.25 + 0.55, np.zeros((h, W), np.float32), ndec(tiled("Concrete034", "NormalGL", W, h, 1.0), 0.2))
    A.save()


def led_mask(w, h, pitch):
    yy, xx = np.mgrid[0:h, 0:w]
    fx = (xx % pitch) / pitch - 0.5
    fy = (yy % pitch) / pitch - 0.5
    return np.clip(1.2 - (fx * fx + fy * fy) * 6.0, 0, 1).astype(np.float32)


def build_emissive():
    A = Atlas("emissive", emit=True)
    A.alb[:] = 0.02
    A.rough[:] = 0.3
    w, h = 1024, 384
    im = Image.new("RGB", (w, h), (0, 0, 0))
    d = ImageDraw.Draw(im)
    f1 = font(F_DIN, 46)
    f2 = font(F_DIN, 40)
    d.rectangle([0, 0, w, 56], fill=(200, 20, 20))
    d.text((20, 32), "LAP 12 / 30", font=f1, fill=(255, 255, 255), anchor="lm")
    d.text((w - 20, 32), "RACE  0:24:51", font=f1, fill=(255, 255, 255), anchor="rm")
    codes = ["KRV", "ZEL", "TAQ", "ORB", "MDX", "VKY", "HAL", "NUR", "PIX", "SOM", "DRA", "ELO"]
    gaps = ["LEADER", "+1.482", "+3.907", "+4.115", "+9.660", "+12.03", "+12.87", "+19.44", "+21.02", "+28.71", "+33.90", "+41.26"]
    for i in range(12):
        cx = 20 + (i // 6) * 512
        cy = 84 + (i % 6) * 50
        d.text((cx, cy), "%2d" % (i + 1), font=f2, fill=(255, 210, 40), anchor="lm")
        d.text((cx + 80, cy), codes[i], font=f2, fill=(255, 255, 255), anchor="lm")
        d.text((cx + 470, cy), gaps[i], font=f2, fill=(90, 255, 120) if i == 0 else (235, 235, 235), anchor="rm")
    e = pil_arr(im) * led_mask(w, h, 4)[..., None]
    w, h = 512, 256
    rng = np.random.default_rng(11)
    im = Image.new("RGB", (w, h), (5, 7, 12))
    d = ImageDraw.Draw(im)
    for k, colr in enumerate(((240, 60, 60), (60, 200, 255), (250, 210, 60), (90, 230, 120))):
        y0 = 30 + k * 56
        d.line([(10, y0 + 46), (w - 10, y0 + 46)], fill=(40, 46, 60), width=1)
        yv = 20.0
        pts = []
        for x in range(10, w - 10, 6):
            yv = float(np.clip(yv + rng.normal(0, 7), 2, 42))
            pts.append((x, y0 + 44 - yv))
        d.line(pts, fill=colr, width=2)
    d.rectangle([0, 0, w, 18], fill=(24, 40, 80))
    e = pil_arr(im)
    A.put("screen_b", e * 0.3 + 0.01, None, None, None, e)
    im = Image.new("RGB", (w, h), (6, 6, 8))
    d = ImageDraw.Draw(im)
    f4 = font(F_MONO, 13)
    for i in range(14):
        y = 12 + i * 17
        d.rectangle([8, y - 6, 26, y + 6], fill=(230, 230, 230) if i else (250, 210, 60))
        d.rectangle([34, y - 5, 34 + int(rng.integers(60, 120)), y + 5], fill=(70, 74, 84))
        d.text((210, y), "%.3f" % rng.uniform(0.1, 30), font=f4, fill=(120, 230, 140) if rng.random() < 0.3 else (200, 200, 205), anchor="lm")
    pts = [(350 + 70 * np.cos(t) * (1 + 0.3 * np.sin(3 * t)) + 40, 128 + 80 * np.sin(t) * (1 + 0.2 * np.cos(2 * t))) for t in np.linspace(0, 2 * np.pi, 60)]
    d.line(pts, fill=(220, 220, 225), width=3)
    e = pil_arr(im)
    A.put("screen_c", e * 0.3 + 0.01, None, None, None, e)

    w = h = 256
    m = led_mask(w, h, 32)
    lens = np.dstack([0.75 * m + 0.08, 0.75 * m + 0.08, 0.7 * m + 0.08])
    A.put("flood_led", lens, np.full((h, w), 0.15, np.float32), None, None, np.zeros((h, w, 3), np.float32))
    yy, xx = np.mgrid[0:h, 0:w]
    rr = np.hypot(xx - 127.5, yy - 127.5) / 128
    m = led_mask(w, h, 16) * (rr < 0.92)
    lens = np.dstack([0.19 * m + 0.045, 0.02 * m + 0.008, 0.02 * m + 0.008])
    rim = ((rr > 0.92)).astype(np.float32)
    lens = mix(lens, (0.02, 0.02, 0.02), rim)
    A.put("start_led", lens, np.full((h, w), 0.1, np.float32), None, None, np.zeros((h, w, 3), np.float32))

    w, h = 512, 256
    im = Image.new("RGB", (w, h), (4, 6, 14))
    d = ImageDraw.Draw(im)
    f3 = font(F_MONO, 15)
    d.rectangle([0, 0, w, 22], fill=(30, 60, 140))
    d.text((8, 11), "SECTOR TIMES   S1      S2      S3     LAST", font=f3, fill=(255, 255, 255), anchor="lm")
    rng = np.random.default_rng(7)
    for i in range(12):
        y = 34 + i * 18
        cols = [(200, 60, 220), (60, 220, 90), (240, 220, 60), (230, 230, 230)]
        d.text((8, y), "%2d %s" % (i + 1, codes[i]), font=f3, fill=(255, 255, 255), anchor="lm")
        for k in range(3):
            d.text((150 + k * 76, y), "%.3f" % rng.uniform(28, 36), font=f3, fill=cols[int(rng.integers(0, 4))], anchor="lm")
        d.text((384, y), "1:%06.3f" % rng.uniform(41, 44), font=f3, fill=(230, 230, 230), anchor="lm")
    e = pil_arr(im)
    A.put("screen", e * 0.3 + 0.01, None, None, None, e)
    yy, xx = np.mgrid[0:256, 0:512]
    gl = np.exp(-((yy - 127.5) / 30.0) ** 2) * np.clip(np.minimum(xx, 511 - xx) / 60.0, 0, 1)
    gl = (gl * 0.75).astype(np.float32)
    A.put("floor_glow", np.dstack([np.full((256, 512), 0.58, np.float32)] * 3), np.full((256, 512), 0.17, np.float32), None, None, np.dstack([gl, gl, gl * 0.97]))
    A.put("white_led", np.full((128, 256, 3), 0.85, np.float32), np.full((128, 256), 0.3, np.float32), None, None, np.full((128, 256, 3), 1.0, np.float32))
    pm = led_mask(256, 256, 8)
    w, h = 1024, 128
    yy, xx = np.mgrid[0:h, 0:w]
    pm = led_mask(w, h, 4)
    seam = ((xx % 64) < 2) | (np.abs(yy - h // 2) < 1)
    edge = (yy < 7) | (yy > h - 8)
    base = np.where(seam, 0.03, 0.085 + 0.012 * pm).astype(np.float32)
    alb = np.dstack([base, base * 1.12, base * 1.3])
    alb = mix(alb, (0.42, 0.43, 0.44), edge.astype(np.float32))
    rough = np.where(edge, 0.4, np.where(seam, 0.5, 0.1)).astype(np.float32)
    em = (0.012 * pm * (~seam) * (~edge)).astype(np.float32)
    A.put("led_band", alb, rough, None, None, np.dstack([em * 0.95, em * 0.98, em]))
    pm = led_mask(256, 256, 8)
    A.put("panel_off", np.dstack([0.05 * pm + 0.015] * 3), np.full((256, 256), 0.25, np.float32), None, None, np.zeros((256, 256, 3), np.float32))
    A.save(maps=("albedo", "orm"))


def build_contact():
    A = Atlas("contact", alpha=True)
    w, h = ATLAS_SIZE["contact"]
    v = vgrad(w, h)
    A.alb[:] = 0.0
    A.alpha[:] = 0.62 * v ** 2.2
    A.alpha[:2] = 0.0
    A.save(maps=("albedo",))


def build_frond():
    A = Atlas("frond", alpha=True)
    S = 4
    im = Image.new("RGBA", (512 * S, 256 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    rng = np.random.default_rng(31)
    for k, base in enumerate(((58, 104, 44), (128, 104, 62))):
        cy = (64 + k * 128) * S
        d.line([(4 * S, cy), (506 * S, cy)], fill=(int(base[0] * 0.8), int(base[1] * 0.8), int(base[2] * 0.7), 255), width=3 * S)
        for i in range(124):
            x = (10 + i * 3.98) * S
            t = i / 123.0
            ln = (54 * math.sin(math.pi * min(t * 0.9 + 0.12, 1.0)) + 6) * S
            for sgn in (-1, 1):
                j = rng.uniform(0.8, 1.15)
                c = tuple(int(v * rng.uniform(0.8, 1.2)) for v in base) + (255,)
                d.line([(x, cy), (x + 16 * S * j, cy + sgn * ln * j)], fill=c, width=int(2.0 * S))
    im = im.resize((512, 256), Image.LANCZOS).filter(ImageFilter.GaussianBlur(0.7))
    arr = np.asarray(im, dtype=np.float32) / 255.0
    A.alb[:] = arr[..., :3]
    mask = arr[..., 3] > 0.05
    for c in range(3):
        ch = A.alb[..., c]
        ch[~mask] = (0.2, 0.36, 0.15)[c]
    A.alb[128:][~mask[128:]] = np.array([0.45, 0.37, 0.22], np.float32)
    A.alpha[:] = np.clip(arr[..., 3] * 1.9, 0, 1)
    A.save(maps=())


def build_flag():
    A = Atlas("flag")
    w, h = 1024, 512
    S = 2
    im = Image.new("RGB", (w * S, h * S), (236, 236, 232))
    d = ImageDraw.Draw(im)
    c = 64 * S
    for i in range(16):
        for j in range(8):
            if (i + j) % 2 == 0:
                d.rectangle([i * c, j * c, (i + 1) * c - 1, (j + 1) * c - 1], fill=(22, 22, 24))
    alb = pil_arr(im.resize((w, h), Image.LANCZOS))
    wv = tiled("Fabric061", "Color", w, h, 0.25).mean(axis=2)
    alb *= (0.85 + (wv - wv.mean()) * 1.2)[..., None]
    n1 = noise(w, h, 6, 3, 701, 4)
    alb = alb * (0.9 + n1[..., None] * 0.15) * 0.92 + 0.02
    A.put("flag", alb, np.full((h, w), 0.8, np.float32), None, ndec(tiled("Fabric061", "NormalGL", w, h, 0.25), 0.5))
    A.save(maps=("albedo", "normal"))


if __name__ == "__main__":
    which = sys.argv[1:] or ["barriers", "signage", "buildings", "emissive", "flag", "frond", "contact"]
    for k in which:
        globals()["build_" + k]()
        print("built", k)
