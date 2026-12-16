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
from mathutils import Vector
from envlib import OUT, Family, material, trans


# One shared PBR surface for all transporters, independent of the building atlas.
# RGB values are authored in sRGB; roughness and metallic are linear data.
FINISHES = {
    "paint": ((207, 213, 216), 0.24, 0.0),
    "graphite": ((47, 53, 59), 0.30, 0.20),
    "rubber": ((20, 22, 24), 0.86, 0.0),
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
    "cloth": ((60, 66, 69), 0.92, 0.0),
    "mirror": ((186, 197, 202), 0.07, 1.0),
    "tyreside": ((25, 27, 29), 0.72, 0.0),
    "lavender": ((184, 163, 227), 0.30, 0.0),
    "plum": ((42, 36, 64), 0.30, 0.0),
}
ATLAS_SIZE["transporter"] = (1024, 512)
for i, key in enumerate(FINISHES):
    x, y = ((i % 4) * 128, (i // 4) * 128) if i < 16 else (512 + (i - 16) * 128, 384)
    R["truck_" + key] = Region("transporter", x, y, 128, 128, pad=12)
R["truck_team_wordmark"] = Region("transporter", 512, 0, 512, 64, pad=2)
R["truck_team_logo"] = Region("transporter", 512, 64, 256, 256, pad=2)


def build_textures():
    """Small deterministic finish atlas; restrained grain, no painted shadows."""
    import bpy
    import numpy as np
    rng = np.random.default_rng(107)
    albedo = np.ones((512, 1024, 4), dtype=np.float32)
    orm = np.ones_like(albedo)
    for i, (key, (color, rough, metal)) in enumerate(FINISHES.items()):
        region = R["truck_" + key]
        x, y = region.x, 512 - region.y - region.h
        noise = rng.normal(0, 0.0015 if key != "rubber" else 0.004, (128, 128, 1))
        albedo[y:y + 128, x:x + 128, :3] = np.clip(np.array(color) / 255.0 + noise, 0, 1)
        orm[y:y + 128, x:x + 128, :3] = (1.0, rough, metal)
        if key == "grille":
            yy, xx = np.mgrid[:128, :128]
            weave = ((xx + yy) % 6 == 0) | ((xx - yy) % 6 == 0)
            albedo[y:y + 128, x:x + 128, :3] += weave[:, :, None] * 0.045
    # Reuse the track's actual Monkey Racing wordmark. Repacking the existing
    # sign atlas keeps the team graphics on the same PBR surface as the paint.
    source = bpy.data.images.load(os.path.join(OUT, "textures", "signage_albedo.jpg"), check_existing=False)
    source.colorspace_settings.name = "Non-Color"
    source.scale(512, 512)
    pixels = np.empty(512 * 512 * 4, dtype=np.float32)
    source.pixels.foreach_get(pixels)
    albedo[448:512, 512:1024] = pixels.reshape((512, 512, 4))[448:512]
    bpy.data.images.remove(source)
    orm[:, 512:, :3] = (1.0, 0.30, 0.0)
    # Same pixel mark and sweater palette as brand_art.board(0).
    from bichon import BICHON
    palette = {".": (184, 163, 227), "W": (255, 255, 255), "C": (227, 221, 210),
               "K": (23, 23, 28), "V": (143, 124, 194), "D": (108, 90, 163)}
    for row, chars in enumerate(BICHON):
        for col, char in enumerate(chars):
            color = (246, 242, 255) if (col, row) in ((5, 14), (10, 14), (7, 13)) else palette[char]
            y, x = 448 - (row + 1) * 16, 512 + col * 16
            albedo[y:y + 16, x:x + 16, :3] = np.array(color) / 255.0
    for name, data, colorspace in (("albedo", albedo, "sRGB"), ("orm", orm, "Non-Color")):
        path = os.path.join(OUT, "textures", "transporter_" + name + ".jpg")
        im = bpy.data.images.new("transporter_" + name, width=1024, height=512, alpha=False)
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


def truck_glass_material():
    import bpy
    name = "env_transporter_glass"
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.08, 0.13, 0.14, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.09
    bsdf.inputs["Alpha"].default_value = 0.26
    mat.surface_render_method = "DITHERED"
    mat["alpha_blend"] = True
    mat["two_sided"] = False
    return mat


class Truck:
    def __init__(self, mb, lod, mat):
        self.mb, self.lod, self.mat = mb, lod, mat
        self.n = (32, 16, 10)[lod]

    def glass(self, pts):
        if self.lod == 2:
            self.face(pts, "glass")
        else:
            self.mb.face(pts, [(0.5, 0.5)] * len(pts), self.mat + 1)

    def face(self, pts, finish):
        r = R["truck_" + finish]
        if finish == "grille":
            ymin, ymax = min(p[1] for p in pts), max(p[1] for p in pts)
            zmin, zmax = min(p[2] for p in pts), max(p[2] for p in pts)
            uvs = [r.uv((p[1] - ymin) / (ymax - ymin), (p[2] - zmin) / (zmax - zmin)) for p in pts]
        else:
            uvs = [r.uv(0.5, 0.5)] * len(pts)
        self.mb.face(pts, uvs, self.mat)

    def mark(self, origin, width, height, right, up=(0, 0, 1), region="team_wordmark"):
        o, u, v = Vector(origin), Vector(right) * width, Vector(up) * height
        uv = [(0, 0), (1, 0), (1, 1), (0, 1)]
        points = [tuple(o + (x - 0.5) * u + (y - 0.5) * v) for x, y in uv]
        r = R["truck_" + region]
        self.mb.face(points, [r.uv(x, y) for x, y in uv], self.mat)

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
        outer, width = 1.245, 0.32
        n = (48, 24, 12)[self.lod]
        # Distinct twin tyres on the drive axle, with round shoulders and
        # grooves recessed into the tread instead of dark disks over it.
        for offset in ((0.0, -0.35) if dual else (0.0,)):
            edge = outer + offset
            profile = [(edge - width, 0.302), (edge - width - 0.008, 0.37),
                       (edge - width + 0.005, 0.46), (edge - width + 0.04, 0.515),
                       (edge - width + 0.065, 0.535)]
            if self.lod == 0:
                for k in range(3):
                    yy = edge - width + 0.10 + k * 0.062
                    profile += [(yy, 0.535), (yy + 0.005, 0.522), (yy + 0.014, 0.522), (yy + 0.019, 0.535)]
            profile += [(edge - 0.055, 0.535), (edge - 0.02, 0.515),
                        (edge + 0.008, 0.46), (edge + 0.015, 0.37), (edge, 0.302)]
            if self.lod == 2:
                profile = [(edge - width, 0.302), (edge - width + 0.04, 0.535),
                           (edge - 0.04, 0.535), (edge, 0.302)]
            for (ya, ra), (yb, rb) in zip(profile, profile[1:]):
                self.mb.tube((x, side * ya, 0.535), (x, side * yb, 0.535), ra, rb, n,
                             "truck_tyreside" if max(ra, rb) < 0.52 else "truck_rubber", mat=self.mat)
        # A dished wheel with perforated ventilation slots and a rolled lip.
        self.tube((x, side * 1.125, 0.535), (x, side * 1.13, 0.535), 0.294, "black", n)
        rings = [(0.298, 1.252), (0.285, 1.258), (0.269, 1.231),
                 (0.225, 1.185), (0.165, 1.205), (0.12, 1.245)]
        sectors = (60, 30, 12)[self.lod]
        for j, ((ra, ya), (rb, yb)) in enumerate(zip(rings, rings[1:])):
            for i in range(sectors):
                if j == 2 and self.lod < 2 and i % (sectors // 10) in range(1, sectors // 10 - 1):
                    continue
                a, b = math.tau * i / sectors, math.tau * (i + 1) / sectors
                pt = lambda r, y, angle: (x + r * math.cos(angle), side * y, 0.535 + r * math.sin(angle))
                pts = [pt(ra, ya, a), pt(ra, ya, b), pt(rb, yb, b), pt(rb, yb, a)]
                self.face(pts[::-1] if side > 0 else pts, "alloy")
        self.tube((x, side * 1.232, 0.535), (x, side * (1.30 if dual else 1.27), 0.535), 0.113, "graphite" if dual else "alloy", 24)
        if self.lod == 0:
            for i in range(10):
                a = math.tau * i / 10
                cx, cz = x + 0.153 * math.cos(a), 0.535 + 0.153 * math.sin(a)
                self.tube((cx, side * 1.217, cz), (cx, side * 1.245, cz), 0.018, "alloy", 6)
            if x > 14:
                from truck_cab import text
                text(self, "ENDURANCE", (x, side * 1.262, 0.935), 0.058,
                     (-side, 0, 0), (0, 0, 1), "seam")
                text(self, "385 / 55  R22.5", (x, side * 1.262, 0.135), 0.045,
                     (-side, 0, 0), (0, 0, 1), "seam")


def truck(mb, x0, y0, lod, mat=5):
    mb.push(trans(x0, y0 + 1.275, 0.065))
    t = Truck(mb, lod, mat)
    # Trailer: square insulated body with rounded extruded corner rails.
    t.shell([(0.03, 13.55, 1.265, 1.18, 0.045), (0.03, 13.55, 1.265, 3.86, 0.045),
             (0.06, 13.52, 1.235, 3.935, 0.055)], "paint")
    t.box((0.1, -0.92, 0.89), (13.5, 0.92, 1.18), "graphite")
    for side in (-1, 1):
        yy = side * 1.274
        t.side([(0.12, 1.22), (13.47, 1.22), (13.47, 1.46), (0.12, 1.46)], yy, "plum")
        t.side([(0.12, 1.46), (13.47, 1.46), (13.47, 1.56), (0.12, 1.56)], yy, "lavender")
        # Monkey Racing's lavender and plum carry through the trailer livery.
        for j in range(2):
            x = 0.65 + j * 0.56
            t.side([(x, 1.53), (x + 0.24, 1.53), (x + 1.3, 3.78), (x + 1.06, 3.78)], yy, "plum" if j == 0 else "lavender")
        t.box((4.75, min(side * 1.23, side * 1.18), 0.43), (11.08, max(side * 1.23, side * 1.18), 1.16), "panel")
        for wx in (1.45, 2.75, 4.05, 11.95, 15.05):
            t.wheel(wx, side, dual=wx == 11.95)
            if lod < 2 and wx < 14:
                t.arch(wx, side, 0.565, 0.625, 0.78, 1.27, "graphite")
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
    from truck_cab import cabin, text
    cabin(t)
    for side in (-1, 1):
        t.mark((8.0, side * 1.278, 2.73), 8.4, 1.05, (-side, 0, 0))
        text(t, "MONKEY RACEWAY   /   026", (8.0, side * 1.279, 2.02), 0.105,
             (-side, 0, 0), (0, 0, 1), "plum")
    t.mark((-0.008, 0, 3.20), 1.00, 1.00, (0, -1, 0), region="team_logo")
    t.mark((-0.008, 0, 2.40), 2.10, 0.2625, (0, -1, 0))
    if lod < 2:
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
            truck_material(), truck_glass_material()]
    only = set(filter(None, os.environ.get("ENV_ASSETS", "").split(",")))
    for name, cfg in (("paddock", {}), ("paddock_m", bv.PAD_M), ("paddock_s", bv.PAD_S)):
        if only and name not in only:
            continue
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
            names = [name for name in names if name in fam.assets]
            if not names:
                continue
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
