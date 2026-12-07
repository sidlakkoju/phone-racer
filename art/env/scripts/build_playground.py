"""Roadster playground pieces: the C-curl show ramp, a gap jump, a kicker, a loop and a banked hairpin.

    blender -b -P art/env/scripts/build_playground.py              build, export, save art/env/playground.blend
    blender -b -P art/env/scripts/build_playground.py -- render    also render checks to art/env/renders/playground/

Each piece exports to game/env/hd/playground_<name>.glb with three meshes: the visible model,
<name>_col_ground (drivable tops) and <name>_col_wall (everything else a car body can hit).
Blender +Y is the direction of travel; a piece's origin is the ground-level centre of its entry edge.
"""
import bpy
import bmesh
import os
import sys
import math
import json
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import envlib
from envlib import MB, to_object, collection, export_glb, tri_count

RENDERS = os.path.join(envlib.RENDERS, "playground")
MATS = ["pg_concrete", "pg_line", "pg_steel", "pg_dark", "pg_led_white", "pg_led_red"]
CONCRETE, LINE, STEEL, DARK, LED_W, LED_R = range(6)
TILE = 6.0
LIFT = 0.015
LED_BAND = 0.1
Z4 = [(0.0, 0.0)] * 4
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- textures and materials

def fbm(n, beta, seed):
    rng = np.random.default_rng(seed)
    f = np.fft.fft2(rng.standard_normal((n, n)))
    fx = np.fft.fftfreq(n)[:, None]
    fy = np.fft.fftfreq(n)[None, :]
    r = np.sqrt(fx * fx + fy * fy)
    r[0, 0] = 1.0
    f *= 1.0 / r ** beta
    f[0, 0] = 0.0
    out = np.real(np.fft.ifft2(f))
    return out / out.std()


def save_image(name, rgb, noncolor=False):
    n = rgb.shape[0]
    img = bpy.data.images.new(name, n, n, alpha=False)
    # always written as raw data: Blender embeds an ICC profile in sRGB JPEGs, which Godot fails to decode
    img.colorspace_settings.name = "Non-Color"
    px = np.ones((n, n, 4), dtype=np.float32)
    px[:, :, :3] = np.clip(rgb, 0, 1)
    img.pixels.foreach_set(px.ravel())
    path = os.path.join(envlib.TEX, name)
    img.filepath_raw = path
    img.file_format = "JPEG"
    try:
        img.save(quality=90)
    except TypeError:
        img.save()
    bpy.data.images.remove(img)
    return path


def gen_textures(n=1024):
    """Tileable 6 m concrete: four 3 m cast panels with blotchy tone, faint seams and pores."""
    os.makedirs(envlib.TEX, exist_ok=True)
    tone = 0.78 + 0.014 * fbm(n, 2.0, 11) + 0.016 * fbm(n, 1.2, 12) + 0.012 * fbm(n, 0.4, 13)
    ii = np.arange(n)
    half = n // 2
    rng = np.random.default_rng(5)
    for a in range(2):
        for b in range(2):
            tone[a * half:(a + 1) * half, b * half:(b + 1) * half] += rng.uniform(-0.022, 0.022)
    d = np.minimum(ii % half, half - ii % half).astype(np.float64)
    seam = np.maximum(np.exp(-(d[:, None] / 1.6) ** 2), np.exp(-(d[None, :] / 1.6) ** 2))
    edge = np.maximum(np.exp(-(d[:, None] / 14.0) ** 2), np.exp(-(d[None, :] / 14.0) ** 2))
    pores = np.clip(fbm(n, 0.1, 14) - 2.6, 0, 1)
    tone = tone * (1 - 0.3 * seam) * (1 - 0.035 * edge) - 0.12 * pores
    rgb = np.stack([tone * 1.0, tone * 0.992, tone * 0.968], axis=2)
    save_image("playground_concrete_albedo.jpg", rgb)
    h = -1.2 * seam + 0.1 * fbm(n, 1.0, 15) + 0.05 * fbm(n, 0.2, 16) - 1.5 * pores
    gx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.9
    gy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.9
    ln = np.sqrt(gx * gx + gy * gy + 1.0)
    nrm = np.stack([-gx / ln * 0.5 + 0.5, -gy / ln * 0.5 + 0.5, 1.0 / ln * 0.5 + 0.5], axis=2)
    save_image("playground_concrete_normal.jpg", nrm, True)


def make_materials():
    out = []

    def new(name, color, rough, metal=0.0, emit=None, strength=0.0):
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        b = next(nd for nd in m.node_tree.nodes if nd.type == "BSDF_PRINCIPLED")
        b.inputs["Base Color"].default_value = (*color, 1)
        b.inputs["Roughness"].default_value = rough
        b.inputs["Metallic"].default_value = metal
        if emit:
            b.inputs["Emission Color"].default_value = (*emit, 1)
            b.inputs["Emission Strength"].default_value = strength
        m.use_backface_culling = True
        out.append(m)
        return m, b

    m, b = new("pg_concrete", (0.4, 0.4, 0.39), 0.82)
    nt = m.node_tree
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(os.path.join(envlib.TEX, "playground_concrete_albedo.jpg"))
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    t2 = nt.nodes.new("ShaderNodeTexImage")
    t2.image = bpy.data.images.load(os.path.join(envlib.TEX, "playground_concrete_normal.jpg"))
    t2.image.colorspace_settings.name = "Non-Color"
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = 0.8
    nt.links.new(t2.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    new("pg_line", (0.86, 0.86, 0.84), 0.6)
    new("pg_steel", (0.56, 0.58, 0.6), 0.42, 0.75)
    new("pg_dark", (0.03, 0.03, 0.035), 0.55, 0.2)
    # #fff4e8 and #ff1a10 in linear; strengths chosen to bloom at night without clipping to white by day
    new("pg_led_white", (1.0, 0.9, 0.8), 0.4, 0.0, (1.0, 0.905, 0.807), 2.5)
    new("pg_led_red", (1.0, 0.02, 0.01), 0.4, 0.0, (1.0, 0.0103, 0.0052), 3.0)
    return out


# ---------------------------------------------------------------- mesh helpers

def quad(mb, a, b, c, d, mat, uv=Z4):
    mb.face([tuple(a), tuple(b), tuple(c), tuple(d)], uv, mat)


def obox(mb, c, hx, hy, hz, mat):
    c, hx, hy, hz = Vector(c), Vector(hx), Vector(hy), Vector(hz)
    if hx.cross(hy).dot(hz) < 0:
        hz = -hz
    p = lambda i, j, k: c + hx * i + hy * j + hz * k
    quad(mb, p(-1, -1, -1), p(1, -1, -1), p(1, -1, 1), p(-1, -1, 1), mat)
    quad(mb, p(1, 1, -1), p(-1, 1, -1), p(-1, 1, 1), p(1, 1, 1), mat)
    quad(mb, p(1, -1, -1), p(1, 1, -1), p(1, 1, 1), p(1, -1, 1), mat)
    quad(mb, p(-1, 1, -1), p(-1, -1, -1), p(-1, -1, 1), p(-1, 1, 1), mat)
    quad(mb, p(-1, -1, 1), p(1, -1, 1), p(1, 1, 1), p(-1, 1, 1), mat)
    quad(mb, p(-1, 1, -1), p(1, 1, -1), p(1, -1, -1), p(-1, -1, -1), mat)


def box(mb, x0, y0, z0, x1, y1, z1, mat):
    obox(mb, ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), ((x1 - x0) / 2, 0, 0), (0, (y1 - y0) / 2, 0), (0, 0, (z1 - z0) / 2), mat)


