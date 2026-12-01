import json, sys
import numpy as np
import cam as C

MM = {"side": 1.75, "front": 1.2, "rear": 1.25, "high": 1.9, "heck": 1.6}
import design, trim
_sh = design.make(); _u, _v, _G = _sh.eval_grid(6, 6)
_prm, _hit = trim.axis_to_param([(0.695, 5.0, 0.695)], (0, -1, 0), _G, 1)
LAMP_R = tuple(_hit[0]); LAMP_L = (-_hit[0][0], _hit[0][1], _hit[0][2])
PTS = [
    ("lamp centre L (high)", "high", LAMP_L, (1917, 1373)),
    ("lamp centre R (high)", "high", LAMP_R, (1110, 1087)),
    ("mirror L (high)", "high", (-0.918, 0.30, 0.92), (2510, 1000)),
    ("mirror R (high)", "high", (0.918, 0.30, 0.92), (1557, 727)),
    ("wing endplate L mid (high)", "high", (-0.853, -1.973, 1.2125), (2987, 540)),
    ("wing endplate R mid (high)", "high", (0.853, -1.973, 1.2125), (2226, 375)),
    ("wing endplate top rear (side)", "side", (-0.853, -2.204, 1.309), (3272, 870)),
    ("wing endplate front low (side)", "side", (-0.853, -1.743, 1.116), (3003, 980)),
    ("mirror centre (side)", "side", (-0.918, 0.30, 0.92), (1800, 1093)),
    ("wing tip top (front)", "front", (0.853, -2.19, 1.311), (1104, 606)),
    ("wing tip top (rear)", "rear", (-0.853, -2.204, 1.309), (843, 510)),
    ("mirror (front)", "front", (0.93, 0.31, 0.915), (880, 947)),
    ("lamp centre (front)", "front", LAMP_R, (993, 1242)),
    ("mirror (rear)", "rear", (-0.93, 0.31, 0.915), (1040, 734)),
]
cams = C.load_cams()
out = []
for name, view, P, uv in PTS:
    p, _ = cams[view].project([P])
    d = float(np.linalg.norm(p[0] - np.array(uv))) * MM[view]
    out.append((name, round(d, 1)))
    print("%-34s %6.1f mm" % (name, d))
json.dump(out, open(sys.argv[1], "w"), indent=1)
