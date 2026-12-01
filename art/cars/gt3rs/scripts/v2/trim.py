import numpy as np
import cam as C


def catmull(pts, closed=False, n=12):
    P = np.asarray(pts, float)
    if len(P) < 3:
        return P
    if closed:
        Q = np.concatenate([P[-1:], P, P[:2]])
        segs = len(P)
    else:
        Q = np.concatenate([2 * P[:1] - P[1:2], P, 2 * P[-1:] - P[-2:-1]])
        segs = len(P) - 1
    out = []
    for i in range(segs):
        p0, p1, p2, p3 = Q[i], Q[i + 1], Q[i + 2], Q[i + 3]
        for t in np.linspace(0, 1, n, endpoint=False):
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    if not closed:
        out.append(P[-1])
    return np.array(out)


def smooth_poly(pts, closed=False, n=10):
    out = []
    run = []
    for p in pts:
        if len(p) > 2 and p[2] == "c":
            run.append(p[:2])
            if len(run) > 1:
                out += list(catmull(run, False, n))[(1 if out else 0):]
            elif not out:
                out.append(np.array(p[:2], float))
            run = [p[:2]]
        else:
            run.append(p[:2])
    if closed:
        if all(len(p) == 2 for p in pts):
            return catmull([p[:2] for p in pts], True, n)
        run.append(pts[0][:2])
    if len(run) > 1:
        out += list(catmull(run, False, n))[(1 if out else 0):]
    return np.array(out)


class Tris:
    def __init__(self, G, side):
        nu, nv = G.shape[:2]
        P = G.copy(); P[..., 0] *= side
        ii, jj = np.meshgrid(np.arange(nu - 1), np.arange(nv - 1), indexing="ij")
        ii = ii.ravel(); jj = jj.ravel()
        a = P[ii, jj]; b = P[ii + 1, jj]; c = P[ii + 1, jj + 1]; d = P[ii, jj + 1]
        self.A = np.concatenate([a, a]); self.B = np.concatenate([b, c]); self.Cc = np.concatenate([c, d])
        z = np.zeros(len(ii)); o = np.ones(len(ii))
        self.pa = np.concatenate([np.c_[ii, jj], np.c_[ii, jj]]).astype(float)
        self.pb = np.concatenate([np.c_[ii + 1, jj], np.c_[ii + 1, jj + 1]]).astype(float)
        self.pc = np.concatenate([np.c_[ii + 1, jj + 1], np.c_[ii, jj + 1]]).astype(float)
        self.e1 = self.B - self.A; self.e2 = self.Cc - self.A

    def cast(self, origin, dirs, pick="near"):
        out = np.full((len(dirs), 2), np.nan)
        hitp = np.full((len(dirs), 3), np.nan)
        for k, d in enumerate(dirs):
            h = np.cross(d, self.e2)
            a = np.einsum("ij,ij->i", self.e1, h)
            ok = np.abs(a) > 1e-12
            f = np.where(ok, 1.0 / np.where(ok, a, 1), 0)
            s = origin - self.A
            u = f * np.einsum("ij,ij->i", s, h)
            q = np.cross(s, self.e1)
            v = f * (q @ d)
            t = f * np.einsum("ij,ij->i", self.e2, q)
            m = ok & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (t > 0)
            if not m.any():
                continue
            idx = np.nonzero(m)[0]
            i = idx[np.argmin(t[idx])] if pick == "near" else idx[np.argmax(t[idx])]
            w = 1 - u[i] - v[i]
            out[k] = w * self.pa[i] + u[i] * self.pb[i] + v[i] * self.pc[i]
            hitp[k] = origin + d * t[i]
        return out, hitp


def photo_to_param(camname, px, G, side, pick="near"):
    cam = C.load_cams()[camname]
    tr = Tris(G, side)
    dirs = cam.ray(np.asarray(px, float))
    return tr.cast(cam.pos, dirs, pick)


def axis_to_param(points, direction, G, side, pick="near"):
    tr = Tris(G, side)
    out = []; hp = []
    d = np.asarray(direction, float)
    for p in np.asarray(points, float):
        o, h = tr.cast(p, d[None], pick)
        out.append(o[0]); hp.append(h[0])
    return np.array(out), np.array(hp)


