import sys
import numpy as np
import cam as C, design

W, H = 4000, 2250
XW = 0.845


def mk(x):
    return C.Cam(x[0:3], x[3], x[4], 0.0, x[5], W / 2, H / 2, W, H)


def tangent_top(cam, sh, s, lo, hi):
    uf = np.linspace(lo, hi, 400)
    P = sh.stringers_at(uf)[:, s]
    uv, _ = cam.project(P)
    i = np.argmin(uv[:, 1])
    return P[i]


def extreme_x(cam, G, sign, vlo, vhi):
    P = G.reshape(-1, 3) * np.array([sign, 1, 1])
    uv, _ = cam.project(P)
    m = (uv[:, 1] > vlo) & (uv[:, 1] < vhi)
    k = np.argmin(uv[m, 0])
    return P[m][k]


def solve(name, sh, G):
    cam = C.load_cams()[name]
    x0 = np.array([*cam.pos, cam.yaw, cam.pitch, cam.f, 0.42])
    Pt = None; Pe = None
    for it in range(4):
        cam = mk(x0)
        if name == "front":
            Pt = tangent_top(cam, sh, 0, sh.idx("hdr"), sh.idx("rg0"))
            Pe = extreme_x(cam, G, 1, 1150, 1330)
        else:
            Pt = tangent_top(cam, sh, 1, sh.idx("hdr"), sh.idx("rg1")) * np.array([0, 1, 1])
            Pe = extreme_x(cam, G, -1, 960, 1100)

        def res(x):
            c = mk(x); zp = x[6]
            r = []

            def add(P, uv, wu=1.0, wv=1.0):
                p, _ = c.project([P])
                if uv[0] is not None: r.append((p[0, 0] - uv[0]) * wu)
                if uv[1] is not None: r.append((p[0, 1] - uv[1]) * wv)
            if name == "front":
                add((1.0135, 0.31, 0.915), (838, 945)); add((-1.0135, 0.31, 0.915), (2373, 947))
                add(Pe, (795, None), 3.0)
                add((XW + 0.007, -2.19, 1.311), (1104, 606), 1.0, 1.0); add((XW + 0.007, -1.743, 1.116), (1061, 737), 1.0, 1.0)
                add((0.26, 2.27, zp), (1365, 1560)); add((-0.26, 2.27, zp), (1845, 1560))
                add(Pt, (None, 656), 1, 1.0)
            else:
                add((-1.0135, 0.31, 0.915), (996, 734)); add((1.0135, 0.31, 0.915), (2178, 734))
                add(Pe, (855, None), 3.0)
                add((-(XW + 0.007), -2.204, 1.309), (843, 510)); add((-(XW + 0.007), -1.743, 1.116), (897, 667))
                add((-0.26, -2.24, zp), (1360, 1246)); add((0.26, -2.24, zp), (1813, 1246))
                add(Pt, (None, 522), 1, 1.0)
            return np.array(r)
        x0, c = C.lm(res, x0, iters=300)
    cam = mk(x0)
    print(name, np.round(cam.pos, 3), "pitch", round(np.degrees(cam.pitch), 2), "f", round(cam.f), "zp", round(x0[6], 3), "extreme", np.round(Pe, 3), "res", np.round(res(x0), 1))
    C.save_cam(name, cam)


if __name__ == "__main__":
    sh = design.make()
    us, vs, G = sh.eval_grid(4, 4)
    solve("front", sh, G); solve("rear", sh, G)
