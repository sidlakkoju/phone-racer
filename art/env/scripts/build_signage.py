import os
import sys
import math
import random

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib
import envlib
importlib.reload(envlib)
from envlib import MB, Family, material, render_family
from atlas_layout import SPONSORS

HOARD = 6.0


def round_post(mb, x, y, z1, r, lod, foot=True):
    n = [10, 8, 6][lod]
    mb.tube((x, y, 0.0), (x, y, z1), r, r, n, "sign_metal", 0.02, 0.98, us=0.6, cap1=lod < 2)
    if lod < 2:
        mb.tube((x, y, z1), (x, y, z1 + 0.012), r + 0.004, r + 0.004, n, "sign_metal", 0.6, 0.7, us=0.6, cap1=True)
    if foot:
        mb.tube((x, y, 0.0), (x, y, 0.07), 0.15, 0.13, n, "sign_conc", 0.1, 0.9, us=0.2, cap1=True)


def face_board(mb, reg, hw, z0, z1, t, lod):
    mb.quad((0, hw, z0), (0, -hw, z0), (0, -hw, z1), (0, hw, z1), reg)
    if lod < 2:
        mb.box(0.0, -hw, z0, t, hw, z1, "sign_metal", skip="x-", fit=True)
    else:
        mb.quad((t, -hw, z0), (t, hw, z0), (t, hw, z1), (t, -hw, z1), "sign_metal")
    if lod < 2:
        for sy in (-1, 1):
            for z in (z0 + 0.055, z1 - 0.055):
                mb.tube((0, sy * (hw - 0.07), z), (-0.007, sy * (hw - 0.07), z), 0.012, 0.008, 6, "sign_metal", 0.5, 0.6, cap1=True, us=0.3)


def rails(mb, t, hw, zs, post_ys, r, lod):
    if lod == 2:
        return
    for z in zs:
        mb.box(t, -hw + 0.02, z - 0.02, t + 0.03, hw - 0.02, z + 0.02, "sign_metal", skip="x-", fit=True)
        for y in post_ys:
            mb.box(t + 0.03, y - r - 0.02, z - 0.03, t + 0.03 + 2 * r + 0.012, y + r + 0.02, z + 0.03, "sign_metal", fit=True, skip="" if lod == 0 else "x-")
            if lod == 0:
                for sy in (-1, 1):
                    mb.tube((t + 0.03 + 2 * r + 0.012, y + sy * (r + 0.008), z), (t + 0.03 + 2 * r + 0.024, y + sy * (r + 0.008), z), 0.008, 0.007, 6, "sign_metal", 0.5, 0.6, cap1=True, us=0.3)


def braking(n):
    def build(lod):
        mb = MB()
        z0, z1, hw, t, r = 1.0, 1.6, 0.6, 0.004, 0.03
        face_board(mb, "brake_%d" % n, hw, z0, z1, t, lod)
        for y in (-0.42, 0.42):
            round_post(mb, t + 0.03 + r + 0.006, y, z1 + 0.03, r, lod)
        rails(mb, t, hw, (z0 + 0.09, z1 - 0.09), (-0.42, 0.42), r, lod)
        return mb
    return build


def corner(n):
    def build(lod):
        mb = MB()
        z0, z1, hw, t, r = 1.1, 2.0, 0.225, 0.004, 0.032
        face_board(mb, "corner_%d" % n, hw, z0, z1, t, lod)
        round_post(mb, t + 0.03 + r + 0.006, 0.0, z1 + 0.03, r, lod)
        rails(mb, t, hw, (z0 + 0.12, z1 - 0.12), (0.0,), r, lod)
        return mb
    return build


