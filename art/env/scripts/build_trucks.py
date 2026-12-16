"""Race transporters in metres, facing +X. Rebuild only their three paddocks:

    blender -b --python art/env/scripts/build_trucks.py

The 16.2 x 2.55 x 4 m parking/collision envelope stays unchanged. Mirrors
project beyond it, as on a real tractor. All LODs retain the five axle positions.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from atlas_layout import ATLAS_SIZE, R, Region
from envlib import OUT, Family, material, trans


# One shared PBR surface for all transporters, independent of the building atlas.
# RGB values are authored in sRGB; roughness and metallic are linear data.
FINISHES = {
    "paint": ((219, 224, 226), 0.28, 0.06),
    "graphite": ((47, 53, 59), 0.30, 0.20),
    "rubber": ((23, 25, 27), 0.84, 0.0),
    "alloy": ((159, 169, 177), 0.26, 0.88),
    "glass": ((25, 39, 45), 0.12, 0.42),
    "black": ((13, 17, 20), 0.68, 0.05),
    "red": ((153, 29, 25), 0.32, 0.12),
    "amber": ((219, 119, 27), 0.24, 0.10),
    "lens": ((191, 207, 216), 0.16, 0.45),
    "seam": ((76, 83, 87), 0.62, 0.1),
    "panel": ((194, 201, 205), 0.40, 0.08),
    "plate": ((227, 229, 215), 0.48, 0.0),
    "grille": ((19, 23, 26), 0.70, 0.12),
}
ATLAS_SIZE["transporter"] = (512, 512)
for i, key in enumerate(FINISHES):
    R["truck_" + key] = Region("transporter", (i % 4) * 128, (i // 4) * 128, 128, 128, pad=12)


def build_textures():
    """Small deterministic finish atlas; restrained grain, no painted shadows."""
    import bpy
    import numpy as np
    rng = np.random.default_rng(107)
    albedo = np.ones((512, 512, 4), dtype=np.float32)
    orm = np.ones_like(albedo)
    for i, (key, (color, rough, metal)) in enumerate(FINISHES.items()):
        x, y = (i % 4) * 128, 512 - ((i // 4) + 1) * 128
        noise = rng.normal(0, 0.0015 if key != "rubber" else 0.004, (128, 128, 1))
        albedo[y:y + 128, x:x + 128, :3] = np.clip(np.array(color) / 255.0 + noise, 0, 1)
        orm[y:y + 128, x:x + 128, :3] = (1.0, rough, metal)
        if key == "grille":
            yy, xx = np.mgrid[:128, :128]
            weave = ((xx + yy) % 6 == 0) | ((xx - yy) % 6 == 0)
            albedo[y:y + 128, x:x + 128, :3] += weave[:, :, None] * 0.045
    for name, data, colorspace in (("albedo", albedo, "sRGB"), ("orm", orm, "Non-Color")):
        path = os.path.join(OUT, "textures", "transporter_" + name + ".jpg")
        im = bpy.data.images.new("transporter_" + name, width=512, height=512, alpha=False)
        im.colorspace_settings.name = colorspace
        im.pixels.foreach_set(data.ravel())
        im.filepath_raw = path
        im.file_format = "JPEG"
        im.save()
        bpy.data.images.remove(im)


def truck_material():
    # Full environment builds prefer the ignored source texture directory.
    # Stage our committed atlas there too, so both build entry points work.
    import envlib
    import shutil
    for kind in ("albedo", "orm"):
        name = "transporter_" + kind + ".jpg"
        src, dst = os.path.join(OUT, "textures", name), os.path.join(envlib.TEX, name)
        if os.path.abspath(src) != os.path.abspath(dst):
            shutil.copyfile(src, dst)
    return material("env_transporter", "transporter", normal=False)


class Truck:
    def __init__(self, mb, lod, mat):
        self.mb, self.lod, self.mat = mb, lod, mat
        self.n = (32, 16, 10)[lod]

    def face(self, pts, finish):
        r = R["truck_" + finish]
        if finish == "grille":
            ymin, ymax = min(p[1] for p in pts), max(p[1] for p in pts)
            zmin, zmax = min(p[2] for p in pts), max(p[2] for p in pts)
            uvs = [r.uv((p[1] - ymin) / (ymax - ymin), (p[2] - zmin) / (zmax - zmin)) for p in pts]
        else:
            uvs = [r.uv(0.5, 0.5)] * len(pts)
        self.mb.face(pts, uvs, self.mat)

    def box(self, a, b, finish):
        self.mb.box(*a, *b, "truck_" + finish, mat=self.mat, fit=True)

    def tube(self, a, b, radius, finish, n=None, r1=None):
        self.mb.tube(a, b, radius, radius if r1 is None else r1, n or self.n,
                     "truck_" + finish, mat=self.mat, cap0=True, cap1=True)

    def shell(self, rings, finish):
        """Chamfered horizontal sections (rear, front, half width, Z, corner)."""
        rows = []
        for rear, front, w, z, c in rings:
            rows.append([(rear + c, -w, z), (front - c, -w, z),
                         (front, -w + c, z), (front, w - c, z),
                         (front - c, w, z), (rear + c, w, z),
                         (rear, w - c, z), (rear, -w + c, z)])
        self.face(rows[0][::-1], finish)
        for a, b in zip(rows, rows[1:]):
            for i in range(8):
                j = (i + 1) % 8
                self.face([a[i], a[j], b[j], b[i]], finish)
        self.face(rows[-1], finish)

    def side(self, profile, y, finish):
        pts = [(x, y, z) for x, z in profile]
        self.face(pts if y < 0 else pts[::-1], finish)

    def arch(self, x, side, radius, outer, y0, y1, finish):
        count = (16, 8, 5)[self.lod]
        for k in range(count):
            a, b = math.pi * k / count, math.pi * (k + 1) / count
            point = lambda r, t, y: (x + r * math.cos(t), side * y, 0.535 + r * math.sin(t))
            pts = [point(radius, a, y1), point(outer, a, y1), point(outer, b, y1), point(radius, b, y1)]
            self.face(pts if side < 0 else pts[::-1], finish)
            self.face([point(outer, a, y0), point(outer, b, y0), point(outer, b, y1), point(outer, a, y1)]
                      if side > 0 else [point(outer, a, y0), point(outer, a, y1), point(outer, b, y1), point(outer, b, y0)], finish)

    def wheel(self, x, side, dual=False):
        outer = 1.245
        width = 0.55 if dual else 0.32
        # Rounded shoulders and separate sidewall, bead, recessed rim and hub.
        profile = [(outer - width, 0.37), (outer - width + 0.035, 0.485),
                   (outer - width + 0.08, 0.535), (outer - 0.065, 0.535),
                   (outer - 0.015, 0.49), (outer, 0.35)]
        if self.lod == 2:
            profile = [(outer - width, 0.49), (outer - 0.04, 0.535), (outer, 0.35)]
        for (ya, ra), (yb, rb) in zip(profile, profile[1:]):
            self.mb.tube((x, side * ya, 0.535), (x, side * yb, 0.535), ra, rb, self.n,
                         "truck_rubber", mat=self.mat)
        self.tube((x, side * (outer - 0.06), 0.535), (x, side * (outer - 0.006), 0.535), 0.344, "alloy")
        self.tube((x, side * outer, 0.535), (x, side * (outer + 0.003), 0.535), 0.274, "seam")
        self.tube((x, side * (outer + 0.004), 0.535), (x, side * (outer + 0.025), 0.535), 0.216, "alloy")
        self.tube((x, side * (outer + 0.026), 0.535), (x, side * (outer + 0.065), 0.535), 0.12, "graphite" if dual else "alloy")
        if self.lod == 0:
            for i in range(10):
                a = math.tau * i / 10
                for radius, hole, finish, depth in ((0.253, 0.038, "black", 0.007), (0.158, 0.018, "alloy", 0.033)):
                    cx, cz = x + radius * math.cos(a), 0.535 + radius * math.sin(a)
                    self.tube((cx, side * (outer + depth), cz), (cx, side * (outer + depth + 0.008), cz), hole, finish, 6)
            # Circumferential grooves cut the tread into four ribs.
            for frac in (0.26, 0.50, 0.74):
                yy = outer - width + 0.07 + (width - 0.14) * frac
                self.tube((x, side * yy, 0.535), (x, side * (yy + 0.012), 0.535), 0.536, "black")


def truck(mb, x0, y0, lod, mat=5):
    mb.push(trans(x0, y0 + 1.275, 0.065))
    t = Truck(mb, lod, mat)
    # Trailer: square insulated body with rounded extruded corner rails.
    t.shell([(0.03, 13.55, 1.265, 1.18, 0.045), (0.03, 13.55, 1.265, 3.86, 0.045),
             (0.06, 13.52, 1.235, 3.935, 0.055)], "paint")
    t.box((0.1, -0.92, 0.89), (13.5, 0.92, 1.18), "graphite")
    for side in (-1, 1):
        yy = side * 1.274
        t.side([(0.12, 1.22), (13.47, 1.22), (13.47, 1.46), (0.12, 1.46)], yy, "graphite")
        t.side([(0.12, 1.46), (13.47, 1.46), (13.47, 1.52), (0.12, 1.52)], yy, "red")
        # Restrained team stripe, continuing the existing paddock identity.
        for j in range(2):
            x = 0.65 + j * 0.56
            t.side([(x, 1.53), (x + 0.24, 1.53), (x + 1.3, 3.78), (x + 1.06, 3.78)], yy, "graphite" if j == 0 else "red")
        t.box((4.75, min(side * 1.23, side * 1.18), 0.43), (11.08, max(side * 1.23, side * 1.18), 1.16), "panel")
        for wx in (1.45, 2.75, 4.05, 11.95, 15.05):
            t.wheel(wx, side, dual=wx == 11.95)
            if lod < 2:
                t.arch(wx, side, 0.565, 0.625, 0.78, 1.27, "graphite" if wx < 14 else "paint")
        if lod < 2:
            for x in (0.10, 13.46):
                t.box((x, min(yy, yy - side * 0.025), 1.54), (x + 0.045, max(yy, yy - side * 0.025), 3.87), "alloy")
            for z in (1.17, 3.88):
                t.box((0.1, min(yy, yy - side * 0.025), z), (13.5, max(yy, yy - side * 0.025), z + 0.035), "alloy")
            for x in (0.6, 4.65, 7.8, 10.9, 13.0):
                t.box((x, min(yy, yy + side * 0.022), 1.24), (x + 0.12, max(yy, yy + side * 0.022), 1.30), "amber")
            for x in (5.0, 6.6, 8.2, 9.8):
                t.side([(x, 0.5), (x + 0.012, 0.5), (x + 0.012, 1.12), (x, 1.12)], side * 1.234, "seam")
                t.box((x + 0.65, min(side * 1.235, side * 1.25), 0.99), (x + 0.82, max(side * 1.235, side * 1.25), 1.025), "alloy")
            # Front landing legs, retracted while coupled to the tractor.
            t.box((9.7, min(side * 0.8, side * 0.92), 0.35), (9.85, max(side * 0.8, side * 0.92), 0.92), "graphite")
            t.box((9.62, min(side * 0.7, side * 1.0), 0.32), (9.94, max(side * 0.7, side * 1.0), 0.37), "alloy")
    # Tractor frame and fifth-wheel coupling visible in the gap under the trailer.
    for y in (-0.5, 0.36):
        t.box((11.1, y, 0.66), (15.8, y + 0.14, 0.9), "graphite")
    t.tube((12.15, 0, 0.90), (12.15, 0, 1.12), 0.47, "black", 16)
    t.box((12.65, -1.04, 0.43), (13.72, 1.04, 0.98), "alloy")
    # Cab-over tractor: rounded corners, sloped windshield and raised aero roof.
    t.shell([(13.83, 16.10, 1.205, 1.24, 0.17), (13.83, 16.14, 1.22, 1.72, 0.19),
             (13.83, 16.05, 1.22, 2.26, 0.20), (13.83, 15.79, 1.19, 3.19, 0.21),
             (13.87, 15.59, 1.14, 3.48, 0.22), (13.95, 15.28, 1.08, 3.64, 0.24)], "paint")
    t.shell([(13.82, 15.38, 1.13, 3.46, 0.15), (13.76, 14.87, 1.14, 3.86, 0.18)], "paint")
    t.shell([(15.71, 16.15, 1.19, 0.38, 0.15), (15.71, 16.18, 1.23, 0.73, 0.15),
             (15.71, 16.1, 1.21, 1.24, 0.17)], "paint")
    # Windshield laid on the raked face, with a black gasket perimeter.
    t.face([(16.059, -0.99, 2.25), (16.059, 0.99, 2.25), (15.795, 0.96, 3.18), (15.795, -0.96, 3.18)], "black")
    t.face([(16.043, -0.94, 2.31), (16.043, 0.94, 2.31), (15.813, 0.92, 3.12), (15.813, -0.92, 3.12)], "glass")
    # Upper service panel, dark grille recess and lower intake.
    t.face([(16.17, -0.79, 1.28), (16.17, 0.79, 1.28), (16.17, 0.70, 1.94), (16.17, -0.70, 1.94)], "grille")
    t.box((16.159, -0.70, 0.46), (16.184, 0.70, 0.71), "black")
    t.box((16.163, -0.23, 0.78), (16.185, 0.23, 0.90), "plate")
    for side in (-1, 1):
        t.box((13.84, min(side * 1.19, side * 1.08), 0.51), (14.41, max(side * 1.19, side * 1.08), 1.24), "paint")
        # Recessed door glass follows the slight taper of the upper cab.
        glass = [(14.03, 2.17), (15.83, 2.28), (15.59, 3.15), (14.03, 3.15)]
        t.side(glass, side * 1.224, "black")
        t.side([(14.09, 2.25), (15.74, 2.34), (15.54, 3.08), (14.09, 3.08)], side * 1.228, "glass")
        # Projector optics, a silver light guide and an outboard indicator.
        ya, yb = sorted((side * 0.70, side * 1.12))
        t.face([(16.164, ya, 0.88), (16.164, yb, 0.88), (16.164, yb, 1.16), (16.164, ya + 0.045, 1.16)], "graphite")
        t.box((16.166, ya + 0.025, 0.90), (16.173, yb - 0.025, 0.925), "lens")
        if lod < 2:
            for cy in (ya + 0.115, ya + 0.28):
                t.tube((16.167, cy, 1.04), (16.176, cy, 1.04), 0.075, "alloy", 16)
                t.tube((16.177, cy, 1.04), (16.181, cy, 1.04), 0.052, "lens", 16)
            cy = side * 1.08
            t.box((16.174, cy - 0.018, 0.96), (16.182, cy + 0.018, 1.12), "amber")
        if lod < 2:
            for z in (0.56, 0.84):
                t.box((13.97, min(side * 1.19, side * 1.24), z), (14.38, max(side * 1.19, side * 1.24), z + 0.055), "black")
                t.box((13.98, min(side * 1.243, side * 1.255), z), (14.37, max(side * 1.243, side * 1.255), z + 0.018), "alloy")
            t.side([(13.98, 1.28), (14.0, 1.28), (14.0, 3.18), (13.98, 3.18)], side * 1.226, "seam")
            t.box((14.12, min(side * 1.23, side * 1.25), 2.01), (14.36, max(side * 1.23, side * 1.25), 2.06), "graphite")
            # Upper/lower mirror supports and a two-part housing.
            for z in (2.28, 2.91):
                t.tube((15.62, side * 1.16, z), (15.8, side * 1.48, z), 0.023, "graphite", 6)
            for za, zb in ((2.25, 2.43), (2.46, 2.95)):
                t.box((15.68, min(side * 1.43, side * 1.59), za), (15.85, max(side * 1.43, side * 1.59), zb), "graphite")
                t.box((15.672, min(side * 1.45, side * 1.57), za + 0.025), (15.678, max(side * 1.45, side * 1.57), zb - 0.025), "glass")
            t.box((15.88, ya + 0.02, 2.12), (15.97, yb - 0.02, 2.16), "amber")
            t.box((15.775, side * 0.92 - 0.05, 3.22), (15.79, side * 0.92 + 0.05, 3.25), "lens")
    if lod < 2:
        for i in range(6):
            z = 1.34 + i * 0.10
            w = 0.755 - i * 0.013
            t.box((16.176, -w, z), (16.194, w, z + 0.025), "graphite")
        t.box((16.108, -0.15, 1.97), (16.12, 0.15, 2.025), "alloy")
        for y in (-0.55, 0.36):
            t.tube((16.068, y, 2.28), (15.98, y + 0.23, 2.57), 0.015, "black", 5)
            t.tube((16.01, y + 0.02, 2.47), (15.95, y + 0.48, 2.67), 0.019, "black", 5)
        # Rear double doors, locking bars, hinge leaves and underrun bar.
        t.box((0.005, -1.18, 1.27), (0.025, 1.18, 3.82), "panel")
        t.box((-0.006, -0.012, 1.28), (0.001, 0.012, 3.80), "seam")
        for y in (-0.78, 0.78):
            t.tube((-0.027, y, 1.4), (-0.027, y, 3.68), 0.022, "alloy", 8)
            t.box((-0.06, y - 0.1, 1.72), (-0.03, y + 0.1, 1.76), "alloy")
        for y in (-1.17, 1.1):
            for z in (1.48, 2.48, 3.5):
                t.box((-0.023, y, z), (0.0, y + 0.07, z + 0.12), "alloy")
        t.box((0.0, -1.14, 0.38), (0.15, 1.14, 0.50), "alloy")
        t.box((0.02, -1.16, 0.76), (0.15, 1.16, 1.13), "graphite")
        for y in (-1.02, 0.70):
            t.box((-0.01, y, 0.86), (0.015, y + 0.31, 1.00), "red")
            t.box((-0.015, y + 0.02, 0.88), (-0.005, y + 0.09, 0.98), "amber")
        t.box((-0.012, -0.23, 0.83), (0.0, 0.23, 0.95), "plate")
        if lod == 0:
            for x in (1.45, 2.75, 4.05, 11.95, 15.05):
                t.tube((x, -0.88, 0.535), (x, 0.88, 0.535), 0.07, "graphite", 8)
            for side in (-1, 1):
                t.box((4.63, min(side * 0.85, side * 1.26), 0.19), (4.67, max(side * 0.85, side * 1.26), 0.78), "rubber")
    mb.pop()


def main():
    import build_buildings as bb
    import build_venues as bv
    fam = Family("trucks")
    build_textures()
    mats = [material("env_buildings", "buildings"),
            material("lamp_lens", "emissive", normal=False, vcol=False),
            material("env_glass", "buildings", rough=0.1),
            material("env_fence", "fence", alpha=True, two_sided=True, normal=False, blend=True, vcol=False),
            material("env_frond", "frond", alpha=True, two_sided=True, normal=False, orm=False, rough=0.8, cutoff=0.35, vcol=False),
            truck_material()]
    for name, cfg in (("paddock", {}), ("paddock_m", bv.PAD_M), ("paddock_s", bv.PAD_S)):
        fam.add(name, lambda lod, c=cfg: bb.paddock(lod, **c), mats, col=bb.paddock_boxes(**cfg),
                ao=dict(dist=2.5, samples=16, strength=0.7), bevel=0.02)
    for name, stats in fam.stats().items():
        print("STAT", name, stats["tris"])
    fam.export()
    save_sources(fam)


def save_sources(fam):
    """Replace just the paddocks in the editable source files."""
    import bpy
    import tempfile
    from pathlib import Path
    env = Path(__file__).resolve().parent.parent
    with tempfile.TemporaryDirectory(prefix="transporter_sources_") as tmp:
        library = str(Path(tmp) / "paddocks.blend")
        bpy.data.libraries.write(library, {bpy.data.collections[name] for name in fam.assets})
        for filename, names in (("buildings.blend", ["paddock"]), ("venues.blend", ["paddock_m", "paddock_s"])):
            path = str(env / filename)
            bpy.ops.wm.open_mainfile(filepath=path)
            existing_materials = {m.name: m for m in bpy.data.materials}
            for name in names:
                old = bpy.data.collections.get(name)
                if old:
                    for obj in list(old.objects):
                        bpy.data.objects.remove(obj, do_unlink=True)
                    bpy.data.collections.remove(old)
            with bpy.data.libraries.load(library) as (src, dst):
                dst.collections = names
            for collection in dst.collections:
                bpy.context.scene.collection.children.link(collection)
                for obj in collection.objects:
                    for i, mat in enumerate(obj.data.materials):
                        base = mat.name.rsplit(".", 1)[0]
                        if base in existing_materials and mat.name[len(base) + 1:].isdigit():
                            obj.data.materials[i] = existing_materials[base]
                    if obj.name.endswith(("_lod1", "_lod2", "_col")):
                        obj.hide_set(True)
                        obj.hide_render = True
            bpy.ops.wm.save_as_mainfile(filepath=path, relative_remap=True)


if __name__ == "__main__":
    main()