def basis(a):
    ref = Z if abs(a.z) < 0.9 else X
    e1 = ref.cross(a).normalized()
    return e1, a.cross(e1)


def tube(mb, p0, p1, r, mat, n=4):
    p0, p1 = Vector(p0), Vector(p1)
    a = (p1 - p0).normalized()
    e1, e2 = basis(a)
    ds = [e1 * math.cos(math.pi / 4 + 2 * math.pi * k / n) + e2 * math.sin(math.pi / 4 + 2 * math.pi * k / n) for k in range(n + 1)]
    for k in range(n):
        quad(mb, p0 + ds[k] * r, p0 + ds[k + 1] * r, p1 + ds[k + 1] * r, p1 + ds[k] * r, mat)


def beam(mb, p0, p1, a, mat):
    """Solid square bar, used for collision stand-ins of trusses."""
    p0, p1 = Vector(p0), Vector(p1)
    ax = p1 - p0
    e1, e2 = basis(ax.normalized())
    obox(mb, (p0 + p1) / 2, e1 * a / 2, e2 * a / 2, ax / 2, mat)


def truss(mb, p0, p1, a, mat=STEEL, rc=0.05, rd=0.028, col=None):
    """Square box truss: four chords, a zig-zag diagonal and a batten per panel on each face."""
    p0, p1 = Vector(p0), Vector(p1)
    ax = p1 - p0
    ln = ax.length
    ax.normalize()
    e1, e2 = basis(ax)
    h = a / 2 - rc
    cs = [e1 * h + e2 * h, -e1 * h + e2 * h, -e1 * h - e2 * h, e1 * h - e2 * h]
    for c in cs:
        tube(mb, p0 + c, p1 + c, rc, mat, 6)
    panels = max(1, int(round(ln / a)))
    for i in range(panels + 1):
        sa = p0 + ax * (ln * i / panels)
        for k in range(4):
            tube(mb, sa + cs[k], sa + cs[(k + 1) % 4], rd, mat)
            if i < panels:
                sb = p0 + ax * (ln * (i + 1) / panels)
                c0, c1 = cs[k], cs[(k + 1) % 4]
                if i % 2:
                    c0, c1 = c1, c0
                tube(mb, sa + c0, sb + c1, rd, mat)
    if col is not None:
        beam(col, p0, p1, a, 0)


def fixture(mb, pos, aim, size=0.36, hang=0.0):
    """Stage light: dark can with a glowing lens, optionally on a drop rod from above."""
    pos = Vector(pos)
    f = Vector(aim).normalized()
    u, v = basis(f)
    obox(mb, pos, u * size / 2, v * size / 2, f * size * 0.6, DARK)
    c = pos + f * (size * 0.6 + 0.004)
    k = size * 0.38
    quad(mb, c - u * k - v * k, c + u * k - v * k, c + u * k + v * k, c - u * k + v * k, LED_W)
    if hang:
        tube(mb, pos, pos + Z * hang, 0.025, DARK)


def uplight(mb, x, y, s=0.32):
    box(mb, x - s / 2, y - s / 2, 0, x + s / 2, y + s / 2, 0.22, DARK)
    k = s * 0.36
    quad(mb, (x - k, y - k, 0.224), (x + k, y - k, 0.224), (x + k, y + k, 0.224), (x - k, y + k, 0.224), LED_W)


def ground_led(mb, pts, mat=LED_R, w=0.1, h=0.04):
    for a, b in zip(pts[:-1], pts[1:]):
        x0, x1 = min(a[0], b[0]) - w / 2, max(a[0], b[0]) + w / 2
        y0, y1 = min(a[1], b[1]) - w / 2, max(a[1], b[1]) + w / 2
        box(mb, x0, y0, 0, x1, y1, h, mat)


# ---------------------------------------------------------------- profiles

class Frame:
    __slots__ = ("P", "L", "N", "s", "th")

    def __init__(self, P, L, N, s, th=0.0):
        self.P, self.L, self.N, self.s, self.th = P, L, N, s, th


def integrate(kfun, length, ds, fine=0.005):
    """Integrate a curvature function into a side profile [(s, y, z, heading)] sampled every ~ds."""
    n = int(math.ceil(length / ds))
    sub = max(1, int(math.ceil(length / n / fine)))
    h = length / n / sub
    y = z = th = 0.0
    out = [(0.0, 0.0, 0.0, 0.0)]
    for i in range(n * sub):
        k = kfun((i + 0.5) * h)
        t2 = th + k * h
        m = (th + t2) / 2
        y += math.cos(m) * h
        z += math.sin(m) * h
        th = t2
        if (i + 1) % sub == 0:
            out.append(((i + 1) * h, y, z, th))
    return out


def arcs(segs, b, lead=0.0):
    """Curvature function for a chain of ("arc", degrees, radius) / ("line", length) pieces after a flat
    lead-in, box-filtered over b metres so curvature never jumps. Returns (kfun, total length)."""
    raw = []
    s = lead + b / 2
    for sg in segs:
        if sg[0] == "arc":
            ln = abs(math.radians(sg[1]) * sg[2])
            raw.append((s, s + ln, math.copysign(1.0 / sg[2], sg[1])))
        else:
            ln = sg[1]
        s += ln
    total = s + b / 2

    def k(x):
        a0, a1 = x - b / 2, x + b / 2
        return sum(kv * max(0.0, min(a1, s1) - max(a0, s0)) for s0, s1, kv in raw) / b
    return k, total


