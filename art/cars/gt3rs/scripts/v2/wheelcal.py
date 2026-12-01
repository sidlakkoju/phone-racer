import sys, math, json
import numpy as np
import imgtool as T, cam as C

RIM_R = {"f": 0.2745, "r": 0.2814}
AX = {"f": (1.2285, 0.350), "r": (-1.2285, 0.367)}
RIM_X = {"f": 0.9375, "r": 0.940}


def red_mask(a):
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    return (r > 0.22) & (r > 1.7 * g) & (r > 1.7 * b)


def hull(pts):
    pts = sorted(set(map(tuple, pts)))
    if len(pts) < 3:
        return np.array(pts)

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lo = []
    for p in pts:
        while len(lo) >= 2 and cross(lo[-2], lo[-1], p) <= 0:
            lo.pop()
        lo.append(p)
    up = []
    for p in reversed(pts):
        while len(up) >= 2 and cross(up[-2], up[-1], p) <= 0:
            up.pop()
        up.append(p)
    return np.array(lo[:-1] + up[:-1], float)


def rim_points(a, roi, max_edge=40):
    x0, y0, x1, y1 = roi
    m = red_mask(a[y0:y1, x0:x1])
    ys, xs = np.nonzero(m)
    if len(xs) < 50:
        return np.zeros((0, 2))
    step = max(1, len(xs) // 20000)
    h = hull(np.c_[xs[::step] + x0, ys[::step] + y0])
    d = np.linalg.norm(np.roll(h, -1, axis=0) - h, axis=1)
    keep = (d < max_edge) & (np.roll(d, 1) < max_edge)
    return h[keep]


def circle3d(which, side, n=120):
    y, z = AX[which]; R = RIM_R[which]; x = side * RIM_X[which]
    t = np.linspace(0, 2 * np.pi, n, endpoint=False)
    return np.c_[np.full(n, x), y + R * np.cos(t), z + R * np.sin(t)]


def look_at(pos, target):
    d = np.asarray(target, float) - np.asarray(pos, float)
    d /= np.linalg.norm(d)
    return math.atan2(-d[0], d[1]), math.asin(d[2])


def calibrate(image, wheels, pos0, f0, name, extra=None, verbose=True, pairs=None, wpair=1.0):
    a = T.load(image)
    H, W = a.shape[:2]
    obs = []
    for w in wheels:
        which, side, roi = w[:3]
        pts = rim_points(a, roi)
        if len(w) > 3:
            pts = pts[w[3](pts)]
        obs.append((which, side, pts))
        if verbose:
            print(which, side, "rim pts", len(pts))
    yaw, pitch = look_at(pos0, (0, 0, 0.5))
    pairs = pairs or []
    x0 = np.array([*pos0, yaw, pitch, 0.0, f0] + [pp["x0"] for pp in pairs])

    def mk(x):
        return C.Cam(x[0:3], x[3], x[4], x[5], x[6], W / 2, H / 2, W, H)

    def res(x):
        cam = mk(x)
        r = []
        for which, side, pts in obs:
            uv, d = cam.project(circle3d(which, side))
            dd = np.sqrt(((pts[:, None, :] - uv[None, :, :]) ** 2).sum(axis=2))
            j = np.argmin(dd, axis=1)
            j2 = (j + 1) % len(uv); j0 = (j - 1) % len(uv)
            for k in range(len(pts)):
                best = 1e9
                for a_, b_ in ((uv[j0[k]], uv[j[k]]), (uv[j[k]], uv[j2[k]])):
                    ab = b_ - a_; t = np.clip(((pts[k] - a_) @ ab) / max(ab @ ab, 1e-9), 0, 1)
                    best = min(best, np.linalg.norm(pts[k] - (a_ + t * ab)))
                r.append(best)
        for k, pp in enumerate(pairs):
            xx = x[7 + k]
            for sgn, uv in ((-1, pp["neg"]), (1, pp["pos"])):
                if uv is None:
                    continue
                p, _ = cam.project([(sgn * xx, pp["y"], pp["z"])])
                r.append((p[0, 0] - uv[0]) * wpair * pp.get("w", 1.0)); r.append((p[0, 1] - uv[1]) * wpair * pp.get("w", 1.0))
            if "prior" in pp:
                r.append((xx - pp["prior"]) * pp.get("wprior", 200.0))
        for P, uv, w in (extra or []):
            p, _ = cam.project([P])
            if uv[0] is not None: r.append((p[0, 0] - uv[0]) * w)
            if uv[1] is not None: r.append((p[0, 1] - uv[1]) * w)
        return np.array(r)
    x, c = C.lm(res, x0, iters=200)
    cam = mk(x)
    r = res(x)
    if verbose:
        print(name, "pos", np.round(cam.pos, 3), "yaw", round(math.degrees(cam.yaw), 2), "pitch", round(math.degrees(cam.pitch), 2), "roll", round(math.degrees(cam.roll), 2), "f", round(cam.f), "rms", round(float(np.sqrt((r ** 2).mean())), 2), "max", round(float(np.abs(r).max()), 2))
        for k, pp in enumerate(pairs):
            print("  pair", pp["name"], "x=%.3f" % x[7 + k])
        print("  pair residuals", np.round(r[sum(len(o[2]) for o in obs):], 1))
    C.save_cam(name, cam)
    return cam, obs, x


if __name__ == "__main__":
    R = C.ROOT + "/reference/porsche/"
    pairs = [dict(name="lamp", x0=0.70, y=1.72, z=0.70, neg=(1917, 1373), pos=(1110, 1087)),
             dict(name="mirror", x0=0.935, y=0.32, z=0.925, neg=(2510, 1000), pos=(1557, 727), prior=0.935),
             dict(name="endplate", x0=0.87, y=-1.973, z=1.2125, neg=(2987, 540), pos=(2226, 375))]
    calibrate(R + "Studio_4_front_high_V3_1507_highres.jpeg", [("f", -1, (2080, 1300, 2340, 1740)), ("r", -1, (2740, 880, 2900, 1230))], (-4.0, 6.0, 4.0), 5000, "high", pairs=pairs, wpair=float(sys.argv[1]) if len(sys.argv) > 1 else 0.3)
