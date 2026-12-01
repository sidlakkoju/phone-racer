import re

VARIANT_DROP = ("antichrome_end", "exhausttip_3_chrome", "dash_noclock", "needle_tacho_TwiXeR", "halfshaft_e_", "muffler_custom", "exhaust_TT", "intake_TT",
                "chrome_dash_accessories", "shifter_base_M", "shifter_boot_M", "shifter_knob_M", "clutchpedal", "glass_int", "parkingbrake_1", "symbols_1.003_0", "dash_clock_TwiXeR_992_glass")

WINDOWS = ("windshield", "doorglass_L_tint", "doorglass_R_tint", "quarterglass_L", "quarterglass_R_tint", "backlight_tint")

INTERIOR_STEMS = ("dash_9000", "dash_clock", "seat_FL", "seat_FR", "seats_R", "doorpanel_L_antichrome", "doorpanel_R_antichrome", "shifter_A", "brakepedal", "gaspedal",
                  "signalstalk", "needle_tacho_9000", "gauges_screen", "black_dash_accessories")
BODY_GT3RS_EXTERIOR = ("carPaint.003", "blackGlass.001", "rubbertrim.004", "plastic_mgl_060606FF.001", "metal_radiator.002")


def parse(name):
    if name.startswith("Object_4"):
        return "tyre", "rubber"
    if name.startswith("amdb11"):
        m = re.match(r"amdb11_brakedisc_FR\.\d+_amdb11_(.+?)\.\d+_0", name)
        return "brake", m.group(1)
    n = name[len("TwiXeR_992_"):] if name.startswith("TwiXeR_992_") else name
    n = re.sub(r"_0$", "", n)
    k = n.rfind("_TwiXeR_992")
    if k < 0:
        m = re.match(r"(dash_9000)_(parkingbrake_1\.\d+)", n)
        return (m.group(1), m.group(2)) if m else (n, "")
    stem, tok = n[:k], n[k + len("_TwiXeR_992"):]
    tok = tok[1:] if tok.startswith("_") else ("chassis" if tok.startswith(".") else tok)
    stem = re.sub(r"\.\d+$", "", stem) if stem.startswith("gt3rs_style_1") else stem
    return stem, tok


def dropped(name):
    return any(v in name for v in VARIANT_DROP)


def rig(stem, tok, images=()):
    if stem == "tyre" or stem.startswith("gt3rs_style_1"):
        return "wheel"
    if stem == "brake":
        return {"brake": "disc", "misc": "disc", "caliper": "caliper", "misc_chrome": "brakemisc"}[tok]
    if stem == "steer_3":
        return "branding_steering" if tok.startswith("ID06_stitch_001") or tok.startswith("symbols") else "steering_wheel"
    if "CSR2_Badge" in tok or "hoodbadge" in tok or (stem == "gt3rs_bumper_R" and tok.startswith("antichrome")):
        return "branding"
    if tok.startswith("symbols") or tok.startswith("gauges_9000") or tok.startswith("gauges_screen"):
        return "branding_interior" if images and any(i in images for i in ("Image_3", "Image_7", "Image_11")) else "interior"
    if stem == "gt3rs_carbon_Wing":
        return "wing_flap" if tok.startswith("carbon_roof") else "wing_main"
    if stem in ("gt3rs_left_leg", "gt3rs_right_leg"):
        return "wing_main"
    if stem in WINDOWS or stem.startswith("headlightglass") or stem == "fascia_glass" or tok.startswith("glass.002"):
        return "glass"
    if tok.startswith("headlight_high") or (stem.startswith("headlight_") and tok.startswith("headlight_1")) or tok.startswith("signal_L_bumper"):
        return "light_head"
    if tok.startswith("taillight_running"):
        return "light_tail"
    if tok.startswith("brakelight_1"):
        return "light_brake"
    if stem == "gt3rs_bumper_R" and tok.startswith("red"):
        return "reflector"
    if tok == "chassis" or tok.startswith("engine"):
        return "body_under"
    if stem in INTERIOR_STEMS:
        return "interior"
    if stem == "body_gt3rs":
        return "body" if tok in BODY_GT3RS_EXTERIOR else "interior"
    return "body"


def material(stem, tok, images):
    t = tok
    if stem == "tyre":
        return "rubber"
    if stem == "brake":
        return {"brake": "disc", "misc": "disc", "caliper": "caliper", "misc_chrome": "trim_black"}[t]
    if t.startswith("wheels_chrome"):
        return "rim"
    if t.startswith("GT3RS_black"):
        return "rim"
    if "hoodbadge" in t or t.startswith("ID06_stitch_001") and "rearseats" not in t:
        return "decals"
    if t.startswith("symbols") or t.startswith("gauges_9000") or t.startswith("gauges_screen"):
        if "Image_3" in images:
            return "symbols"
        if "Image_7" in images or "Image_11" in images:
            return "gauges"
        return "trim_black"
    if "CSR2_Badge" in t or (stem == "gt3rs_bumper_R" and t.startswith("antichrome")):
        return "chrome_dark"
    if t.startswith("carPaint.003"):
        return "carbon" if stem == "gt3rs_carbon_Wing" else "paint"
    if t.startswith("carbon_roof"):
        return "carbon"
    if t.startswith("metal_radiator"):
        return "mesh"
    if t.startswith("glass.004"):
        return "glass" if stem in WINDOWS else "lens"
    if t.startswith("glass.002") or t.startswith("antichrome.002"):
        return "lens"
    if t.startswith("headlight_high") or t.startswith("headlight_1") or t.startswith("signal_L_bumper") or t.startswith("taillight_running") or t.startswith("brakelight_1"):
        return "lights"
    if t.startswith("headlight.001"):
        return "chrome"
    if t.startswith("red.001"):
        return "lens_red"
    if t.startswith("led_lights") or t.startswith("exhausttip_antichrome") or t.startswith("rubbertrim.006"):
        return "chrome_dark"
    if t == "chassis" or t.startswith("engine"):
        return "chassis"
    if t.startswith("blackGlass") or t.startswith("chrome.003"):
        return "trim_gloss"
    if t.startswith("mirror") or t.startswith("int_chrome") or t.startswith("ID10_chrome") or t.startswith("gauges_chrome") or t.startswith("dash_clock_1") or t.startswith("chrome.002"):
        return "chrome"
    if t.startswith("ID05_leather_coarse_mgl|shifterassy") or t.startswith("ID05_leather_coarse_mgl_171717FF") or t.startswith("ID03_stitch_001|vents_a.003"):
        return "chrome_dark"
    if t.startswith("ID08_fabric_002_FFFFFFFF.003"):
        return "chrome"
    if t.startswith("seat_leather_2") or t.startswith("ID08_fabric_002_B60000FF") or t.startswith("ID03_stitch_001_111111FF") or t.startswith("ID08_fabric_002|centerconsole") or t.startswith("red.002"):
        return "accent"
    if t.startswith("seat_leather") or t.startswith("upper_leather") or t.startswith("ID02_leather") or t.startswith("ID05_leather_coarse_mgl_FFFFFFFF") or t.startswith("carpet") or t.startswith("roof_alc") \
            or t.startswith("Interior_D") or t.startswith("ID08_fabric_002") or t.startswith("ID06_stitch_001|rearseats") or t.startswith("seatbelt"):
        return "leather"
    return "trim_black"