def hoarding(i):
    def build(lod):
        mb = MB()
        z0, z1 = 0.2, 1.2
        nx, nz = [12, 12, 4][lod], [3, 2, 1][lod]

        def by(x, z):
            if lod == 2:
                return 0.012
            s = math.sin(math.pi * (z - z0) / (z1 - z0))
            return 0.012 + s * (0.012 * math.sin(x * 2.3 + i * 1.7) + 0.006 * math.sin(x * 6.1 + i))

        xs = [0.06 + (HOARD - 0.12) * k / nx for k in range(nx + 1)]
        zs = [z0 + (z1 - z0) * k / nz for k in range(nz + 1)]
        mb.loft([[(x, by(x, z), z) for z in zs] for x in xs], [k / nx for k in range(nx + 1)], "sponsor_%d" % i, [k / nz for k in range(nz + 1)])
        rx = list(reversed(xs))
        mb.loft([[(x, by(x, z) + 0.002, z) for z in zs] for x in rx], [0.1 + 0.8 * k / nx for k in range(nx + 1)], "sign_metal", [0.55 + 0.4 * k / nz for k in range(nz + 1)])
        n = [8, 6, 5][lod]
        for z in (0.12, 1.28):
            mb.tube((0.0, 0.03, z), (HOARD, 0.03, z), 0.024, 0.024, n, "sign_metal", 0.6, 0.9, along_u=True, us=0.15)
        ups = [0.03, 1.5, 3.0, 4.5, HOARD - 0.03]
        for x in ups:
            mb.tube((x, 0.03, 0.0), (x, 0.03, 1.34), 0.024, 0.024, n, "sign_metal", 0.02, 0.98, us=0.6, cap1=lod < 2)
        if lod < 2:
            for x in (1.5, 4.5):
                mb.tube((x, 0.06, 1.2), (x, 0.95, 0.06), 0.024, 0.024, n, "sign_metal", 0.9, 0.1, us=0.6)
                mb.tube((x, 0.0, 0.05), (x, 1.05, 0.05), 0.024, 0.024, n, "sign_metal", 0.05, 0.3, us=0.6, cap0=True, cap1=True)
                mb.box(x - 0.22, 0.55, 0.075, x + 0.22, 0.92, 0.27, "sign_conc", fit=True)
        if lod < 2:
            for k in range(13):
                x = 0.06 + (HOARD - 0.12) * k / 12
                mb.tube((x, by(x, z1), z1 - 0.012), (x, 0.03, 1.27), 0.004, 0.004, 3, "sign_metal", 0.6, 0.7, us=0.3)
                mb.tube((x, by(x, z0), z0 + 0.012), (x, 0.03, 0.13), 0.004, 0.004, 3, "sign_metal", 0.6, 0.7, us=0.3)
            for x in (ups if lod == 0 else []):
                for z in (0.12, 1.28):
                    mb.box(x - 0.035, 0.0, z - 0.035, x + 0.035, 0.06, z + 0.035, "sign_metal", fit=True)
        return mb
    return build


def main(render_only=None, do_render=True):
    fam = Family("signage")
    ms = material("env_signage", "signage")
    cb = dict(pivot="ground centre under the board; face points to local -X (toward oncoming cars travelling +X)", tile="single prop")
    for n in (300, 200, 100):
        fam.add("braking_board_%d" % n, braking(n), [ms], col=[(0.0, -0.46, 0, 0.11, 0.46, 1.63)], info=cb, bevel=0.006, bevel1=False, ao=dict(dist=0.35), grime=dict(seed=n, amount=0.15))
    for n in range(1, 17):
        fam.add("corner_board_%02d" % n, corner(n), [ms], col=[(0.0, -0.05, 0, 0.11, 0.05, 2.03)], info=cb, bevel=0.006, bevel1=False, ao=dict(dist=0.35), grime=dict(seed=n, amount=0.15))
    hb = dict(pivot="start end, ground level, printed face on local Y=0 facing -Y (track side), frame and legs extend to +Y", tile="6.0 m along +X")
    for i in range(1, 7):
        fam.add("sponsor_board_%d" % i, hoarding(i), [ms], col=[(0, 0, 0, HOARD, 0.08, 1.3)], info=dict(hb, brand=SPONSORS[i - 1]), bevel=0.012, ao=dict(dist=0.4), grime=dict(seed=20 + i, amount=0.12))
    st = fam.stats()
    for k, v in st.items():
        print("STAT", k, v["tris"], v["dims"])
    fam.export()
    if do_render:
        shots = {
            "braking_board_200": dict(car=(-7.5, -4.6, 0), cam=(-10.5, -1.6, 1.2), target=(0, -0.3, 1.1), lens=40, verge_y=-1.2,
                                      close_cam=(-1.9, 0.9, 1.5), close_target=(0, -0.05, 1.28), close_lens=45,
                                      **{"with": [("braking_board_300", (-5, 1.6, 0)), ("braking_board_100", (5, 1.6, 0))]}),
            "corner_board_07": dict(car=(-7.5, -4.4, 0), cam=(-7.5, -1.4, 1.3), target=(0, -0.3, 1.2), lens=45, verge_y=-1.2,
                                    close_cam=(-1.7, 0.7, 1.75), close_target=(0, 0, 1.55), close_lens=45),
            "sponsor_board_1": dict(car=(9.5, -3.9, 0), cam=(-3.0, -7.0, 1.4), target=(10, 0, 0.7), lens=30,
                                    close_cam=(4.4, -1.7, 1.1), close_target=(6.2, 0, 0.7), close_lens=32,
                                    **{"with": [("sponsor_board_%d" % k, (6.0 * (k - 1), 0, 0)) for k in range(2, 7)]}),
            "sponsor_board_4": dict(car=(2.0, -3.9, 0), cam=(9.0, 4.2, 2.0), target=(3, 0.3, 0.6), lens=35),
        }
        render_family(fam, shots, render_only)
    fam.save()


if __name__ == "__main__":
    main()