def solve(f, lo, hi, n=40):
    flo = f(lo)
    for _ in range(n):
        mid = (lo + hi) / 2
        fm = f(mid)
        if (fm > 0) == (flo > 0):
            lo, flo = mid, fm
        else:
            hi = mid
    return (lo + hi) / 2


def lifted(prof, start=True, end=False):
    """Raise a profile LIFT above the ground except at its flush edges, so decks don't z-fight the floor."""
    total = prof[-1][0]
    out = []
    for s, y, z, th in prof:
        k = (smooth(s / 0.4) if start else 1.0) * (smooth((total - s) / 0.4) if end else 1.0)
        out.append((s, y, z + LIFT * k, th))
    return out


def frames_from_profile(prof, xfun=None, y0=0.0, reverse=False, yend=0.0):
    out = []
    for s, y, z, th in prof:
        x = xfun(s) if xfun else 0.0
        if reverse:
            out.append(Frame(Vector((x, yend - y, z)), X.copy(), Vector((0, math.sin(th), math.cos(th))), -s, -th))
        else:
            out.append(Frame(Vector((x, y0 + y, z)), X.copy(), Vector((0, -math.sin(th), math.cos(th))), s, th))
    if reverse:
        out.reverse()
        s0 = out[0].s
        for f in out:
            f.s -= s0
    return out


# ---------------------------------------------------------------- the deck ribbon

def ribbon(vis, gnd, wall, fr, w, hk_l, hk_r, led, mode="slab", th=0.45, kw_l=0.16, kw_r=0.16, nsub=1,
           cap_start=False, cap_end=False, flush_l=False, flush_r=False, kerb_mat=STEEL, lines=True):
    """Loft a deck along frames. Cross-section, left to right: side fascia, LED band, kerb top (LED),
    kerb inner face, deck (concrete / white line / concrete / white line / concrete), then mirrored.
    mode "slab" gives a th-thick plank with an underside; "solid" drops the sides to the ground.
    The deck goes to gnd; kerbs, sides, underside and caps go to wall. A flush (zero height) kerb strip
    is drivable, so it joins gnd instead."""
    n = len(fr)
    side_mat = STEEL if mode == "slab" else CONCRETE
    a_in = [-w / 2]
    if lines:
        a_in += [-w / 2 + 0.4, -w / 2 + 0.52]
    for k in range(1, nsub):
        a_in.append(-w / 2 + 0.52 + (w - 1.04) * k / nsub)
    if lines:
        a_in += [w / 2 - 0.52, w / 2 - 0.4]
    a_in.append(w / 2)
    deck_mats = []
    for k in range(len(a_in) - 1):
        deck_mats.append(LINE if lines and k in (1, len(a_in) - 3) else CONCRETE)

    def pt(f, a, h):
        return f.P + f.L * a + f.N * h

    def down(f, p):
        if mode == "solid":
            return Vector((p.x, p.y, 0.0))
        q = Vector((p.x, p.y, p.z)) - f.N * th
        q.z = max(q.z, 0.0)
        return q

    secs = []
    for i, f in enumerate(fr):
        hl, hr = hk_l[i], hk_r[i]
        al, ar = -w / 2 - kw_l, w / 2 + kw_r
        l1 = pt(f, al, hl - LED_BAND)
        l1.z = max(l1.z, 0.0)
        r1 = pt(f, ar, hr - LED_BAND)
        r1.z = max(r1.z, 0.0)
        left = [down(f, pt(f, al, 0)), l1, pt(f, al, hl), pt(f, -w / 2, hl)]
        right = [pt(f, w / 2, hr), pt(f, ar, hr), r1, down(f, pt(f, ar, 0))]
        deck = [pt(f, a, 0) for a in a_in]
        secs.append((left, deck, right))

    def uv_deck(i, a):
        return (a / TILE, fr[i].s / TILE)

    def uv_side(i, c):
        return (fr[i].s / TILE, c / TILE)

    for i in range(n - 1):
        (l0, d0, r0), (l1, d1, r1) = secs[i], secs[i + 1]
        lm = led[i]
        # deck
        for k in range(len(a_in) - 1):
            uv = [uv_deck(i, a_in[k]), uv_deck(i, a_in[k + 1]), uv_deck(i + 1, a_in[k + 1]), uv_deck(i + 1, a_in[k])]
            quad(vis, d0[k], d0[k + 1], d1[k + 1], d1[k], deck_mats[k], uv)
        ga = [0, len(a_in) - 1] if nsub == 1 else [0] + list(range(3 if lines else 1, len(a_in) - (3 if lines else 1))) + [len(a_in) - 1]
        for k0, k1 in zip(ga[:-1], ga[1:]):
            quad(gnd, d0[k0], d0[k1], d1[k1], d1[k0], 0)
        # left edge: fascia, LED band, kerb top, kerb inner
        chain0 = l0 + [d0[0]]
        chain1 = l1 + [d1[0]]
        mats = [side_mat, lm, lm, kerb_mat]
        cum = 0.0
        for k in range(4):
            c2 = cum + (chain0[k + 1] - chain0[k]).length
            quad(vis, chain0[k], chain0[k + 1], chain1[k + 1], chain1[k], mats[k], [uv_side(i, cum), uv_side(i, c2), uv_side(i + 1, c2), uv_side(i + 1, cum)])
            tgt = gnd if (flush_l and k >= 2) else wall
            quad(tgt, chain0[k], chain0[k + 1], chain1[k + 1], chain1[k], 0)
            cum = c2
        chain0 = [d0[-1]] + r0
        chain1 = [d1[-1]] + r1
        mats = [kerb_mat, lm, lm, side_mat]
        cum = 0.0
        for k in range(4):
            c2 = cum + (chain0[k + 1] - chain0[k]).length
            quad(vis, chain0[k], chain0[k + 1], chain1[k + 1], chain1[k], mats[k], [uv_side(i, cum), uv_side(i, c2), uv_side(i + 1, c2), uv_side(i + 1, cum)])
            tgt = gnd if (flush_r and k <= 1) else wall
            quad(tgt, chain0[k], chain0[k + 1], chain1[k + 1], chain1[k], 0)
            cum = c2
        if mode == "slab":
            quad(vis, r0[-1], l0[0], l1[0], r1[-1], STEEL)
            quad(wall, r0[-1], l0[0], l1[0], r1[-1], 0)

    def cap(i, flip):
        f = fr[i]
        left, deck, right = secs[i]
        al, ar = -w / 2 - kw_l, w / 2 + kw_r
        polys = [[left[0], pt(f, al, 0), pt(f, ar, 0), right[-1]],
                 [pt(f, al, 0), left[2], left[3], deck[0]],
                 [deck[-1], right[0], right[1], pt(f, ar, 0)]]
        for p in polys:
            if flip:
                p = list(reversed(p))
            base = polys[0][0]
            uv = [((q - base).dot(f.L) / TILE, (q - base).dot(Z if mode == "solid" else f.N) / TILE) for q in p]
            quad(vis, *p, side_mat, uv)
            quad(wall, *p, 0)

    if cap_start:
        cap(0, True)
    if cap_end:
        cap(n - 1, False)


