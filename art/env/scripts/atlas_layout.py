class Region:
    def __init__(self, atlas, x, y, w, h, u_m=None, v_m=None, pad=3):
        self.atlas = atlas
        self.x, self.y, self.w, self.h = x, y, w, h
        self.u_m = u_m
        self.v_m = v_m
        self.pad = pad

    def uv(self, u, v):
        W, H = ATLAS_SIZE[self.atlas]
        if self.u_m is not None:
            uu = u / self.u_m
        else:
            px = self.pad + min(1.0, max(0.0, u)) * (self.w - 2 * self.pad)
            uu = (self.x + px) / W
        v = min(1.0, max(0.0, v))
        py = self.y + self.h - self.pad - v * (self.h - 2 * self.pad)
        return (uu, 1.0 - py / H)


ATLAS_SIZE = {
    "barriers": (2048, 2048),
    "fence": (512, 512),
    "grass": (512, 256),
    "grime": (1024, 1024),
    "signage": (2048, 2048),
    "buildings": (4096, 4096),
    "emissive": (1024, 1024),
    "flag": (4096, 1024),
    "frond": (512, 256),
    "contact": (64, 64),
    "struct_concrete": (2048, 2048),
    "struct_stone": (2048, 2048),
    "struct_brick": (2048, 2048),
    "structures": (2048, 2048),
}

R = {}


def _add(name, atlas, x, y, w, h, u_m=None, v_m=None, pad=3):
    R[name] = Region(atlas, x, y, w, h, u_m, v_m, pad)


_add("galv_rail", "barriers", 0, 0, 2048, 256, 4.0)
_add("steel_post", "barriers", 0, 256, 2048, 192, 4.0, 1.0)
_add("tyre_tread", "barriers", 0, 448, 2048, 192, 1.0)
_add("tyre_side", "barriers", 0, 640, 2048, 128, 1.0)
_add("belt", "barriers", 0, 768, 2048, 384, 4.0, 1.1)
_add("belt_paint", "barriers", 0, 1152, 2048, 384, 4.0, 1.1)
_add("concrete", "barriers", 0, 1536, 2048, 384, 4.0, 1.0)
_add("concrete_top", "barriers", 0, 1920, 2048, 128, 4.0)

_add("fence", "fence", 0, 0, 512, 512, 0.5, 0.5, 0)
_add("grass", "grass", 0, 0, 512, 256, pad=1)

SPONSORS = ["MONKEY RACING", "PHOTOS SWIPE", "SIDLAKKOJU.GITHUB.IO", "MONKEY RACEWAY", "UVA COURSE EXPLORER", "ROADSTER"]
for i in range(6):
    _add("sponsor_%d" % (i + 1), "signage", 0, i * 256, 2048, 256)
for i, n in enumerate((300, 200, 100)):
    _add("brake_%d" % n, "signage", i * 512, 1536, 512, 256)
_add("sign_metal", "signage", 1536, 1536, 384, 256)
_add("sign_conc", "signage", 1920, 1536, 128, 256)
for i in range(16):
    _add("corner_%d" % (i + 1), "signage", i * 128, 1792, 128, 256, pad=2)

_add("wall", "buildings", 0, 0, 4096, 512, 16.0, 2.0)
_add("cladding", "buildings", 0, 512, 4096, 256, 16.0, 1.2)
_add("garage_wall", "buildings", 0, 768, 4096, 256, 16.0, 1.9)
_add("glass", "buildings", 0, 1024, 4096, 512, 16.0, 2.0)
_add("door", "buildings", 0, 1536, 1024, 768)
for i in range(20):
    _add("garage_%d" % (i + 1), "buildings", 1024 + (i % 5) * 204, 1536 + (i // 5) * 192, 204, 192)
_add("text_control", "buildings", 2048, 1536, 2048, 256)
_add("text_pitlane", "buildings", 2048, 1792, 2048, 256)
_add("red", "buildings", 2048, 2048, 128, 128, pad=8)
_add("green", "buildings", 2176, 2048, 128, 128, pad=8)
_add("galv", "buildings", 2304, 2048, 512, 256, pad=6)
_add("hedge", "buildings", 2816, 2048, 512, 256, pad=6)
_add("blue", "buildings", 3328, 2048, 128, 128, pad=8)
_add("orange", "buildings", 3456, 2048, 128, 128, pad=8)
_add("tyre", "buildings", 3584, 2048, 256, 256, pad=6)
_add("satin", "buildings", 3840, 2048, 256, 256, pad=6)
_add("bark", "buildings", 3328, 2176, 128, 128, pad=4)
_add("quilt_red", "buildings", 2048, 2176, 128, 128, pad=4)
_add("quilt_blue", "buildings", 2176, 2176, 128, 128, pad=4)
_add("interior", "buildings", 0, 2304, 4096, 256, 16.0, 1.0)
_add("steel_white", "buildings", 0, 2560, 4096, 128, 16.0, 1.0)
_add("steel_dark", "buildings", 0, 2688, 4096, 128, 16.0, 1.0)
_add("seats", "buildings", 0, 2816, 4096, 256, 16.0)
_add("floor", "buildings", 0, 3072, 4096, 256, 16.0, 1.0)
_add("roof", "buildings", 0, 3328, 4096, 256, 16.0, 1.0)
_add("paving", "buildings", 0, 3584, 4096, 256, 16.0, 1.0)
_add("precast", "buildings", 0, 3840, 4096, 256, 16.0, 1.0)

_add("screen_b", "emissive", 0, 0, 512, 256, pad=1)
_add("screen_c", "emissive", 512, 0, 512, 256, pad=1)
_add("floor_glow", "emissive", 0, 768, 512, 256, pad=2)
_add("flood_led", "emissive", 0, 384, 256, 256, pad=1)
_add("start_led", "emissive", 256, 384, 256, 256, pad=1)
_add("screen", "emissive", 512, 384, 512, 256, pad=1)
_add("black", "emissive", 0, 640, 256, 128, pad=8)
_add("white_led", "emissive", 256, 640, 256, 128, pad=8)
_add("panel_off", "emissive", 512, 640, 256, 256, pad=2)

_add("led_band", "emissive", 0, 256, 1024, 128, 8.0, pad=1)
_add("contact", "contact", 0, 0, 64, 64, pad=2)
_add("flag", "flag", 0, 0, 4096, 1024, pad=0)
_add("frond_green", "frond", 0, 0, 512, 128, pad=1)
_add("frond_dead", "frond", 0, 128, 512, 128, pad=1)

_add("st_concrete", "struct_concrete", 0, 0, 2048, 2048, 4.0, 4.0, 0)
_add("st_stone", "struct_stone", 0, 0, 2048, 2048, 3.0, 3.0, 0)
_add("st_brick", "struct_brick", 0, 0, 2048, 2048, 2.1, 2.1, 0)
_add("st_tile_wall", "structures", 0, 0, 2048, 768, 4.0, 5.6)
_add("st_ceiling", "structures", 0, 768, 2048, 256, 4.0, 2.0)
_add("st_steel", "structures", 0, 1024, 2048, 384, 2.0, 2.4)
_add("st_steel_plain", "structures", 0, 1408, 2048, 128, 2.0, 0.5)
_add("st_soil", "structures", 0, 1536, 2048, 256, 4.0, 1.0)
