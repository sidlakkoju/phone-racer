import numpy as np
from spline import Spline, chord_params


class Shell:
    def __init__(self, ribs, u_breaks=None, v_breaks=None, power=0.6):
        self.names = [r[0] for r in ribs]
        self.K = np.array([r[1] for r in ribs], float)
        self.nr, self.ns = self.K.shape[:2]
        self.u_breaks = u_breaks or {}
        self.v_breaks = v_breaks or {}
        self.power = power
        self.str_splines = []
        self.tk = []
        for s in range(self.ns):
            d = np.linalg.norm(np.diff(self.K[:, s], axis=0), axis=1) ** power
            t = np.concatenate([[0], np.cumsum(np.maximum(d, 1e-5))])
            br = [self.names.index(n) for n, rng in self.u_breaks.items() if any(a <= s <= b for a, b in rng)]
            self.tk.append(t)
            self.str_splines.append(Spline(t, self.K[:, s, :], breaks=br))

    def idx(self, name):
        return self.names.index(name)

    def stringers_at(self, uf):
        uf = np.atleast_1d(np.asarray(uf, float))
        k = np.clip(np.floor(uf).astype(int), 0, self.nr - 2)
        f = uf - k
        out = []
        for s in range(self.ns):
            t = self.tk[s]
            out.append(self.str_splines[s](t[k] + f * (t[k + 1] - t[k])))
        return np.stack(out, axis=1)

    def rib_breaks(self, uf):
        out = []
        for s, ranges in self.v_breaks.items():
            for a, b in ranges:
                if self.idx(a) - 1e-9 <= uf <= self.idx(b) + 1e-9:
                    out.append(s)
        return out

    def rib_spline(self, P, uf):
        t = chord_params(P, self.power)
        d0 = np.array([(P[1, 0] - P[0, 0]) / (t[1] - t[0]), 0.0, 0.0])
        return t, Spline(t, P, breaks=self.rib_breaks(uf), d0=d0)

    def eval(self, uf, vf):
        uf = np.atleast_1d(np.asarray(uf, float)); vf = np.atleast_1d(np.asarray(vf, float))
        Q = self.stringers_at(uf)
        out = np.zeros((len(uf), 3))
        for i in range(len(uf)):
            t, sp = self.rib_spline(Q[i], uf[i])
            out[i] = sp(np.interp(vf[i], np.arange(self.ns), t))[0]
        return out

    def eval_grid(self, mu=4, mv=4, us=None, vs=None):
        if us is None:
            us = np.linspace(0, self.nr - 1, (self.nr - 1) * mu + 1)
        if vs is None:
            vs = np.linspace(0, self.ns - 1, (self.ns - 1) * mv + 1)
        Q = self.stringers_at(us)
        G = np.zeros((len(us), len(vs), 3))
        for i in range(len(us)):
            t, sp = self.rib_spline(Q[i], us[i])
            G[i] = sp(np.interp(vs, np.arange(self.ns), t))
        return us, vs, G


def grid_normals(G):
    du = np.gradient(G, axis=0)
    dv = np.gradient(G, axis=1)
    n = np.cross(du, dv)
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-12)
    return n