def check_frames(name, fr, w, report):
    """Tessellation check on a deck: segment length, kink between segments and the curvature radius."""
    seg = kink = 0.0
    rmin = 1e9
    for i in range(len(fr) - 1):
        a, b = fr[i], fr[i + 1]
        d = max(((b.P + b.L * e) - (a.P + a.L * e)).length for e in (-w / 2, 0, w / 2))
        ang = a.N.angle(b.N)
        seg = max(seg, d)
        kink = max(kink, math.degrees(ang))
    for i in range(1, len(fr) - 1):
        a, b, c = fr[i - 1], fr[i], fr[i + 1]
        ang = a.N.angle(c.N)
        if ang > 1e-4:
            rmin = min(rmin, ((c.P - a.P).length) / ang)
    report.setdefault(name, {}).setdefault("decks", []).append(dict(frames=len(fr), max_segment_m=round(seg, 3), max_kink_deg=round(kink, 2), min_radius_m=round(min(rmin, 9999), 2)))


# ---------------------------------------------------------------- pieces

class Piece:
    def __init__(self, name):
        self.name = name
        self.vis, self.gnd, self.wall = MB(), MB(), MB()
        self.info = {}


def build_ramp(report):
    p = Piece("ramp")
    W, APRON, H, TH = 4.5, 4.0, 20.0, 0.45
    segs = [(50, 5.0), (40, 7.0), (30, 13.0), (40, 7.0)]
    plank, b = 7.5, 1.2

    def make(sc):
        k, total = arcs([("arc", t, r * sc) for t, r in segs] + [("line", plank * sc)], b * sc, APRON)
        return integrate(k, total, 0.28)

    sc = solve(lambda q: max(v[2] for v in make(q)) + LIFT - H, 0.8, 1.3)
    prof = lifted(make(sc))
    fr = frames_from_profile(prof)
    n = len(fr)
    hk = [0.2 * smooth((f.s - APRON) / 2.5) + 0.15 * smooth((f.P.z - 10.0) / 5.0) for f in fr]
    led = [LED_R if (fr[i].P.z + fr[i + 1].P.z) / 2 > H / 2 else LED_W for i in range(n - 1)]
    ribbon(p.vis, p.gnd, p.wall, fr, W, hk, hk, led, "slab", TH, cap_end=True)
    check_frames(p.name, fr, W, report)
    deep = max(f.P.y for f in fr)
    lip = fr[-1]
    yf = APRON

    # ribs across the back of the deck
    edge = W / 2 + 0.16
    ribs = [f for i, f in enumerate(fr) if f.s > APRON + 3.0 and i % 5 == 0]
    for f in ribs:
        T = f.L.cross(f.N) * -1
        obox(p.vis, f.P - f.N * (TH + 0.11), f.L * (edge + 0.05), T * 0.07, f.N * 0.11, STEEL)

    # tower: four box-truss columns behind the curve, tied by ring trusses and X bracing
    cx, a = 3.7, 0.9
    y1, y2 = deep + 1.6, deep + 4.3
    top = H + 1.45
    for x in (-cx, cx):
        for y in (y1, y2):
            truss(p.vis, (x, y, 0), (x, y, top), a, col=p.wall)
            box(p.vis, x - 0.6, y - 0.6, 0, x + 0.6, y + 0.6, 0.06, STEEL)
    levels = [top * k / 3 for k in (1, 2)]
    for z in levels:
        for y in (y1, y2):
            truss(p.vis, (-cx + a / 2, y, z), (cx - a / 2, y, z), 0.6)
        for x in (-cx, cx):
            truss(p.vis, (x, y1 + a / 2, z), (x, y2 - a / 2, z), 0.6)
    zs = [0.3] + levels + [top - 1.0]
    for za, zb in zip(zs[:-1], zs[1:]):
        for x in (-cx, cx):
            tube(p.vis, (x, y1, za), (x, y2, zb), 0.045, STEEL)
            tube(p.vis, (x, y2, za), (x, y1, zb), 0.045, STEEL)
        tube(p.vis, (-cx, y2, za), (cx, y2, zb), 0.045, STEEL)
        tube(p.vis, (cx, y2, za), (-cx, y2, zb), 0.045, STEEL)

    # gantry: two long trusses reaching forward over the lip, cross trusses, a red strip on the front one
    gz = top - a / 2
    gy0 = lip.P.y + 3.0
    for x in (-cx, cx):
        truss(p.vis, (x, gy0, gz), (x, y1 - a / 2, gz), a, col=p.wall)
        truss(p.vis, (x, y1 + a / 2, gz), (x, y2 - a / 2, gz), a)
        # raking brace from the tower up to the cantilever
        truss(p.vis, (x, y1 - a / 2, top * 0.6), (x, yf - 1.0, gz - a / 2), 0.55, col=p.wall)
    cross = [gy0 + a / 2, gy0 + a / 2 + (y1 - gy0) * 0.33, gy0 + a / 2 + (y1 - gy0) * 0.66, y1, y2]
    for y in cross:
        truss(p.vis, (-cx + a / 2, y, gz), (cx - a / 2, y, gz), a)
    box(p.wall, -cx, cross[0] - a / 2, gz - a / 2, cx, cross[0] + a / 2, gz + a / 2, 0)
    fy = cross[0] - a / 2 - 0.03
    box(p.vis, -cx - a / 2, fy - 0.05, gz - 0.09, cx + a / 2, fy, gz + 0.09, LED_R)
    for x in (-cx - a / 2 - 0.03, cx + a / 2 + 0.03):
        box(p.vis, x - 0.03, gy0, gz - 0.06, x + 0.03, y2, gz + 0.06, LED_R)
    # hangers from the gantry down to the plank, struts from the tower to the back of the curve
    for f in ribs:
        back = f.P - f.N * (TH + 0.11)
        if f.th > math.radians(128) and back.y > gy0:
            for e in (-edge, edge):
                q = back + f.L * e
                tube(p.vis, q, (q.x, q.y, gz - a / 2 + 0.05), 0.04, STEEL)
            tube(p.vis, (-cx, back.y, gz - a / 2 + 0.05), (cx, back.y, gz - a / 2 + 0.05), 0.045, STEEL)
        elif math.radians(38) < f.th <= math.radians(128):
            for e in (-1, 1):
                q = back + f.L * (e * edge)
                tube(p.vis, q, (e * (cx - a / 2 + 0.05), y1 - a / 2 + 0.05, q.z + (0.0 if f.th > math.radians(60) else 1.5)), 0.05, STEEL)
    # stage lights
    for x in (-2.4, -0.8, 0.8, 2.4):
        fixture(p.vis, (x, cross[0] - 0.1, gz - a / 2 - 0.45), (0, -0.55, -1), hang=0.5)
    for y in (cross[1], cross[2]):
        for x in (-cx, cx):
            fixture(p.vis, (x * 1.0, y + 0.8, gz - a / 2 - 0.4), (-x * 0.25, -0.2, -1), hang=0.45)
    for x in (-cx, cx):
        for z in levels:
            fixture(p.vis, (x, y1 - a / 2 - 0.3, z + 0.6), (-x * 0.35, -1, -0.25), size=0.3)
    # ground: red outline round the tower footprint, uplights along the approach and by the tower
    ox = cx + 1.3
    ground_led(p.vis, [(-ox, yf + 1.0), (-ox, y2 + 1.3), (ox, y2 + 1.3), (ox, yf + 1.0)])
    ground_led(p.vis, [(-ox, yf + 1.0), (-edge - 0.5, yf + 1.0)])
    ground_led(p.vis, [(ox, yf + 1.0), (edge + 0.5, yf + 1.0)])
    for y in (yf - 2.5, yf + 2.5, yf + 6.0, y2 + 2.1):
        for x in (-ox - 0.9, ox + 0.9):
            uplight(p.vis, x, y)
    for x in (-2.0, 0.0, 2.0):
        uplight(p.vis, x, y2 + 2.1)

    p.info = dict(deck_width=W, apron=APRON, foot_y=yf, deepest_y=round(deep, 2), lip_y=round(lip.P.y, 2), lip_z=round(lip.P.z, 2),
                  lip_heading_deg=round(math.degrees(lip.th), 1), arc_length=round(fr[-1].s - APRON, 2), scale=round(sc, 4),
                  overhang_past_foot=round(yf - lip.P.y, 2), depth_past_foot=round(deep - yf, 2))
    return p


