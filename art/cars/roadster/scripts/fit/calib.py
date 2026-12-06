import os, sys, math, json
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import rd_cam as C


def solve(name, w, h, yaw, y_sign, pts, x0):
    def mk(x):
        return C.Cam((0.0, y_sign * x[0], x[1]), yaw, x[4], 0.0, x[2], w / 2, x[3], w, h)

    def res(x):
        c = mk(x)
        r = []
        for P, uv, wt in pts:
            p, _ = c.project([P])
            if uv[0] is not None:
                r.append((p[0, 0] - uv[0]) * wt)
            if uv[1] is not None:
                r.append((p[0, 1] - uv[1]) * wt)
        r.append((x[4]) * 2000)
        return np.array(r)
    x, cost = C.lm(res, np.array(x0, float), iters=300)
    c = mk(x)
    print(name, "D", round(x[0], 2), "zc", round(x[1], 3), "f", round(x[2]), "cy", round(x[3], 1), "pitch", round(math.degrees(x[4]), 2), "res", np.round(res(x)[:-1], 1))
    C.save_cam(name, c)


if __name__ == "__main__":
    H = 25.0
    s = 1550 / (2.293 + 2.30)
    top = C.Cam((0.0, 0.0, H), -math.pi / 2, -math.pi / 2, 0.0, s * (H - 0.9), 130 + 2.293 * s, 599.0, 1800, 1200)
    C.save_cam("top", top)
    print("top scale", round(s, 1), top.project([(0, 2.293, 0.5), (1.0, 0, 0.8), (0, -2.3, 0.6)])[0].round(1))
    k = 2200 / 1500
    front = [((0.985, 1.41, 0.60), (678, None), 1), ((-0.985, 1.41, 0.60), (1537, None), 1),
             ((0, 1.41, 0.0), (None, 770), 1), ((0, 2.29, 0.50), (None, 604), 1), ((0, 0.0, 1.205), (None, 289), 1)]
    solve("front", 2200, 1040, math.pi, 1, front, [12.0, 0.8, 5000.0, 520.0, 0.0])
    rear = [((-1.036, -1.6, 0.85), (300, None), 1), ((1.036, -1.6, 0.85), (1494, None), 1),
            ((0, -1.41, 0.0), (None, 966), 1), ((0, -2.255, 0.64), (None, 582), 1), ((0, -2.29, 0.833), (None, 467), 1), ((0, 0.0, 1.205), (None, 314), 1)]
    solve("rear", 1800, 1200, 0.0, -1, rear, [9.0, 0.5, 6000.0, 600.0, 0.0])
