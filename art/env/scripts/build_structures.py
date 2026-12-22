"""Bridge and tunnel kit for drawn tracks (game/scripts/world/track_structures.gd).

    python art/env/scripts/texgen_structures.py
    blender -b --factory-startup -P art/env/scripts/build_structures.py

Every piece is a 2 m module that TrackStructures tiles along a run and bends between the
joint frames at its two ends (RunBend), so one kit fits any span, skew, bank and crest
with closed joints. Blender axes: X along the run, front face
on Y = 0 with the body behind it (+Y), Z up. Tunnel linings and portals instead have X
across the lower road and their origin on the crown of the roof.
"""
import os
import sys
import math
import random

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib
import envlib
importlib.reload(envlib)
from envlib import MB, Family, material
from atlas_layout import R

L = 2.0
DEEP = 12.0
DECK_HALF = 8.9
TUNNEL_HALF = 9.9
ARCH_HALF = 9.9
ARCH_RISE = 2.6
VAULT_RISE = 2.2
HEAD = 3.0
CONC, STONE, BRICK, ATLAS, PRECAST, EMIT, IN_CONC, IN_BRICK, IN_ATLAS = range(9)
FINISH = {"concrete": ("st_concrete", CONC), "stone": ("st_stone", STONE), "brick": ("st_brick", BRICK)}


def tq(mb, pts, reg, mat, uvs=None, off=(0.0, 0.0)):
    """A quad or polygon on a texture that tiles both ways, mapped in metres."""
    r = R[reg]
    if uvs is None:
        a, b, c = pts[0], pts[1], pts[2]
        e1 = [b[i] - a[i] for i in range(3)]
        e2 = [c[i] - a[i] for i in range(3)]
        n = (e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0])
        ln = math.sqrt(sum(k * k for k in n)) or 1.0
        n = [k / ln for k in n]
        if abs(n[2]) > 0.7:
            uvs = [(p[0], p[1]) for p in pts]
        elif abs(n[1]) >= abs(n[0]):
            uvs = [(p[0], p[2]) for p in pts]
        else:
            uvs = [(p[1], p[2]) for p in pts]
    mb.face(list(pts), [((u + off[0]) / r.u_m, (v + off[1]) / r.v_m) for u, v in uvs], mat)