def kicker_frames(turn, radius, line, height, b=1.2, reverse=False, yend=0.0, crest=None, table=0.0):
    """A kicker profile climbing to `height`: arc up, optional straight, optional crest arc back to level
    and a flat table. The straight (or, with no straight, the arc radius) is solved to hit the height."""
    def make(q):
        segs = [("arc", turn, radius if line is not None else q)]
        if line is not None:
            segs.append(("line", q))
        if crest:
            segs.append(("arc", -turn, crest))
            segs.append(("line", table))
        k, total = arcs(segs, b)
        return integrate(k, total - (0.0 if crest else b / 2), 0.3)
    f = lambda q: make(q)[-1][2] + LIFT - height
    q = solve(f, 0.05, 40.0) if line is not None else solve(f, 3.0, 200.0)
    prof = lifted(make(q))
    return frames_from_profile(prof, reverse=reverse, yend=yend), q


def lip_posts(p, y, x, h, aim):
    """A short truss post each side of a lip, with a light and a red cap."""
    for e in (-1, 1):
        truss(p.vis, (e * x, y, 0), (e * x, y, h), 0.5, rc=0.035, rd=0.022, col=p.wall)
        box(p.vis, e * x - 0.3, y - 0.3, h, e * x + 0.3, y + 0.3, h + 0.08, LED_R)
        fixture(p.vis, (e * (x - 0.45), y, h - 0.25), (-e * 0.5, aim, -0.8), size=0.28)
        tube(p.vis, (e * (x - 0.45), y, h - 0.25), (e * x, y, h - 0.25), 0.025, DARK)


def build_kicker(report):
    p = Piece("kicker")
    W = 6.0
    fr, r = kicker_frames(16.0, None, None, 1.0)
    n = len(fr)
    z = [0.0] * n
    led = [LED_R if i > n * 0.5 else LED_W for i in range(n - 1)]
    ribbon(p.vis, p.gnd, p.wall, fr, W, z, z, led, "solid", kw_l=0.12, kw_r=0.12, cap_end=True, flush_l=True, flush_r=True)
    check_frames(p.name, fr, W, report)
    end = fr[-1]
    lip_posts(p, end.P.y - 0.3, W / 2 + 0.75, 2.2, -1.0)
    ground_led(p.vis, [(-W / 2 - 0.12, end.P.y + 0.12), (W / 2 + 0.12, end.P.y + 0.12)])
    p.info = dict(deck_width=W, length=round(end.P.y, 2), lip_z=round(end.P.z, 3), exit_deg=round(math.degrees(end.th), 1), radius=round(r, 1))
    return p


def build_jump(report):
    p = Piece("jump")
    W, GAP = 6.0, 18.0
    fr, ln = kicker_frames(15.0, 20.0, 0.0, 2.2)
    n = len(fr)
    z = [0.0] * n
    led = [LED_R if i > n * 0.5 else LED_W for i in range(n - 1)]
    ribbon(p.vis, p.gnd, p.wall, fr, W, z, z, led, "solid", kw_l=0.12, kw_r=0.12, cap_end=True, flush_l=True, flush_r=True)
    check_frames(p.name, fr, W, report)
    lip = fr[-1]
    # landing: flat table at 2 m, crest, 12 degree slope, flush run-out. Built as a kicker driven backwards.
    probe, _ = kicker_frames(12.0, 20.0, 0.0, 2.0, crest=12.0, table=3.0)
    length = probe[-1].P.y
    y_table = lip.P.y + GAP
    fl, _ = kicker_frames(12.0, 20.0, 0.0, 2.0, crest=12.0, table=3.0, reverse=True, yend=y_table + length)
    m = len(fl)
    z = [0.0] * m
    led = [LED_R if i < m * 0.5 else LED_W for i in range(m - 1)]
    ribbon(p.vis, p.gnd, p.wall, fl, W, z, z, led, "solid", kw_l=0.12, kw_r=0.12, cap_start=True, flush_l=True, flush_r=True)
    check_frames(p.name, fl, W, report)
    lip_posts(p, lip.P.y - 0.3, W / 2 + 0.75, 3.6, -1.0)
    lip_posts(p, y_table + 0.3, W / 2 + 0.75, 3.6, 1.0)
    ground_led(p.vis, [(-W / 2 - 0.9, lip.P.y + 0.2), (-W / 2 - 0.9, y_table - 0.2)])
    ground_led(p.vis, [(W / 2 + 0.9, lip.P.y + 0.2), (W / 2 + 0.9, y_table - 0.2)])
    # red bar across the face of the landing so the target reads from the kicker
    box(p.vis, -W / 2 - 0.12, y_table - 0.05, fl[0].P.z - 0.22, W / 2 + 0.12, y_table, fl[0].P.z - 0.06, LED_R)
    for k in range(1, 4):
        for x in (-W / 2 - 1.6, W / 2 + 1.6):
            uplight(p.vis, x, lip.P.y + GAP * k / 4)
    p.info = dict(deck_width=W, kicker_length=round(lip.P.y, 2), lip_z=round(lip.P.z, 3), exit_deg=round(math.degrees(lip.th), 1),
                  gap=GAP, landing_start_y=round(y_table, 2), landing_table_z=round(fl[0].P.z, 3), landing_end_y=round(fl[-1].P.y, 2),
                  landing_slope_deg=round(max(-math.degrees(f.th) for f in fl), 1))
    return p


