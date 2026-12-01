import sys
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/scripts/v2")
import numpy as np
import imgtool as T, overlay as OV, shellscore as SS
from maskflood import boundary
import OpenImageIO as oiio
from OpenImageIO import ImageBuf
k, sil, out = sys.argv[1:4]
crop = [int(v) for v in sys.argv[4:8]]
px = np.asarray(ImageBuf(sil).get_pixels(oiio.FLOAT))
mod = px[..., 3] > 0.5
ph = OV.photo(k)[::2, ::2].copy()
ref = SS.load_mask(k)
print(ph.shape, mod.shape, ref.shape)
ph[boundary(ref)] = (0.1, 0.6, 1)
ph[boundary(mod)] = (1, 0.1, 0.1)
x0, y0, x1, y1 = crop
T.save(out, ph[y0:y1, x0:x1])
