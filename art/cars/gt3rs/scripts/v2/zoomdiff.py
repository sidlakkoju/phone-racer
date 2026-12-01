import sys, numpy as np
import imgtool as T, shellscore as SS, fullscore as FS, overlay as OV
from maskflood import boundary
import OpenImageIO as oiio
from OpenImageIO import ImageBuf
S = sys.argv[1]; view = sys.argv[2]; crop = [int(v) for v in sys.argv[3:7]]; scale = float(sys.argv[7]); out = sys.argv[8]
ref = SS.load_mask(view)
px = np.asarray(ImageBuf("%s/sil_%s.png" % (S, view)).get_pixels(oiio.FLOAT))
mod = px[..., 3] > 0.5
ph = OV.photo(view)[::2, ::2]
v = ph ** 1.1 * 0.8
v[ref & ~mod] = v[ref & ~mod] * 0.5 + np.array([0, 0.05, 0.5])
v[mod & ~ref] = v[mod & ~ref] * 0.5 + np.array([0.5, 0, 0])
v[boundary(mod)] = (1, 0.2, 0.2)
v[boundary(ref)] = (0.2, 0.7, 1)
x0, y0, x1, y1 = [c // 2 for c in crop]
T.grid_crop(np.ascontiguousarray(v), x0, y0, x1, y1, out, scale * 2, 50)