def build_loop(report):
    p = Piece("loop")
    W, RUN, RTOP, L1, OFF, TH = 5.0, 4.0, 7.5, 20.0, 6.5, 0.4
    kt = 1.0 / RTOP
    hold = (2 * math.pi - kt * L1) / kt
    loop_len = 2 * L1 + hold
    total = RUN * 2 + loop_len

    def k(s):
        u = s - RUN
        if u < 0 or u > loop_len:
            return 0.0
        return kt * min(1.0, u / L1, (loop_len - u) / L1)

    sa, sb, e = RUN + 10.0, RUN + loop_len - 10.0, 0.2

    def ease(t):
        t = max(0.0, min(1.0, t))
        m = 1.0 / (1.0 - e)
        if t < e:
            return m * t * t / (2 * e)
        if t > 1 - e:
            return 1.0 - m * (1 - t) ** 2 / (2 * e)
        return m * (t - e / 2)

    xfun = lambda s: OFF * ease((s - sa) / (sb - sa))
    prof = lifted(integrate(k, total, 0.3), True, True)
    fr = frames_from_profile(prof, xfun)
    n = len(fr)
    top = max(fr, key=lambda f: f.P.z)
    Hh, yc = top.P.z, top.P.y
    hk = [0.3 * smooth((f.s - RUN) / 3.0) * smooth((total - RUN - f.s) / 3.0) for f in fr]
    led = [LED_R if (fr[i].P.z + fr[i + 1].P.z) / 2 > Hh * 0.45 else LED_W for i in range(n - 1)]
    ribbon(p.vis, p.gnd, p.wall, fr, W, hk, hk, led, "slab", TH)
    check_frames(p.name, fr, W, report)
    # clearance where the two legs pass each other
    edge = W / 2 + 0.16
    clear = 1e9
    for i in range(0, n, 2):
        for j in range(i + 40, n, 2):
            a, bq = fr[i], fr[j]
            if abs(a.P.y - bq.P.y) < 0.6 and abs(a.P.z - bq.P.z) < 2.3:
                clear = min(clear, abs(a.P.x - bq.P.x) - 2 * edge)
    # ribs
    ribs = [f for i, f in enumerate(fr) if f.P.z > 1.2 and i % 6 == 0]
    for f in ribs:
        T = f.N.cross(f.L)
        obox(p.vis, f.P - f.N * (TH + 0.1), f.L * (edge + 0.05), T * 0.07, f.N * 0.1, STEEL)
    # four columns, a top frame, hangers over the crown and struts to the flanks
    a = 0.9
    xl, xr = -edge - 1.6, OFF + edge + 1.6
    ya, yb = yc - 5.0, yc + 5.0
    ht = Hh + TH + 1.6
    for x in (xl, xr):
        for y in (ya, yb):
            truss(p.vis, (x, y, 0), (x, y, ht), a, col=p.wall)
            box(p.vis, x - 0.6, y - 0.6, 0, x + 0.6, y + 0.6, 0.06, STEEL)
        truss(p.vis, (x, ya + a / 2, ht - a / 2), (x, yb - a / 2, ht - a / 2), a, col=p.wall)
        for za, zb in ((0.3, ht / 2), (ht / 2, ht - a)):
            tube(p.vis, (x, ya, za), (x, yb, zb), 0.045, STEEL)
            tube(p.vis, (x, yb, za), (x, ya, zb), 0.045, STEEL)
        truss(p.vis, (x, ya + a / 2, ht / 2), (x, yb - a / 2, ht / 2), 0.6)
    for y in (ya, yc, yb):
        truss(p.vis, (xl + a / 2, y, ht - a / 2), (xr - a / 2, y, ht - a / 2), a, col=p.wall)
    for y, sgn in ((ya, -1), (yb, 1)):
        box(p.vis, xl, y + sgn * (a / 2 + 0.03), ht - a / 2 - 0.09, xr, y + sgn * (a / 2 + 0.08), ht - a / 2 + 0.09, LED_R)
    for f in ribs:
        back = f.P - f.N * (TH + 0.1)
        if f.N.z < -0.8:
            for e2 in (-edge, edge):
                q = back + f.L * e2
                tube(p.vis, q, (q.x, q.y, ht - a + 0.05), 0.04, STEEL)
            tube(p.vis, (xl, back.y, ht - a + 0.05), (xr, back.y, ht - a + 0.05), 0.045, STEEL)
        elif abs(f.N.z) < 0.75 and 3.0 < f.P.z:
            y = ya if f.P.y < yc else yb
            sg = -1 if f.P.y < yc else 1
            tube(p.vis, back + f.L * -edge, (xl + a / 2 - 0.05, y - sg * (a / 2 - 0.05), back.z), 0.05, STEEL)
            tube(p.vis, back + f.L * edge, (xr - a / 2 + 0.05, y - sg * (a / 2 - 0.05), back.z), 0.05, STEEL)
    for x in (xl + 2.5, (xl + xr) / 2, xr - 2.5):
        fixture(p.vis, (x, ya - 0.2, ht - a - 0.45), (0, -0.5, -1), hang=0.5)
        fixture(p.vis, (x, yb + 0.2, ht - a - 0.45), (0, 0.5, -1), hang=0.5)
    ground_led(p.vis, [(xl - 1.0, ya - 1.0), (xl - 1.0, yb + 1.0)])
    ground_led(p.vis, [(xr + 1.0, ya - 1.0), (xr + 1.0, yb + 1.0)])
    for y in (ya - 3.0, yc, yb + 3.0):
        for x in (xl - 1.8, xr + 1.8):
            uplight(p.vis, x, y)
    p.info = dict(deck_width=W, top_z=round(Hh, 2), top_radius=RTOP, loop_centre_y=round(yc, 2), exit_x=OFF, exit_y=round(fr[-1].P.y, 2),
                  path_length=round(total, 2), y_min=round(min(f.P.y for f in fr), 2), y_max=round(max(f.P.y for f in fr), 2),
                  leg_clearance_m=round(clear, 2), max_side_slope_deg=round(math.degrees(math.atan(OFF / (sb - sa) / (1 - e))), 1))
    return p


