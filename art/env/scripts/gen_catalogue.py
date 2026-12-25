import os
import json

HERE = os.path.dirname(os.path.abspath(__file__))
ENV = os.path.dirname(HERE)
TEXSIZE = {"env_barriers": "barriers atlas 2048x2048 (albedo, ORM, normal)", "env_fence": "fence 512x512 RGBA, alpha-blended, two-sided (+ORM)",
           "env_grass": "grass tufts 512x256 RGBA, alpha-tested at 0.4, two-sided",
           "env_signage": "signage atlas 2048x2048 (albedo, ORM, normal)", "env_buildings": "buildings atlas 4096x4096 (albedo, ORM, normal)",
           "env_emissive": "emissive atlas 1024x1024 (albedo, ORM, emission)", "start_light": "emissive atlas albedo 1024x1024, emission off",
           "lamp_lens": "emissive atlas albedo 1024x1024, emission off", "env_flag": "flag 3072x1536 (albedo, normal), two-sided, a 3 x 3 grid with black and white GT3 RS variants",
           "env_transporter": "transporter atlas 1024x512 (albedo, ORM)", "env_transporter_glass": "tinted cab glazing",
           "env_glass": "buildings atlas, drawn by furniture_glass.gdshader", "start_gantry_screen": "no texture, flat dark colour; the game draws the live timing screen on it",
           "env_struct_concrete": "board-marked concrete 2048x2048, tiles every 4 m (albedo, ORM, normal)", "env_struct_stone": "coursed stone 2048x2048, tiles every 3 m (albedo, ORM, normal)",
           "env_struct_brick": "brick 2048x2048, tiles every 2.1 m (albedo, ORM, normal)", "env_structures": "structures atlas 2048x2048 (albedo, ORM, normal)",
           "env_struct_concrete_in": "the concrete texture again, for tunnel linings: the floodlights do not light it", "env_struct_brick_in": "the brick texture again, for tunnel linings",
           "env_structures_in": "the structures atlas again, for tunnel linings"}
ASSETS = os.path.join(ENV, "ASSETS.md")
OLD = open(ASSETS).read().split("\n")


def stats(fam):
    p = os.path.join(ENV, "source", "stats", fam + ".json")
    return json.load(open(p)) if os.path.exists(p) else None


def kept(start, stop):
    if start not in OLD:
        return []
    i = OLD.index(start)
    j = next((k for k in range(i + 1, len(OLD)) if OLD[k].startswith(stop)), len(OLD))
    while j > i and not OLD[j - 1]:
        j -= 1
    return OLD[i:j] + [""]


out = OLD[:next(i for i, line in enumerate(OLD) if line.startswith("## Family:"))]
for fam in ("barriers", "signage", "buildings", "venues", "structures"):
    st = stats(fam)
    head = "## Family: %s (`art/env/%s.blend`)" % (fam, fam)
    if st is None:
        out += kept(head, "## ")
        continue
    out += [head, ""]
    for k, v in st.items():
        out += ["### %s" % k, "",
                "- **File:** `game/env/hd/%s.glb`" % k,
                "- **Size (X along track, Y depth, Z height in Blender):** %.2f x %.2f x %.2f m" % tuple(v["dims"]),
                "- **Triangles:** LOD0 %d, LOD1 %d, LOD2 %d" % tuple(v["tris"]),
                "- **Materials and textures:** " + "; ".join("`%s` (%s)" % (m, TEXSIZE.get(m, "")) for m in v["materials"]),
                "- **Pivot:** %s" % v["info"].get("pivot", ""),
                "- **Tiling:** %s" % v["info"].get("tile", "")]
        if "brand" in v["info"]:
            out.append("- **Graphic:** fictional brand %s" % v["info"]["brand"])
        sp = ["`%s` (collision, %d triangles)" % (v["col"], v["col_tris"])] if v["col"] else []
        sp += ["`%s` (%d triangles)" % (n, t) for n, t in v["extras"].items()]
        out += ["- **Special meshes:** " + ", ".join(sp), ""]
while out and not out[-1]:
    out.pop()
open(ASSETS, "w").write("\n".join(out) + "\n")
