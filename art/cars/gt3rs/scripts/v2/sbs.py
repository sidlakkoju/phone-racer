import sys
import numpy as np
import imgtool as T, overlay as OV


def sbs(view, render_path, out, crop, scale=0.5, vertical=True, blend=False):
    ph = OV.photo(view)
    r = T.load(render_path)
    if r.shape[0] != ph.shape[0]:
        ph = ph[::2, ::2]
        crop = [c // 2 for c in crop]
        scale *= 2
        if r.shape != ph.shape:
            r = T.resize(r, ph.shape[1], ph.shape[0])
    x0, y0, x1, y1 = crop
    a = ph[y0:y1, x0:x1]; b = r[y0:y1, x0:x1]
    parts = [a, b]
    if blend:
        parts.append(0.5 * a + 0.5 * b)
    c = np.concatenate(parts, axis=0 if vertical else 1)
    w, h = int(c.shape[1] * scale), int(c.shape[0] * scale)
    T.save(out, T.resize(np.ascontiguousarray(c), w, h))


if __name__ == "__main__":
    view, rp, out = sys.argv[1:4]
    crop = tuple(int(v) for v in sys.argv[4:8])
    scale = float(sys.argv[8]) if len(sys.argv) > 8 else 0.5
    vert = (sys.argv[9] != "h") if len(sys.argv) > 9 else True
    blend = len(sys.argv) > 10
    sbs(view, rp, out, crop, scale, vert, blend)