def build_bank(report):
    p = Piece("bank")
    W, RC, BANK = 10.0, 22.0, math.radians(45.0)
    ri = RC - W / 2
    ro = RC + W / 2
    nseg = int(math.ceil(math.pi * ro / 0.5))
    C = Vector((-RC, 0, 0))
    fr = []
    blend = math.radians(58.0)
    for i in range(nseg + 1):
        al = math.pi * i / nseg
        phi = BANK * smooth(al / blend) * smooth((math.pi - al) / blend)
        r = Vector((math.cos(al), math.sin(al), 0))
        L = r * math.cos(phi) + Z * math.sin(phi)
        N = -r * math.sin(phi) + Z * math.cos(phi)
        s = RC * al
        lift = LIFT * smooth(s / 0.4) * smooth((RC * math.pi - s) / 0.4)
        P = C + r * ri + L * (W / 2) + Z * lift
        fr.append(Frame(P, L, N, s, phi))
    n = len(fr)
    total = RC * math.pi
    wall_h = [0.6 * smooth((f.s - 2.0) / 6.0) * smooth((total - 2.0 - f.s) / 6.0) for f in fr]
    zero = [0.0] * n
    led = [LED_R if total * 0.25 < fr[i].s < total * 0.75 else LED_W for i in range(n - 1)]
    ribbon(p.vis, p.gnd, p.wall, fr, W, zero, wall_h, led, "solid", kw_l=0.12, kw_r=0.25, nsub=10, flush_l=True, kerb_mat=CONCRETE)
    check_frames(p.name, fr, W, report)
    # truss props behind the outer wall carrying lights, a red line on the ground round the back
    top_z = max((f.P + f.L * (W / 2)).z for f in fr)
    for deg in (30, 60, 90, 120, 150):
        al = math.radians(deg)
        r = Vector((math.cos(al), math.sin(al), 0))
        f = fr[int(round(deg / 180 * nseg))]
        edge = f.P + f.L * (W / 2 + 0.25)
        base = C + r * (Vector((edge.x, edge.y, 0)) - C).length + r * 0.7
        h = edge.z + 3.5
        truss(p.vis, base, base + Z * h, 0.8, col=p.wall)
        tube(p.vis, base + Z * (edge.z - 0.3), edge - Z * 0.3, 0.04, STEEL)
        fixture(p.vis, base + Z * (h - 0.2) - r * 0.6, -r * 0.8 - Z, size=0.32)
        tube(p.vis, base + Z * (h - 0.2) - r * 0.6, base + Z * (h - 0.2), 0.025, DARK)
        box(p.vis, base.x - 0.34, base.y - 0.34, h, base.x + 0.34, base.y + 0.34, h + 0.08, LED_R)
    arc = []
    for i in range(0, 37):
        al = math.pi * i / 36
        f = fr[int(round(i / 36 * nseg))]
        rr = (C - Vector(((f.P + f.L * (W / 2 + 0.25)).x, (f.P + f.L * (W / 2 + 0.25)).y, 0))).length + 1.6
        arc.append(C + Vector((math.cos(al), math.sin(al), 0)) * rr)
    for a, b in zip(arc[:-1], arc[1:]):
        d = (b - a)
        obox(p.vis, (a + b) / 2 + Z * 0.02, d / 2, Z.cross(d).normalized() * 0.05, Z * 0.02, LED_R)
    xs = [(f.P + f.L * e).x for f in fr for e in (-W / 2, W / 2 + 0.25)]
    ys = [(f.P + f.L * e).y for f in fr for e in (-W / 2, W / 2 + 0.25)]
    p.info = dict(track_width=W, centre_radius=RC, max_bank_deg=45.0, outer_top_z=round(top_z, 2), exit_centre=[-2 * RC, 0.0],
                  deck_x=[round(min(xs), 2), round(max(xs), 2)], deck_y=[round(min(ys), 2), round(max(ys), 2)],
                  note="banks about the inner edge (radius 17 m, on the ground); the outer edge moves in to r = 17 + 10 cos(bank)")
    return p


# ---------------------------------------------------------------- objects, checks, export

def ground_mesh_check(ob):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    seen = set()
    comps = 0
    for v in bm.verts:
        if v.index in seen:
            continue
        comps += 1
        stack = [v]
        while stack:
            q = stack.pop()
            if q.index in seen:
                continue
            seen.add(q.index)
            stack.extend(e.other_vert(q) for e in q.link_edges)
    nonman = sum(1 for e in bm.edges if len(e.link_faces) > 2)
    # worst step across any shared edge: angle between neighbouring faces
    bmesh.ops.triangulate(bm, faces=bm.faces)
    worst, where = 0.0, None
    for e in bm.edges:
        if len(e.link_faces) == 2:
            a = math.degrees(e.calc_face_angle(0.0))
            if a > worst:
                worst, where = a, [round(c, 2) for c in (e.verts[0].co + e.verts[1].co) / 2]
    down = sum(1 for f in bm.faces if f.calc_area() < 1e-7)
    out = dict(components=comps, non_manifold_edges=nonman, max_fold_deg=round(worst, 2), max_fold_at=where, degenerate_tris=down)
    bm.free()
    return out


def bounds(ob):
    vs = [v.co for v in ob.data.vertices]
    return [[round(min(v[i] for v in vs), 2) for i in range(3)], [round(max(v[i] for v in vs), 2) for i in range(3)]]


