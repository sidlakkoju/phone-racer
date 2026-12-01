import math
import numpy as np


class MB:
    def __init__(self):
        self.V = []
        self.parts = {}
        self.n = 0

    def add(self, V, F, mat):
        V = np.asarray(V, float).reshape(-1, 3)
        self.V.append(V)
        self.parts.setdefault(mat, []).extend([[int(i) + self.n for i in f] for f in F])
        self.n += len(V)
        return self

    def add_mirror(self, V, F, mat):
        V = np.asarray(V, float).reshape(-1, 3)
        self.add(V, F, mat)
        self.add(V * np.array([-1, 1, 1]), [list(reversed(f)) for f in F], mat)
        return self

    def arrays(self):
        return np.concatenate(self.V) if self.V else np.zeros((0, 3)), list(self.parts.items())


def xform(V, loc=(0, 0, 0), rot=None, scale=(1, 1, 1)):
    V = np.asarray(V, float) * np.asarray(scale, float)
    if rot is not None:
        V = V @ np.asarray(rot, float).T
    return V + np.asarray(loc, float)


def rot_x(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rot_y(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rot_z(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def box(size=(1, 1, 1), loc=(0, 0, 0)):
    sx, sy, sz = [s / 2 for s in size]
    V = np.array([[-sx, -sy, -sz], [sx, -sy, -sz], [sx, sy, -sz], [-sx, sy, -sz], [-sx, -sy, sz], [sx, -sy, sz], [sx, sy, sz], [-sx, sy, sz]]) + np.asarray(loc, float)
    F = [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]
    return V, F


def grid(P, flip=False, wrap_u=False, wrap_v=False):
    P = np.asarray(P, float)
    nu, nv = P.shape[:2]
    idx = np.arange(nu * nv).reshape(nu, nv)
    F = []
    for i in range(nu if wrap_u else nu - 1):
        for j in range(nv if wrap_v else nv - 1):
            a, b, c, d = idx[i, j], idx[(i + 1) % nu, j], idx[(i + 1) % nu, (j + 1) % nv], idx[i, (j + 1) % nv]
            F.append([a, d, c, b] if flip else [a, b, c, d])
    return P.reshape(-1, 3), F


def extrude_poly(poly2d, axis, a, b, cap=True, flip=False):
    P = np.asarray(poly2d, float)
    n = len(P)

    def lift(v):
        out = np.zeros((n, 3))
        k = [i for i in range(3) if i != axis]
        out[:, k[0]] = P[:, 0]; out[:, k[1]] = P[:, 1]; out[:, axis] = v
        return out
    V = np.concatenate([lift(a), lift(b)])
    F = [[i, (i + 1) % n, n + (i + 1) % n, n + i] for i in range(n)]
    if cap:
        F.append(list(range(n - 1, -1, -1)))
        F.append([n + i for i in range(n)])
    area = 0.5 * np.sum(P[:, 0] * np.roll(P[:, 1], -1) - np.roll(P[:, 0], -1) * P[:, 1])
    s = 1 if area > 0 else -1
    if axis == 1:
        s = -s
    if (b < a):
        s = -s
    if flip:
        s = -s
    if s < 0:
        F = [list(reversed(f)) for f in F]
    return V, F


def lathe(profile, axis=0, n=32, center=(0, 0, 0), cap=False):
    P = np.asarray(profile, float)
    ang = np.linspace(0, 2 * math.pi, n, endpoint=False)
    rings = []
    for a in ang:
        c, s = math.cos(a), math.sin(a)
        if axis == 0:
            rings.append(np.c_[P[:, 0], P[:, 1] * c, P[:, 1] * s])
        elif axis == 1:
            rings.append(np.c_[P[:, 1] * c, P[:, 0], P[:, 1] * s])
        else:
            rings.append(np.c_[P[:, 1] * c, P[:, 1] * s, P[:, 0]])
    G = np.array(rings) + np.asarray(center, float)
    V, F = grid(G, wrap_u=True)
    return V, F


def tube(path, r, n=8, closed=False, cap=True):
    path = np.asarray(path, float)
    m = len(path)
    rs = np.full(m, r) if np.isscalar(r) else np.asarray(r, float)
    rings = []
    up = np.array([0, 0, 1.0])
    prev_n = None
    for i in range(m):
        t = path[min(i + 1, m - 1)] - path[max(i - 1, 0)]
        if closed:
            t = path[(i + 1) % m] - path[(i - 1) % m]
        t = t / max(np.linalg.norm(t), 1e-12)
        ref = up if abs(t @ up) < 0.95 else np.array([1.0, 0, 0])
        if prev_n is not None:
            ref = prev_n
        nrm = np.cross(t, np.cross(ref, t)); nrm /= max(np.linalg.norm(nrm), 1e-12)
        prev_n = nrm
        bn = np.cross(t, nrm)
        ring = [path[i] + rs[i] * (math.cos(a) * nrm + math.sin(a) * bn) for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]
        rings.append(ring)
    V, F = grid(np.array(rings), wrap_u=closed, wrap_v=True)
    F = [list(reversed(f)) for f in F]
    if cap and not closed:
        F.append(list(range(n)))
        F.append([len(V) - n + i for i in range(n - 1, -1, -1)])
    return V, F


def airfoil(chord, thick, n=12, camber=0.0):
    xs = (1 - np.cos(np.linspace(0, math.pi, n))) / 2
    yt = 5 * thick * (0.2969 * np.sqrt(xs) - 0.126 * xs - 0.3516 * xs**2 + 0.2843 * xs**3 - 0.1036 * xs**4)
    yc = camber * 4 * xs * (1 - xs)
    up = np.c_[xs, yc + yt]; lo = np.c_[xs[::-1], (yc - yt)[::-1]]
    P = np.concatenate([up, lo[1:-1]])
    return P * chord


def loft(sections, closed_ring=True, cap=True, flip=False):
    S = np.asarray(sections, float)
    V, F = grid(S, wrap_v=closed_ring, flip=flip)
    n = S.shape[1]
    if cap and closed_ring:
        a = list(range(n)); b = [len(V) - n + i for i in range(n)]
        if flip:
            F.append(a); F.append(list(reversed(b)))
        else:
            F.append(list(reversed(a))); F.append(b)
    return V, F


def ribbon(center, normal, width_dir, w, offset=0.001):
    C = np.asarray(center, float); N = np.asarray(normal, float); W = np.asarray(width_dir, float)
    a = C + N * offset - W * w / 2; b = C + N * offset + W * w / 2
    G = np.stack([a, b], axis=1)
    return grid(G)
