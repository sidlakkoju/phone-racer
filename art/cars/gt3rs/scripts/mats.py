import bpy
import common
from common import *


def P(name, color, metallic=0.0, rough=0.5, coat=0.0, alpha=1.0, emission=None, transmission=0.0):
    m = mat(name)
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = rough
    b.inputs["Coat Weight"].default_value = coat
    b.inputs["Coat Roughness"].default_value = 0.03
    b.inputs["Alpha"].default_value = alpha
    if emission:
        b.inputs["Emission Color"].default_value = (*emission[:3], 1)
        b.inputs["Emission Strength"].default_value = emission[3]
    if alpha < 1.0:
        try:
            m.surface_render_method = "BLENDED"
        except Exception:
            pass
    return m


PAINTS = {"gt_silver": ((0.36, 0.37, 0.38), 0.9, 0.34), "guards_red": ((0.60, 0.012, 0.01), 0.0, 0.35),
          "python_green": ((0.02, 0.33, 0.07), 0.0, 0.35), "shark_blue": ((0.0, 0.16, 0.50), 0.0, 0.35)}


def paint(name="gt_silver"):
    c, m, r = PAINTS[name]
    P("paint", c, m, r, coat=1.0)


def basic():
    paint()
    P("carbon", (0.025, 0.025, 0.028), 0.0, 0.3, coat=0.6)
    P("trim_black", (0.012, 0.012, 0.012), 0.0, 0.55)
    P("glass", (0.05, 0.06, 0.065), 0.0, 0.03, alpha=0.30)
    P("lens", (0.8, 0.8, 0.8), 0.0, 0.03, alpha=0.25)
    P("rubber", (0.02, 0.02, 0.02), 0.0, 0.8)
    P("rim", (0.015, 0.015, 0.016), 0.6, 0.38, coat=0.3)
    P("disc", (0.35, 0.35, 0.36), 1.0, 0.35)
    P("caliper", (0.55, 0.01, 0.01), 0.0, 0.3, coat=0.8)
    P("chrome", (0.8, 0.8, 0.8), 1.0, 0.08)
    P("ground", (0.6, 0.6, 0.6), 0.0, 0.5)
    P("alcantara", (0.022, 0.022, 0.024), 0.0, 0.95)
    P("accent", (0.55, 0.02, 0.015), 0.0, 0.6)
    P("screen", (0.01, 0.01, 0.012), 0.0, 0.1, emission=(0.25, 0.3, 0.4, 0.6))
    lights()
    P("cut", (1, 0, 1))
    P("cap", (0, 1, 1))


def lights():
    m = mat("lights")
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    a = nt.nodes.get("Col") or nt.nodes.new("ShaderNodeVertexColor")
    a.name = "Col"
    a.layer_name = "Col"
    nt.links.new(a.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(a.outputs["Color"], b.inputs["Emission Color"])
    b.inputs["Emission Strength"].default_value = 2.0
    b.inputs["Roughness"].default_value = 0.2
