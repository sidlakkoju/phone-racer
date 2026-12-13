import sys, os, importlib
from pathlib import Path
D = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if D + '/scripts' not in sys.path:
    sys.path.insert(0, D + '/scripts')
if str(Path(D).parent) not in sys.path:
    sys.path.insert(0, str(Path(D).parent))
import wheel_wells
import rd_common, rd_lines, rd_body, rd_body2, rd_wheels, rd_details, rd_ends, rd_rear, rd_under, rd_interior, rd_cabin, rd_split, rd_preview, rd_scale
MODS = [wheel_wells, rd_common, rd_lines, rd_body, rd_body2, rd_wheels, rd_details, rd_ends, rd_rear, rd_under, rd_interior, rd_cabin, rd_split, rd_preview, rd_scale]


def reload_all():
    for m in MODS:
        importlib.reload(m)


def shots(views, tag='wip'):
    for v in views:
        rd_preview.shot(v, D + '/renders/' + tag + '_' + v + '.jpg', res=(1500, 750) if v in ('side', 'side_r') else (1200, 800))


def build():
    import bpy
    if 'car' in bpy.data.collections:
        for o in list(bpy.data.collections['car'].objects):
            bpy.data.objects.remove(o, do_unlink=True)
    rd_body2.build()
    rd_wheels.build_wheels()
    rd_ends.build_front()
    rd_rear.build_rear()
    rd_under.build_under()
    rd_under.build_powertrain()
    rd_cabin.build_cabin()
    rd_interior.build_rocket()
    rd_ends.hinges()
    rd_scale.apply()
    wheel_wells.fit(roadster=True)
