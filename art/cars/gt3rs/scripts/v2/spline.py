import numpy as np


def _nat(t, y, d0=None, d1=None):
    n = len(t)
    y = np.asarray(y, float)
    if n == 2:
        if d0 is None and d1 is None:
            m = (y[1] - y[0]) / (t[1] - t[0])
            return np.array([m, m])
    h = np.diff(t)
    A = np.zeros((n, n))
    b = np.zeros((n,) + y.shape[1:])
    for i in range(1, n - 1):
        A[i, i - 1] = h[i]
        A[i, i] = 2 * (h[i - 1] + h[i])
        A[i, i + 1] = h[i - 1]
        b[i] = 3 * (h[i] * (y[i] - y[i - 1]) / h[i - 1] + h[i - 1] * (y[i + 1] - y[i]) / h[i])
    if d0 is None:
        A[0, 0] = 2; A[0, 1] = 1
        b[0] = 3 * (y[1] - y[0]) / h[0]
    else:
        A[0, 0] = 1; b[0] = d0
    if d1 is None:
        A[-1, -1] = 2; A[-1, -2] = 1
        b[-1] = 3 * (y[-1] - y[-2]) / h[-1]
    else:
        A[-1, -1] = 1; b[-1] = d1
    return np.linalg.solve(A, b)


class Spline:
    def __init__(self, t, y, breaks=(), d0=None, d1=None):
        self.t = np.asarray(t, float)
        self.y = np.asarray(y, float)
        n = len(self.t)
        self.m = np.zeros_like(self.y)
        cuts = [0] + sorted(b for b in breaks if 0 < b < n - 1) + [n - 1]
        self.mr = None
        ml = np.zeros_like(self.y)
        mr = np.zeros_like(self.y)
        for a, b in zip(cuts[:-1], cuts[1:]):
            m = _nat(self.t[a:b + 1], self.y[a:b + 1], d0 if a == 0 else None, d1 if b == n - 1 else None)
            mr[a:b] = m[:-1]
            ml[a + 1:b + 1] = m[1:]
        self.ml, self.mr = ml, mr

    def __call__(self, x):
        x = np.atleast_1d(np.asarray(x, float))
        t = self.t
        i = np.clip(np.searchsorted(t, x, side="right") - 1, 0, len(t) - 2)
        h = t[i + 1] - t[i]
        s = (x - t[i]) / h
        sh = (-1,) + (1,) * (self.y.ndim - 1)
        s = s.reshape(sh); hh = h.reshape(sh)
        h00 = 2 * s**3 - 3 * s**2 + 1
        h10 = s**3 - 2 * s**2 + s
        h01 = -2 * s**3 + 3 * s**2
        h11 = s**3 - s**2
        return h00 * self.y[i] + h10 * hh * self.mr[i] + h01 * self.y[i + 1] + h11 * hh * self.ml[i + 1]


def chord_params(P, power=1.0):
    d = np.linalg.norm(np.diff(P, axis=0), axis=1) ** power
    t = np.concatenate([[0], np.cumsum(d)])
    return t / t[-1]
