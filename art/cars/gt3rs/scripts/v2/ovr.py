import sys
import numpy as np
import design, overlay as OV
sh = design.make()
us, vs, G = sh.eval_grid(4, 4)
view = sys.argv[1]; crop = tuple(int(a) for a in sys.argv[2:6]); scale = float(sys.argv[6]); out = sys.argv[7]
sides = (1, -1) if view != "side" else (-1,)
if len(sys.argv) > 8:
    sides = tuple(int(a) for a in sys.argv[8].split(","))
gamma = float(sys.argv[9]) if len(sys.argv) > 9 else 1.3
OV.wire(view, G, out, crop, scale, 4, 4, sides=sides, gamma=gamma)