def tbox(mb, x0, y0, z0, x1, y1, z1, reg, mat, skip="", off=(0.0, 0.0)):
    if "y-" not in skip:
        tq(mb, [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], reg, mat, off=off)
    if "y+" not in skip:
        tq(mb, [(x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)], reg, mat, off=off)
    if "x+" not in skip:
        tq(mb, [(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], reg, mat, off=off)
    if "x-" not in skip:
        tq(mb, [(x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)], reg, mat, off=off)
    if "z+" not in skip:
        tq(mb, [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], reg, mat, off=off)
    if "z-" not in skip:
        tq(mb, [(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)], reg, mat, off=off)


def pbox(mb, x0, y0, z0, x1, y1, z1, skip="", uoff=0.0):
    """Precast concrete from the barrier atlas, so parapets match the trackside barriers."""
    mb.box(x0, y0, z0, x1, y1, z1, "concrete", skip=skip, mat=PRECAST, vr=(z0 - 0.05, z0 + 1.0) if z1 - z0 < 1.0 else (z0, z1), uoff=uoff)


def abox(mb, x0, y0, z0, x1, y1, z1, reg, skip="", uoff=0.0):
    mb.box(x0, y0, z0, x1, y1, z1, reg, skip=skip, mat=ATLAS, uoff=uoff)


def levels(lod):
    return [[0.0, -0.5, -1.5, -3.0, -5.0, -8.0, -DEEP], [0.0, -1.5, -5.0, -DEEP], [0.0, -DEEP]][lod]


def wall(finish):
    reg, mat = FINISH[finish]

    def build(lod):
        mb = MB()
        zs = levels(lod)
        for a, b in zip(zs[:-1], zs[1:]):
            tq(mb, [(0, 0, b), (L, 0, b), (L, 0, a), (0, 0, a)], reg, mat)
        tq(mb, [(0, 0, 0), (L, 0, 0), (L, 0.6, 0), (0, 0.6, 0)], reg, mat)
        tq(mb, [(L, 0.6, -4.0), (0, 0.6, -4.0), (0, 0.6, 0), (L, 0.6, 0)], reg, mat)
        if lod < 2:
            tq(mb, [(L, 0, -DEEP), (L, 0.6, -DEEP), (L, 0.6, 0), (L, 0, 0)], reg, mat)
            tq(mb, [(0, 0.6, -DEEP), (0, 0, -DEEP), (0, 0, 0), (0, 0.6, 0)], reg, mat)
        return mb
    return build


def coping(lod):
    mb = MB()
    pbox(mb, 0.0, -0.07, 0.0, L, 0.67, 0.18, skip="z-" if lod else "")
    return mb


def pilaster(finish):
    reg, mat = FINISH[finish]

    def build(lod):
        mb = MB()
        zs = [z + 0.25 if z == 0.0 else z for z in levels(lod)]
        for a, b in zip(zs[:-1], zs[1:]):
            tbox(mb, -0.45, -0.18, b, 0.45, 0.72, a, reg, mat, skip="z+z-" + ("y+" if b < -4 else ""))
        pbox(mb, -0.53, -0.26, 0.25, 0.53, 0.8, 0.43)
        if lod < 2:
            mb.face([(-0.53, -0.26, 0.43), (0.53, -0.26, 0.43), (0.0, 0.27, 0.6)], [R["concrete_top"].uv(0.1, 0.1), R["concrete_top"].uv(0.4, 0.1), R["concrete_top"].uv(0.25, 0.9)], PRECAST)
            mb.face([(0.53, -0.26, 0.43), (0.53, 0.8, 0.43), (0.0, 0.27, 0.6)], [R["concrete_top"].uv(0.1, 0.1), R["concrete_top"].uv(0.4, 0.1), R["concrete_top"].uv(0.25, 0.9)], PRECAST)
            mb.face([(0.53, 0.8, 0.43), (-0.53, 0.8, 0.43), (0.0, 0.27, 0.6)], [R["concrete_top"].uv(0.1, 0.1), R["concrete_top"].uv(0.4, 0.1), R["concrete_top"].uv(0.25, 0.9)], PRECAST)
            mb.face([(-0.53, 0.8, 0.43), (-0.53, -0.26, 0.43), (0.0, 0.27, 0.6)], [R["concrete_top"].uv(0.1, 0.1), R["concrete_top"].uv(0.4, 0.1), R["concrete_top"].uv(0.25, 0.9)], PRECAST)
        return mb
    return build


def deck_slab(lod):
    """The slab under the upper road with an edge beam each side; the road mesh covers the middle.

    The road mesh is 6.5 m wide each side, not 7.5: TrackStructures.deck_mesh moves the
    footway's inner edge (KIT_FOOTWAY_EDGE) in under the road. Change both together."""
    mb = MB()
    for sd in (-1, 1):
        y0, y1 = sorted((sd * 7.5, sd * DECK_HALF))
        mb.box(0, y0, -0.3, L, y1, -0.02, "concrete_top", skip="x-x+z-y-y+", mat=PRECAST, vtop=(0.1, 0.9))
        ya, yb = sorted((sd * (DECK_HALF - 0.4), sd * DECK_HALF))
        pbox(mb, 0, ya, -0.8, L, yb, -0.02, skip="x-x+z+" + ("y+" if sd < 0 else "y-") * 0, uoff=1.3 * sd)
    tq(mb, [(0, DECK_HALF - 0.4, -0.3), (L, DECK_HALF - 0.4, -0.3), (L, -DECK_HALF + 0.4, -0.3), (0, -DECK_HALF + 0.4, -0.3)], "st_concrete", CONC)
    return mb


GIRDER = [(-0.3, -1.3), (-0.3, -1.12), (-0.09, -0.98), (-0.09, -0.5), (-0.24, -0.4), (-0.24, -0.3)]


def girder(lod):
    mb = MB()
    prof = GIRDER if lod < 2 else [GIRDER[0], GIRDER[1], GIRDER[4], GIRDER[5]]
    left = [(y, z) for y, z in prof]
    right = [(-y, z) for y, z in reversed(prof)]
    mb.extrude(left, [0, L], "concrete", 0.05, 0.95, mat=PRECAST)
    mb.extrude(right, [0, L], "concrete", 0.95, 0.05, mat=PRECAST, uoff=1.7)
    mb.face([(0, 0.3, -1.3), (L, 0.3, -1.3), (L, -0.3, -1.3), (0, -0.3, -1.3)], [R["concrete_top"].uv(0, 0.1), R["concrete_top"].uv(L, 0.1), R["concrete_top"].uv(L, 0.9), R["concrete_top"].uv(0, 0.9)], PRECAST)
    return mb


def plinth(lod):
    mb = MB()
    pbox(mb, -0.35, 0.05, 0.0, 0.35, 0.75, 1.0, skip="z-")
    return mb


def flyover_pier(lod):
    """Hammerhead pier. X spans the road, Z = 0 is the deck centreline."""
    mb = MB()

    def join(a, b, off=(0, 0), across=False):
        for i in range(len(a)):
            pts = [a[i-1], a[i], b[i], b[i-1]]
            uv = None
            if across:
                # Keep each form panel aligned as the soffit changes pitch.
                dy, dz = (abs(a[i][j] - a[i-1][j]) for j in (1, 2))
                v = 1 if dy >= dz or math.isclose(dy, dz) else 2
                uv = [(p[0], p[v]) for p in pts]
            tq(mb, pts, "st_concrete", CONC, uvs=uv, off=off)

    # Cast shaft with broad chamfers and recessed panels on all four faces.
    # The bottom is buried at any supported height. Offset the formwork at
    # each pour so the same tie holes don't repeat all the way up the shaft.
    def shaft(z, inset=0):
        x, y = 2 - inset, 1.2 - inset
        front = [(-x+0.32, -y)]
        end = [(x, -y+0.32)]
        if lod < 2:
            front += [(-1.02, -y), (-0.9, -y+0.15), (0.9, -y+0.15), (1.02, -y)]
            end += [(x, -0.49), (x-0.1, -0.4), (x-0.1, 0.4), (x, 0.49)]
        half = front + [(x-0.32, -y)] + end + [(x, y-0.32)]
        return [(s*u, s*v, z) for s in (1, -1) for u, v in half]

    a = shaft(-36)
    if lod == 0:
        for i, z in enumerate((-16.5, -12.5, -8.5)):
            b = shaft(z-0.035)
            seam = shaft(z, 0.025)
            join(a, b, (i, 0))
            join(b, seam)
            a = shaft(z+0.035)
            join(seam, a)
    join(a, shaft(-4.36))  # Lap the shaft into the bevel at the underside.

    # A variable-depth crosshead, cast with a chamfer along the soffit
    # and a projecting drip lip. Keep the bearing seats level at the tips.
    profile = [(2, -4.4), (2.22, -4.14), (2.65, -3.91), (3.4, -3.67),
               (5.6, -3.12), (7.35, -2.77), (8.22, -2.67), (8.9, -2.67), (9.06, -2.52)]
    if lod == 1:
        profile = [profile[i] for i in (0, 2, 4, 6, 8)]
    elif lod == 2:
        profile = [profile[i] for i in (0, 2, 6, 8)]

    def crosshead(x, z):
        half = [(1.42, -1.64)]
        if lod < 2:
            half += [(1.42, -1.82), (1.31, -1.82), (1.36, -1.97)]
        half += [(1.36, z+0.16), (1.2, z)]
        # Counterclockwise looking down the span from +X.
        return [(x, s*y, h) for s in (-1, 1) for y, h in (half if s == -1 else reversed(half))]

    span = [(-x, z) for x, z in reversed(profile)] + profile
    rings = [crosshead(x, z) for x, z in span]
    for a, b in zip(rings, rings[1:]):
        join(a, b, (0.5, 0.25), across=True)
    tq(mb, rings[0][::-1], "st_concrete", CONC)
    tq(mb, rings[-1], "st_concrete", CONC)

    # Bearing plinth, base plate, pad and sole plate under each plate girder.
    for x in (-8.62, 8.62):
        tbox(mb, x-0.38, -0.75, -1.64, x+0.38, 0.75, -1.46, "st_concrete", CONC, skip="z-")
        if lod == 0:
            abox(mb, x-0.35, -0.68, -1.46, x+0.35, 0.68, -1.41, "st_steel_plain", skip="z-")
            abox(mb, x-0.27, -0.45, -1.41, x+0.27, 0.45, -1.28, "st_steel_plain", skip="z-z+")
            abox(mb, x-0.34, -0.52, -1.28, x+0.34, 0.52, -1.23, "st_steel_plain")
            for dx in (-0.25, 0.25):
                for y in (-0.57, 0.57):
                    mb.tube((x+dx, y, -1.41), (x+dx, y, -1.345), 0.055, 0.055,
                            6, "st_steel_plain", cap1=True, mat=ATLAS)
        else:
            abox(mb, x-0.32, -0.52, -1.46, x+0.32, 0.52, -1.23, "st_steel_plain", skip="z-")
    return mb


def flyover_footing(lod):
    """Level pile cap. The deep skirt is buried on the downhill side too."""
    mb = MB()

    def ring(x, y, z):
        half = [(-x+0.38, -y), (x-0.38, -y), (x, -y+0.38), (x, y-0.38)]
        return [(s*u, s*v, z) for s in (1, -1) for u, v in half]

    bottom = ring(2.75, 1.96, -6)
    rings = [bottom]
    if lod < 2:
        rings.append(ring(2.75, 1.96, -0.23))
    rings.append(ring(2.53, 1.74, 0))
    for a, b in zip(rings, rings[1:]):
        for i in range(8):
            tq(mb, [a[i-1], a[i], b[i], b[i-1]], "st_concrete", CONC)
    tq(mb, rings[-1], "st_concrete", CONC)
    return mb


PARAPET = [(0.0, 0.0), (0.0, 0.07), (0.1, 0.3), (0.14, 0.86), (0.17, 0.9)]


def parapet_concrete(lod):
    """A vehicle parapet: barrier-profile inner face, flat outer face, a two-rail steel top."""
    mb = MB()
    prof = PARAPET if lod < 2 else [PARAPET[0], PARAPET[2], PARAPET[4]]
    mb.extrude(prof, [0, L], "concrete", 0.0, 0.92, mat=PRECAST)
    mb.extrude([(0.17, 0.9), (0.45, 0.9)], [0, L], "concrete_top", 0.1, 0.9, mat=PRECAST)
    mb.extrude([(0.45, 0.9), (0.45, -0.1)], [0, L], "concrete", 1.0, 0.0, mat=PRECAST, uoff=2.1)
    if lod < 2:
        n = 6 if lod == 0 else 4
        for xc in (0.5, 1.5):
            mb.box(xc - 0.035, 0.27, 0.9, xc + 0.035, 0.35, 1.3, "steel_post", skip="z-", mat=PRECAST, vr=(0.5, 1.4), uoff=xc)
            if lod == 0:
                mb.box(xc - 0.09, 0.22, 0.9, xc + 0.09, 0.4, 0.915, "steel_post", skip="z-", mat=PRECAST, vr=(0.8, 1.0), uoff=xc)
        for z in (1.1, 1.3):
            mb.tube((0, 0.31, z), (L, 0.31, z), 0.04, 0.04, n, "steel_post", 0.3, 0.7, along_u=True, mat=PRECAST)
    else:
        mb.box(0, 0.29, 1.07, L, 0.33, 1.33, "steel_post", skip="x-x+z-", mat=PRECAST, vr=(1.0, 1.4))
    return mb


def parapet_masonry(finish):
    reg, mat = FINISH[finish]

    def build(lod):
        mb = MB()
        tbox(mb, 0, 0.0, -0.1, L, 0.45, 0.88, reg, mat, skip="x-x+z-z+")
        pbox(mb, 0, -0.06, 0.88, L, 0.51, 1.04, skip="x-x+" + ("z-" if lod else ""))
        return mb
    return build


def plate_girder(lod):
    """Half-through riveted plate girder: it rises above the road as the parapet."""
    mb = MB()
    z0, z1 = -1.25, 1.25
    t = 0.03
    yc = 0.225
    r = R["st_steel"]
    for y, flip in ((yc - t / 2, False), (yc + t / 2, True)):
        pts = [(0, y, z0), (L, y, z0), (L, y, z1), (0, y, z1)]
        uvs = [r.uv(0, 0), r.uv(L, 0), r.uv(L, 1), r.uv(0, 1)]
        if flip:
            pts.reverse()
            uvs.reverse()
        mb.face(pts, uvs, ATLAS)
    for z in (z0, z1 - 0.045):
        abox(mb, 0, 0.0, z, L, 0.45, z + 0.045, "st_steel_plain", skip="x-x+")
    if lod < 2:
        for x in ((0.0, 1.0) if lod == 0 else (0.0,)):
            for ya, yb in ((0.04, yc - t / 2), (yc + t / 2, 0.41)):
                abox(mb, x - 0.012 if x else 0.0, ya, z0 + 0.045, x + 0.012, yb, z1 - 0.045, "st_steel_plain", skip="z+z-", uoff=x)
            if lod == 0:
                for ya, yb in ((yc - t / 2 - 0.012, yc - t / 2), (yc + t / 2, yc + t / 2 + 0.012)):
                    abox(mb, max(x - 0.07, 0.0), ya, z0 + 0.045, x + 0.07, yb, z1 - 0.045, "st_steel_plain", skip="z+z-", uoff=x + 0.3)
    return mb


def steel_deck(lod):
    """Cross girder, stringers and deck plate between the two plate girders."""
    mb = MB()
    w = DECK_HALF - 0.25
    r = R["st_steel_plain"]
    mb.face([(0, w, -0.3), (L, w, -0.3), (L, -w, -0.3), (0, -w, -0.3)], [r.uv(0, 0.1), r.uv(L, 0.1), r.uv(L, 0.3), r.uv(0, 0.3)], ATLAS)
    for sd in (-1, 1):
        y0, y1 = sorted((sd * 7.5, sd * (DECK_HALF - 0.4)))
        mb.box(0, y0, -0.3, L, y1, -0.02, "concrete_top", skip="x-x+z-y-y+", mat=PRECAST, vtop=(0.1, 0.9))
    xb = 1.0
    abox(mb, xb - 0.15, -w, -1.2, xb + 0.15, w, -1.16, "st_steel_plain", skip="y-y+")
    for sgn in (-1, 1):
        x = xb + sgn * 0.012
        pts = [(x, -w, -1.16), (x, w, -1.16), (x, w, -0.3), (x, -w, -0.3)]
        rr = R["st_steel"]
        uvs = [rr.uv(0, 0), rr.uv(2 * w, 0), rr.uv(2 * w, 1), rr.uv(0, 1)]
        if sgn < 0:
            pts.reverse()
            uvs.reverse()
        mb.face(pts, uvs, ATLAS)
    if lod < 2:
        for y in (-6.0, -3.0, 0.0, 3.0, 6.0):
            abox(mb, 0, y - 0.1, -0.68, L, y + 0.1, -0.65, "st_steel_plain", skip="x-x+")
            abox(mb, 0, y - 0.012, -0.65, L, y + 0.012, -0.3, "st_steel_plain", skip="x-x+z+z-", uoff=y)
    return mb


def arch_z(x, half=ARCH_HALF, rise=ARCH_RISE):
    r = (half * half + rise * rise) / (2 * rise)
    return math.sqrt(max(r * r - x * x, 0.0)) - r


def vault_z(x):
    t = min(abs(x) / TUNNEL_HALF, 1.0)
    return -VAULT_RISE * (1.0 - math.sqrt(max(1.0 - t * t, 0.0)))


def arch_vault(lod):
    """Soffit of the concrete arch bridge: X across the lower road, 2 m along it (Y)."""
    mb = MB()
    n = [20, 10, 6][lod]
    xs = [-ARCH_HALF + 2 * ARCH_HALF * i / n for i in range(n + 1)]
    s = 0.0
    for a, b in zip(xs[:-1], xs[1:]):
        za, zb = arch_z(a), arch_z(b)
        d = math.hypot(b - a, zb - za)
        tq(mb, [(a, 0, za), (a, L, za), (b, L, zb), (b, 0, zb)], "st_concrete", CONC, uvs=[(0, s), (L, s), (L, s + d), (0, s + d)])
        s += d
    return mb


def arch_face(lod):
    """Fascia of the arch bridge: the arch ring standing proud of a recessed spandrel."""
    mb = MB()
    n = [20, 10, 6][lod]
    top = 1.0
    xs = [-ARCH_HALF + 2 * ARCH_HALF * i / n for i in range(n + 1)]
    ring = 0.75
    rp = R["concrete"]
    for a, b in zip(xs[:-1], xs[1:]):
        za, zb = arch_z(a), arch_z(b)
        ua, ub = a + ARCH_HALF, b + ARCH_HALF
        mb.face([(a, -0.14, za), (b, -0.14, zb), (b, -0.14, zb + ring), (a, -0.14, za + ring)], [rp.uv(ua, 0.05), rp.uv(ub, 0.05), rp.uv(ub, 0.8), rp.uv(ua, 0.8)], PRECAST)
        mb.face([(a, -0.14, za + ring), (b, -0.14, zb + ring), (b, 0.0, zb + ring), (a, 0.0, za + ring)], [rp.uv(ua, 0.8), rp.uv(ub, 0.8), rp.uv(ub, 0.95), rp.uv(ua, 0.95)], PRECAST)
        mb.face([(a, 0.5, za), (b, 0.5, zb), (b, -0.14, zb), (a, -0.14, za)], [rp.uv(ua, 0.0), rp.uv(ub, 0.0), rp.uv(ub, 0.6), rp.uv(ua, 0.6)], PRECAST)
        if min(za, zb) + ring < top:
            tq(mb, [(a, 0.0, min(za + ring, top)), (b, 0.0, min(zb + ring, top)), (b, 0.0, top), (a, 0.0, top)], "st_concrete", CONC)
    pbox(mb, -ARCH_HALF, -0.14, top - 0.02, ARCH_HALF, 0.5, top + 0.22, skip="x-x+")
    return mb


def lamp(mb, x, y0, y1, z, lod, wide=0.16):
    """A linear luminaire under the roof: housing and a lit lens (emissive atlas)."""
    r = R["white_led"]
    lens = [(x - wide / 2, y0, z), (x - wide / 2, y1, z), (x + wide / 2, y1, z), (x + wide / 2, y0, z)]
    mb.face(lens, [r.uv(0.2, 0.2), r.uv(0.8, 0.2), r.uv(0.8, 0.8), r.uv(0.2, 0.8)], EMIT)
    if lod < 2:
        abox(mb, x - wide / 2 - 0.03, y0 - 0.03, z, x + wide / 2 + 0.03, y1 + 0.03, z + 0.1, "st_steel_plain", skip="z-z+")


def lining(kind):
    """One 2 m ring of tunnel lining. Origin on the crown; the walls run 8 m down into the ground.
    It uses the `_in` materials, which the circuit's floodlights do not reach."""
    def build(lod):
        mb = MB()
        H = TUNNEL_HALF
        if kind == "box":
            rc = R["st_ceiling"]
            mb.face([(-H, 0, 0), (-H, L, 0), (H, L, 0), (H, 0, 0)], [rc.uv(0, 0), rc.uv(0, 1), rc.uv(2 * H, 1), rc.uv(2 * H, 0)], IN_ATLAS)
            if lod < 2:
                tbox(mb, -H, 0.0, -0.4, H, 0.35, 0.0, "st_concrete", IN_CONC, skip="x-x+z+", off=(0.0, 1.0))
            rw = R["st_tile_wall"]
            for sd in (-1, 1):
                x = sd * H
                for za, zb in ((-8.0, -4.2), (-4.2, 0.0)) if lod < 2 else ((-8.0, 0.0),):
                    pts = [(x, 0, za), (x, L, za), (x, L, zb), (x, 0, zb)]
                    uvs = [rw.uv(0, (za + 5.4) / 5.6), rw.uv(L, (za + 5.4) / 5.6), rw.uv(L, (zb + 5.4) / 5.6), rw.uv(0, (zb + 5.4) / 5.6)]
                    if sd > 0:
                        pts.reverse()
                        uvs.reverse()
                    mb.face(pts, uvs, IN_ATLAS)
                if lod < 2:
                    abox(mb, sd * 8.1 - 0.15, 0, -0.42, sd * 8.1 + 0.15, L, -0.36, "st_steel_plain", skip="x-x+y-y+")
            for x in (-4.4, 4.4):
                lamp(mb, x, 0.45, 1.75, -0.12 if lod < 2 else -0.02, lod, 0.22)
            return mb
        reg, mat = ("st_brick", IN_BRICK) if kind == "brick" else ("st_concrete", IN_CONC)
        n = [24, 12, 6][lod]
        pts = [(-H, -8.0), (-H, -VAULT_RISE - 1.4), (-H, -VAULT_RISE)]
        for i in range(1, n):
            a = math.pi * i / n
            x = -H * math.cos(a)
            pts.append((x, vault_z(x)))
        pts += [(H, -VAULT_RISE), (H, -VAULT_RISE - 1.4), (H, -8.0)]
        s = 0.0
        for a, b in zip(pts[:-1], pts[1:]):
            d = math.hypot(b[0] - a[0], b[1] - a[1])
            tq(mb, [(a[0], 0, a[1]), (a[0], L, a[1]), (b[0], L, b[1]), (b[0], 0, b[1])], reg, mat, uvs=[(0, s), (L, s), (L, s + d), (0, s + d)])
            s += d
        if lod < 2:
            for sd in (-1, 1):
                x0, x1 = sorted((sd * H, sd * (H - 0.1)))
                tbox(mb, x0, 0, -VAULT_RISE - 0.28, x1, L, -VAULT_RISE, "st_concrete", IN_CONC, skip="y-y+" + ("x-" if sd < 0 else "x+"))
            if kind == "precast":
                rib = [(x, z) for x, z in pts[1:-1]]
                for a, b in zip(rib[:-1], rib[1:]):
                    pa, pb = (a[0] * 0.988, a[1] - 0.1), (b[0] * 0.988, b[1] - 0.1)
                    tq(mb, [(pa[0], 0.0, pa[1]), (pa[0], 0.3, pa[1]), (pb[0], 0.3, pb[1]), (pb[0], 0.0, pb[1])], "st_concrete", IN_CONC, off=(1.3, 0.4))
                    tq(mb, [(pa[0], 0.3, pa[1]), (a[0], 0.3, a[1]), (b[0], 0.3, b[1]), (pb[0], 0.3, pb[1])], "st_concrete", IN_CONC, off=(1.3, 0.7))
        if kind == "brick":
            for sd in (-1, 1):
                x = sd * (H - 0.06)
                r = R["white_led"]
                z = -VAULT_RISE - 0.75
                pts2 = [(x, 0.8, z), (x, 1.2, z), (x, 1.2, z + 0.22), (x, 0.8, z + 0.22)]
                if sd > 0:
                    pts2.reverse()
                mb.face(pts2, [r.uv(0.2, 0.2), r.uv(0.8, 0.2), r.uv(0.8, 0.8), r.uv(0.2, 0.8)], EMIT)
                if lod < 2:
                    x0, x1 = sorted((sd * H, sd * (H - 0.055)))
                    abox(mb, x0, 0.74, z - 0.06, x1, 1.26, z + 0.28, "st_steel_plain", skip="x-" if sd < 0 else "x+")
        else:
            for x in (-3.6, 3.6):
                lamp(mb, x, 0.5, 1.7, vault_z(x) - (0.12 if lod < 2 else 0.03), lod, 0.2)
        return mb
    return build


def head_fill(mb, reg, mat, half, top, y, n, curve, ring=0.0):
    """The wall above an arched opening, from the arch (plus its ring) up to `top`."""
    xs = [-TUNNEL_HALF + 2 * TUNNEL_HALF * i / n for i in range(n + 1)]
    for a, b in zip(xs[:-1], xs[1:]):
        tq(mb, [(a, y, curve(a) + ring), (b, y, curve(b) + ring), (b, y, top), (a, y, top)], reg, mat)
    for sd in (-1, 1):
        x0, x1 = sorted((sd * TUNNEL_HALF, sd * half))
        for za, zb in ((-8.0, -3.0), (-3.0, top)):
            tq(mb, [(x0, y, za), (x1, y, za), (x1, y, zb), (x0, y, zb)], reg, mat)


def ring_arch(mb, y0, y1, n, curve, depth, reg_fn, proud_alt=0.0):
    """Voussoir ring round an arched opening, between planes y0 (front) and y1."""
    xs = [-TUNNEL_HALF + 2 * TUNNEL_HALF * i / n for i in range(n + 1)]
    rp = R["concrete"]
    for i, (a, b) in enumerate(zip(xs[:-1], xs[1:])):
        za, zb = curve(a), curve(b)
        yf = y0 - (proud_alt if i % 2 == 0 else 0.0)
        u = i * 0.61
        mb.face([(a, yf, za), (b, yf, zb), (b, yf, zb + depth), (a, yf, za + depth)], [rp.uv(u, 0.1), rp.uv(u + 0.9, 0.1), rp.uv(u + 0.9, 0.85), rp.uv(u, 0.85)], PRECAST)
        mb.face([(a, yf, za + depth), (b, yf, zb + depth), (b, y1, zb + depth), (a, y1, za + depth)], [rp.uv(u, 0.85), rp.uv(u + 0.9, 0.85), rp.uv(u + 0.9, 0.98), rp.uv(u, 0.98)], PRECAST)
        mb.face([(a, y1, za), (b, y1, zb), (b, yf, zb), (a, yf, za)], [rp.uv(u, 0.0), rp.uv(u + 0.9, 0.0), rp.uv(u + 0.9, 0.5), rp.uv(u, 0.5)], PRECAST)
        if proud_alt:
            for x, z, flip in ((a, za, False), (b, zb, True)):
                pts = [(x, yf, z), (x, yf, z + depth), (x, y0 + 0.001, z + depth), (x, y0 + 0.001, z)]
                if flip:
                    pts.reverse()
                mb.face(pts, [rp.uv(u, 0.1), rp.uv(u, 0.8), rp.uv(u + 0.1, 0.8), rp.uv(u + 0.1, 0.1)], PRECAST)


def portal(kind):
    """Portal facade. Origin on the crown, front on Y = 0 facing -Y, the tunnel behind it."""
    def build(lod):
        mb = MB()
        H = TUNNEL_HALF
        if kind == "box":
            half = H + 1.3
            for sd in (-1, 1):
                x0, x1 = sorted((sd * H, sd * half))
                for za, zb in ((-8.0, -3.0), (-3.0, 0.0)):
                    tbox(mb, x0, 0.0, za, x1, 0.8, zb, "st_concrete", CONC, skip="z+z-y+" + ("x+" if sd < 0 else "x-") * 0)
            tbox(mb, -half, 0.0, 0.0, half, 0.8, HEAD, "st_concrete", CONC, skip="z-")
            tq(mb, [(-H, 0.8, 0.0), (H, 0.8, 0.0), (H, 0.0, 0.0), (-H, 0.0, 0.0)], "st_concrete", CONC)
            # The hood: a raked frame standing 1.1 m proud of the headwall.
            t = 0.45
            hood = 1.1
            for sd in (-1, 1):
                xa, xb = sorted((sd * (H - 0.02), sd * (H + t)))
                mb.push(envlib.Matrix.Identity(4))
                pbox(mb, xa, -hood, -8.0, xb, 0.0, 0.0 + t, skip="y+z-")
                mb.pop()
            pbox(mb, -H - t, -hood, 0.0, H + t, 0.0, t, skip="y+")
            pbox(mb, -half - 0.08, -0.08, HEAD, half + 0.08, 0.88, HEAD + 0.2)
            if lod < 2:
                abox(mb, -H * 0.55, -0.03, 1.15, H * 0.55, 0.0, 1.75, "st_steel_plain", skip="y+")
            return mb
        reg, mat = ("st_brick", BRICK) if kind == "brick" else ("st_stone", STONE)
        n = [28, 14, 8][lod]
        half = H + 1.5
        ring = 0.8 if kind == "brick" else 0.6
        head_fill(mb, reg, mat, half, HEAD, 0.0, n, vault_z, ring)
        for sd in (-1, 1):
            x = sd * half
            pts = [(x, 0.0, -8.0), (x, 0.8, -8.0), (x, 0.8, HEAD), (x, 0.0, HEAD)]
            if sd < 0:
                pts.reverse()
            tq(mb, pts, reg, mat)
        tq(mb, [(half, 0.8, 0.0), (-half, 0.8, 0.0), (-half, 0.8, HEAD), (half, 0.8, HEAD)], reg, mat)
        if kind == "brick":
            ring_arch(mb, -0.1, 0.8, n, vault_z, ring, None, 0.08)
            pbox(mb, -half - 0.1, -0.16, 1.55, half + 0.1, 0.0, 1.8, skip="y+")
            pbox(mb, -half - 0.12, -0.14, HEAD, half + 0.12, 0.94, HEAD + 0.22)
            if lod < 2:
                pbox(mb, -0.5, -0.26, -0.05, 0.5, 0.0, ring + 0.35, skip="y+")
                for sd in (-1, 1):
                    x0, x1 = sorted((sd * (H - 0.02), sd * (H + 0.75)))
                    pbox(mb, x0, -0.1, -8.0, x1, 0.8, -VAULT_RISE, skip="z-y+")
        else:
            # A concrete ring that stands 1.4 m out of a stone headwall, cut on the rake.
            xs = [-H + 2 * H * i / n for i in range(n + 1)]
            rp = R["concrete"]
            out, th = 1.4, 0.5
            prof = [(-H, -8.0)] + [(x, vault_z(x)) for x in xs] + [(H, -8.0)]

            def outer(p):
                if p[1] <= -VAULT_RISE - 0.01:
                    return (p[0] + (th if p[0] > 0 else -th), p[1])
                k = 1.0 + th / H
                return (p[0] * k, p[1] + th * math.sqrt(max(1 - (p[0] / H) ** 2, 0.0)) + 0.0)

            def rake(z):
                return -out * (0.45 + 0.55 * min(max((-z) / 6.0, 0.0), 1.0))

            u = 0.0
            for a, b in zip(prof[:-1], prof[1:]):
                oa, ob = outer(a), outer(b)
                d = math.hypot(b[0] - a[0], b[1] - a[1])
                ya, yb = rake(a[1]), rake(b[1])
                mb.face([(a[0], ya, a[1]), (b[0], yb, b[1]), (ob[0], yb, ob[1]), (oa[0], ya, oa[1])], [rp.uv(u, 0.1), rp.uv(u + d, 0.1), rp.uv(u + d, 0.5), rp.uv(u, 0.5)], PRECAST)
                mb.face([(oa[0], ya, oa[1]), (ob[0], yb, ob[1]), (ob[0], 0.0, ob[1]), (oa[0], 0.0, oa[1])], [rp.uv(u, 0.5), rp.uv(u + d, 0.5), rp.uv(u + d, 0.95), rp.uv(u, 0.95)], PRECAST)
                mb.face([(a[0], 0.8, a[1]), (b[0], 0.8, b[1]), (b[0], yb, b[1]), (a[0], ya, a[1])], [rp.uv(u, 0.0), rp.uv(u + d, 0.0), rp.uv(u + d, 0.6), rp.uv(u, 0.6)], PRECAST)
                u += d
            pbox(mb, -half - 0.12, -0.14, HEAD, half + 0.12, 0.94, HEAD + 0.22)
        return mb
    return build


def prune(asset):
    """Drop the material slots an asset does not use, so its GLB and the catalogue list only what it draws."""
    for ob in asset["lods"]:
        me = ob.data
        used = sorted({p.material_index for p in me.polygons})
        keep = [me.materials[i] for i in used]
        index = [used.index(p.material_index) for p in me.polygons]
        me.materials.clear()
        for m in keep:
            me.materials.append(m)
        for p, i in zip(me.polygons, index):
            p.material_index = i


def shade(asset, fn):
    """Multiply the baked vertex colours by fn(x, y, z): soot, damp and shadow the AO bake cannot see."""
    for ob in asset["lods"]:
        me = ob.data
        ca = me.color_attributes["Col"]
        for poly in me.polygons:
            for li in poly.loop_indices:
                co = me.vertices[me.loops[li].vertex_index].co
                k = fn(co.x, co.y, co.z)
                c = ca.data[li].color
                ca.data[li].color = (c[0] * k, c[1] * k, c[2] * k, 1.0)


def main():
    fam = Family("structures")
    mats = [material("env_struct_concrete", "struct_concrete"), material("env_struct_stone", "struct_stone"), material("env_struct_brick", "struct_brick"),
            material("env_structures", "structures"), material("env_barriers", "barriers"), material("env_emissive", "emissive", emission=True, normal=False, vcol=False),
            material("env_struct_concrete_in", "struct_concrete"), material("env_struct_brick_in", "struct_brick"), material("env_structures_in", "structures")]
    free = dict(ground=False, dist=1.5, strength=0.7)
    run = dict(pivot="start of the run on the top edge, front face on Blender Y=0, body behind (+Y)", tile="2.0 m along +X")
    damp = lambda x, y, z: 0.82 + 0.18 * min(max(-z / 1.2, 0.0), 1.0) * (1.0 - 0.3 * min(max((-z - 3.0) / 6.0, 0.0), 1.0))
    for f in FINISH:
        a = fam.add("wall_" + f, wall(f), mats, col=[(0, 0, -DEEP, L, 0.6, 0)], ao=free, info=dict(run, note="12 m deep so the base is always buried; shear it for a raked top"))
        shade(a, damp)
        a = fam.add("pilaster_" + f, pilaster(f), mats, col=[(-0.45, -0.18, -DEEP, 0.45, 0.72, 0.43)], ao=free, bevel=0.02, info=dict(pivot="centre of the wall line at wall-top height", tile="one per wall end, change of height or bend"))
        shade(a, damp)
    fam.add("coping", coping, mats, ao=free, bevel=0.02, info=dict(run, note="sits on a wall top"))
    under = lambda x, y, z: 0.6 if z < -0.25 else 1.0
    a = fam.add("deck_slab", deck_slab, mats, ao=free, bevel=0.015, info=dict(pivot="road centre line at road level", tile="2.0 m along +X, 17.8 m wide"))
    shade(a, under)
    a = fam.add("girder", girder, mats, ao=free, bevel=0.012, info=dict(pivot="road level above the girder's centre line; the girder hangs from -0.3 to -1.3", tile="2.0 m along +X"))
    shade(a, lambda x, y, z: 0.72)
    fam.add("plinth", plinth, mats, ao=free, bevel=0.015, info=dict(pivot="bottom centre of the front face", tile="scale Z to fill between bearing shelf and girder"))
    par = dict(pivot="start of the run at deck level on the road-side face (Y=0), body outward (+Y)", tile="2.0 m along +X")
    fam.add("parapet_concrete", parapet_concrete, mats, col=[(0, 0, 0, L, 0.45, 1.0)], ao=dict(ground=True, dist=0.6), bevel=0.012, info=par)
    for f in ("stone", "brick"):
        fam.add("parapet_" + f, parapet_masonry(f), mats, col=[(0, 0, 0, L, 0.45, 1.0)], ao=dict(ground=True, dist=0.6), bevel=0.015, info=par)
    fam.add("plate_girder", plate_girder, mats, col=[(0, 0, 0, L, 0.45, 1.25)], ao=free, info=dict(par, note="2.5 m deep: 1.25 m above the road and 1.25 m below"))
    a = fam.add("steel_deck", steel_deck, mats, ao=free, info=dict(pivot="road centre line at road level", tile="2.0 m along +X"))
    shade(a, lambda x, y, z: 0.7 if z < -0.25 else 1.0)
    fam.add("flyover_pier", flyover_pier, mats, ao=free, bevel=0.025, info=dict(pivot="road centre at deck level, X across the road"))
    fam.add("flyover_footing", flyover_footing, mats, ao=free, bevel=0.025, info=dict(pivot="top of pile cap, X across the road"))
    span = dict(pivot="crown of the arch on the centre line; X across the lower road (span 19.8 m, rise 2.6 m)", tile="2.0 m along +Y; shear X to follow a skew crossing")
    a = fam.add("arch_vault", arch_vault, mats, ao=free, info=span)
    shade(a, lambda x, y, z: 0.62)
    fam.add("arch_face", arch_face, mats, ao=free, bevel=0.02, info=dict(span, tile="one per side, front on Y=0 facing -Y"))
    ring = dict(pivot="crown of the roof on the centre line; X across the lower road (19.8 m between walls)", tile="2.0 m along +Y")
    dark = lambda x, y, z: 0.5 + 0.22 * min(max((-z - 1.5) / 3.0, 0.0), 1.0)
    for k in ("box", "brick", "precast"):
        a = fam.add("lining_" + k, lining(k), mats, col=[(-TUNNEL_HALF - 0.8, 0, -8, -TUNNEL_HALF, L, 0), (TUNNEL_HALF, 0, -8, TUNNEL_HALF + 0.8, L, 0)], ao=dict(ground=False, dist=2.5, strength=0.6), info=ring)
        shade(a, dark)
    for k in ("box", "brick", "green"):
        a = fam.add("portal_" + k, portal(k), mats, ao=dict(ground=False, dist=1.5, strength=0.75), bevel=0.025, info=dict(ring, tile="one per tunnel mouth, front on Y=0 facing -Y; headwall top 3.0 m above the crown"))
        shade(a, lambda x, y, z: 0.55 if y > 0.2 and z < 0.0 and abs(x) < TUNNEL_HALF else 1.0)
    for a in fam.assets.values():
        prune(a)
    st = fam.stats()
    for k, v in st.items():
        print("STAT", k, v["tris"], v["dims"])
    fam.export()
    fam.save()


if __name__ == "__main__":
    main()