def realise(p, mats, report):
    name = "playground_" + p.name
    coll = collection(name)
    vis = to_object(p.vis, name, mats, coll, 40.0)
    gnd = to_object(p.gnd, name + "_col_ground", [mats[CONCRETE]], coll, 180.0)
    wall = to_object(p.wall, name + "_col_wall", [mats[DARK]], coll, 180.0)
    for o in (gnd, wall):
        o.display_type = "WIRE"
        o.hide_render = True
    r = report.setdefault(p.name, {})
    r.update(info=p.info, tris_visual=tri_count(vis), tris_col_ground=tri_count(gnd), tris_col_wall=tri_count(wall),
             bounds_min=bounds(vis)[0], bounds_max=bounds(vis)[1], ground_mesh=ground_mesh_check(gnd))
    return [vis, gnd, wall]


LAYOUT = dict(ramp=(0, 0), jump=(30, 0), kicker=(50, 0), loop=(70, 0), bank=(140, 0))


def stage():
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.render.resolution_x, sc.render.resolution_y = 1400, 1000
    sc.render.image_settings.file_format = "JPEG"
    try:
        sc.eevee.taa_render_samples = 24
        sc.eevee.use_raytracing = True
    except Exception:
        pass
    w = bpy.data.worlds.new("pg_world")
    sc.world = w
    w.use_nodes = True
    bg = next(nd for nd in w.node_tree.nodes if nd.type == "BACKGROUND")
    coll = collection("pg_stage")
    gm = bpy.data.materials.new("pg_stage_asphalt")
    gm.use_nodes = True
    b = next(nd for nd in gm.node_tree.nodes if nd.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (0.035, 0.035, 0.04, 1)
    b.inputs["Roughness"].default_value = 0.8
    me = bpy.data.meshes.new("pg_stage_ground")
    me.from_pydata([(-400, -400, 0), (400, -400, 0), (400, 400, 0), (-400, 400, 0)], [], [(0, 1, 2, 3)])
    me.materials.append(gm)
    coll.objects.link(bpy.data.objects.new("pg_stage_ground", me))
    cm = bpy.data.materials.new("pg_stage_car")
    cm.use_nodes = True
    b = next(nd for nd in cm.node_tree.nodes if nd.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (0.8, 0.8, 0.82, 1)
    mb = MB()
    box(mb, -0.95, -4.57, 0.1, 0.95, 0, 1.32, 0)
    car = to_object(mb, "pg_stage_car", [cm], coll)
    sun = bpy.data.lights.new("pg_sun", "SUN")
    so = bpy.data.objects.new("pg_sun", sun)
    so.rotation_euler = (math.radians(55), 0, math.radians(-35))
    coll.objects.link(so)
    cam = bpy.data.cameras.new("pg_cam")
    co = bpy.data.objects.new("pg_cam", cam)
    coll.objects.link(co)
    sc.camera = co
    return bg, sun, car, co


def shoot(cam, name, pos, target, lens=35.0, ortho=None):
    cam.data.type = "ORTHO" if ortho else "PERSP"
    if ortho:
        cam.data.ortho_scale = ortho
    envlib.look_at(cam, pos, target, lens)
    bpy.context.scene.render.filepath = os.path.join(RENDERS, name + ".jpg")
    bpy.ops.render.render(write_still=True)


def render_all(objs, report):
    os.makedirs(RENDERS, exist_ok=True)
    bg, sun, car, cam = stage()

    def light(night):
        bg.inputs["Color"].default_value = (0.004, 0.005, 0.008, 1) if night else (0.45, 0.6, 0.85, 1)
        bg.inputs["Strength"].default_value = 1.0
        sun.energy = 0.05 if night else 4.0

    for name, obs in objs.items():
        for n2, o2 in objs.items():
            o2[0].hide_render = n2 != name
        mn, mx = report[name]["bounds_min"], report[name]["bounds_max"]
        c = Vector(((mn[0] + mx[0]) / 2, (mn[1] + mx[1]) / 2, (mn[2] + mx[2]) / 2))
        size = max(mx[0] - mn[0], (mx[1] - mn[1]) * 0.6, (mx[2] - mn[2]) * 1.2)
        car.location = (0, -2.0, 0)
        light(False)
        shoot(cam, name + "_side", (c.x + 200, c.y, c.z), c, ortho=max(mx[1] - mn[1] + 12, (mx[2] - mn[2] + 4) * 1.4))
        shoot(cam, name + "_front", (c.x - size * 0.55, mn[1] - size * 0.9, size * 0.35 + 2), (c.x, c.y, c.z * 0.8), 32)
        shoot(cam, name + "_back", (c.x + size * 0.9, mx[1] + size * 0.7, size * 0.5 + 3), (c.x, c.y, c.z * 0.8), 32)
        light(True)
        shoot(cam, name + "_night", (c.x - size * 0.55, mn[1] - size * 0.9, size * 0.35 + 2), (c.x, c.y, c.z * 0.8), 32)
        if name == "ramp":
            shoot(cam, "ramp_night_side", (c.x + 200, c.y - 6, c.z), (c.x, c.y - 6, c.z), ortho=42)
            light(False)
            shoot(cam, "ramp_driver", (0.6, -9, 1.6), (0, 6, 9), 24)
            shoot(cam, "ramp_under", (-7, 3.0, 1.5), (0, 0, 19), 22)
            shoot(cam, "ramp_toe", (-5.5, 1.0, 1.4), (0, 6.5, 1.0), 35)
    for o in list(bpy.data.collections["pg_stage"].objects):
        bpy.data.objects.remove(o)
    bpy.data.collections.remove(bpy.data.collections["pg_stage"])
    bpy.context.scene.world = None


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    envlib.reset_scene()
    gen_textures()
    mats = make_materials()
    report = {}
    objs = {}
    for build in (build_ramp, build_jump, build_kicker, build_loop, build_bank):
        p = build(report)
        objs[p.name] = realise(p, mats, report)
    os.makedirs(os.path.join(envlib.OUT, "textures"), exist_ok=True)
    for name, obs in objs.items():
        export_glb("playground_" + name, obs)
        report[name]["glb_kb"] = round(os.path.getsize(os.path.join(envlib.OUT, "playground_" + name + ".glb")) / 1024)
    os.makedirs(RENDERS, exist_ok=True)
    with open(os.path.join(RENDERS, "stats.json"), "w") as f:
        json.dump(report, f, indent=1)
    print("PLAYGROUND " + json.dumps(report, indent=1))
    if "render" in argv:
        render_all(objs, report)
    for name, obs in objs.items():
        for o in obs:
            o.location = (LAYOUT[name][0], LAYOUT[name][1], 0)
            o.hide_render = False
        for o in obs[1:]:
            o.hide_set(True)
            o.hide_render = True
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(envlib.ENV, "playground.blend"), relative_remap=True)


main()
