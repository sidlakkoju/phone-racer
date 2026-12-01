import sys, json
import numpy as np
import design, trim, features, cam as C, imgtool as T, overlay as OV
import importlib


def cast_points(view, side, pts, G, pick="near"):
    out = np.full((len(pts), 2), np.nan)
    px_idx = [k for k, p in enumerate(pts) if not isinstance(p[0], str)]
    if px_idx:
        prm, _ = trim.photo_to_param(view, np.array([pts[k][:2] for k in px_idx], float), G, side, pick)
        out[px_idx] = prm
    for k, p in enumerate(pts):
        if isinstance(p[0], str):
            if p[0] == "xy":
                prm, _ = trim.axis_to_param([(abs(p[1]), p[2], 3.0)], (0, 0, -1), G, 1, "near")
            elif p[0] == "xz":
                prm, _ = trim.axis_to_param([(p[1], 5.0, p[2])], (0, -1, 0), G, 1, "near")
            elif p[0] == "yz":
                prm, _ = trim.axis_to_param([(3.0, p[1], p[2])], (-1, 0, 0), G, 1, "near")
            out[k] = prm[0]
    return out


def densify(prm, closed, corners, n=8):
    cs = sorted(corners)
    P = prm
    if closed and not cs:
        return trim.catmull(P, True, n)
    if closed:
        k = cs[0]
        P2 = np.concatenate([P[k:], P[:k + 1]])
        cs2 = sorted(set([c - k for c in cs] + [len(P)]))
    else:
        P2 = P
        cs2 = sorted(set([0] + cs + [len(P) - 1]))
    dense = []
    for a, b in zip(cs2[:-1], cs2[1:]):
        seg = trim.catmull(P2[a:b + 1], False, n) if b - a >= 2 else np.linspace(P2[a], P2[b], n + 1)
        dense += list(seg[:-1])
    dense.append(P2[-1])
    dense = np.array(dense)
    return dense[:-1] if closed else dense


def feature_param(f, G, mu, mv):
    side = f.get("side", -1 if f["view"] == "side" else 1)
    prm = cast_points(f["view"], side, f["pts"], G, f.get("pick", "near"))
    ok = ~np.isnan(prm).any(axis=1)
    cs = [int(np.sum(ok[:c])) for c in f.get("corners", []) if ok[c]]
    prm = prm[ok]
    if len(prm) < 3:
        return prm, None
    for k in range(len(prm)):
        if prm[k, 1] < 0.35:
            prm[k, 1] = 0.0
    dense = densify(prm, f["closed"], cs)
    return dense, (prm[cs] if cs else None)


def build_lattice(sh, mu, mv):
    us, vs, G = sh.eval_grid(mu, mv)
    lat = trim.Lattice(G.shape[0], G.shape[1])
    polys = {}
    for f in features.FEATURES:
        if f.get("rect"):
            i0 = sh.idx(f["rib0"]) * mu + f["d0"]; i1 = sh.idx(f["rib1"]) * mu + f["d1"]
            j0, j1 = f["j0"], f["j1"]
            ch = [(i0, j) for j in range(j0, j1 + 1)] + [(i, j1) for i in range(i0 + 1, i1 + 1)] + [(i1, j) for j in range(j1 - 1, j0 - 1, -1)] + [(i, j0) for i in range(i1 - 1, i0, -1)]
            ch.append(ch[0])
            lat.chains[f["name"]] = ch
            for c in ch:
                lat.snapped[c] = True
            continue
        if f["kind"] == "iso_u":
            i = sh.idx(f["rib"]) * mu
            ch = [(i, j) for j in range(f["s0"] * mv, f["s1"] * mv + 1)]
            lat.chains[f["name"]] = ch
            for c in ch:
                lat.snapped[c] = True
            continue
        prm, cpts = feature_param(f, G, mu, mv)
        ok = ~np.isnan(prm).any(axis=1)
        if ok.sum() < 3:
            print("feature", f["name"], "missed surface", int(ok.sum()), len(ok))
            continue
        corners = [c for c in (cpts if cpts is not None else []) if not np.isnan(c).any()]
        lat.add(f["name"], prm[ok], f["closed"], corners)
        polys[f["name"]] = prm[ok]
    return us, vs, G, lat, polys


if __name__ == "__main__":
    sh = design.make()
    mu = mv = 6
    us, vs, G, lat, polys = build_lattice(sh, mu, mv)
    for k, ch in lat.chains.items():
        print(k, len(ch), "diag cells", len(lat.diag))