class Lattice:
    def __init__(self, nu, nv):
        self.nu, self.nv = nu, nv
        ii, jj = np.meshgrid(np.arange(nu), np.arange(nv), indexing="ij")
        self.P = np.stack([ii, jj], axis=-1).astype(float)
        self.snapped = np.zeros((nu, nv), bool)
        self.diag = {}
        self.chains = {}

    def _snap_vertex(self, i, j, p, force=False):
        if not (0 <= i < self.nu and 0 <= j < self.nv):
            return False
        if self.snapped[i, j] and not force:
            return True
        q = np.array(p, float)
        if i == 0 or i == self.nu - 1:
            q[0] = i
        if j == 0 or j == self.nv - 1:
            q[1] = j
        self.P[i, j] = q
        self.snapped[i, j] = True
        return True

    def add(self, name, poly, closed=False, corners=()):
        poly = np.asarray(poly, float)
        poly = poly[~np.isnan(poly).any(axis=1)]
        if closed:
            poly = np.concatenate([poly, poly[:1]])
        seg = np.linalg.norm(np.diff(poly, axis=0), axis=1)
        s = np.concatenate([[0], np.cumsum(seg)])
        n = max(2, int(s[-1] / 0.04))
        ss = np.linspace(0, s[-1], n)
        D = np.c_[np.interp(ss, s, poly[:, 0]), np.interp(ss, s, poly[:, 1])]
        near = np.round(D).astype(int)
        near[:, 0] = np.clip(near[:, 0], 0, self.nu - 1); near[:, 1] = np.clip(near[:, 1], 0, self.nv - 1)
        dist = np.linalg.norm(D - near, axis=1)
        best = {}
        for k in range(n):
            key = (near[k, 0], near[k, 1])
            if dist[k] < 0.5 and (key not in best or dist[k] < best[key][0]):
                best[key] = (dist[k], k)
        for c in corners:
            k = int(np.argmin(np.linalg.norm(D - np.asarray(c, float), axis=1)))
            key = (near[k, 0], near[k, 1])
            best[key] = (-1.0, k)
        order = sorted(best.items(), key=lambda kv: kv[1][1])
        chain = []
        for (i, j), (d, k) in order:
            if self.snapped[i, j]:
                chain.append((i, j)); continue
            self._snap_vertex(i, j, D[k])
            chain.append((i, j))
        full = []
        seq = chain + ([chain[0]] if closed and chain else [])
        for a, b in zip(seq[:-1], seq[1:]):
            full.append(a)
            cur = a
            guard = 0
            while max(abs(cur[0] - b[0]), abs(cur[1] - b[1])) > 1 and guard < 50:
                guard += 1
                step = (int(np.sign(b[0] - cur[0])), int(np.sign(b[1] - cur[1])))
                cands = [(cur[0] + step[0], cur[1] + step[1]), (cur[0] + step[0], cur[1]), (cur[0], cur[1] + step[1])]
                cands = [c for c in cands if c != cur and 0 <= c[0] < self.nu and 0 <= c[1] < self.nv]
                bestc = None; bd = 1e9
                for c in cands:
                    dd = np.linalg.norm(D - np.array(c, float), axis=1)
                    k = int(np.argmin(dd))
                    if dd[k] < bd:
                        bd = dd[k]; bestc = (c, k)
                c, k = bestc
                if not self.snapped[c]:
                    self._snap_vertex(c[0], c[1], D[k])
                full.append(c); cur = c
        if seq:
            full.append(seq[-1])
        dedup = [full[0]] if full else []
        for p in full[1:]:
            if p != dedup[-1]:
                dedup.append(p)
        for a, b in zip(dedup[:-1], dedup[1:]):
            if a[0] != b[0] and a[1] != b[1]:
                ci, cj = min(a[0], b[0]), min(a[1], b[1])
                kind = 0 if (a[0] - b[0]) * (a[1] - b[1]) > 0 else 1
                self.diag[(ci, cj)] = kind
        self.chains[name] = dedup
        return dedup

    def faces(self):
        out = []
        for i in range(self.nu - 1):
            for j in range(self.nv - 1):
                a, b, c, d = (i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)
                k = self.diag.get((i, j))
                if k is None:
                    out.append((a, b, c, d))
                elif k == 0:
                    out.append((a, b, c)); out.append((a, c, d))
                else:
                    out.append((a, b, d)); out.append((b, c, d))
        return out


def point_in_poly(pts, poly):
    pts = np.asarray(pts, float); poly = np.asarray(poly, float)
    x, y = pts[:, 0], pts[:, 1]
    inside = np.zeros(len(pts), bool)
    n = len(poly)
    for k in range(n):
        x0, y0 = poly[k]; x1, y1 = poly[(k + 1) % n]
        cond = ((y0 <= y) & (y1 > y)) | ((y1 <= y) & (y0 > y))
        with np.errstate(divide="ignore", invalid="ignore"):
            xi = x0 + (y - y0) * (x1 - x0) / (y1 - y0)
        inside ^= cond & (x < xi)
    return inside
