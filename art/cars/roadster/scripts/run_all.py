import sys, importlib
D = '/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/roadster'
if D + '/scripts' not in sys.path:
    sys.path.insert(0, D + '/scripts')
import rd_common, rd_body, rd_wheels, rd_details, rd_interior, rd_split, rd_preview
MODS = [rd_common, rd_body, rd_wheels, rd_details, rd_interior, rd_split, rd_preview]


def reload_all():
    for m in MODS:
        importlib.reload(m)


def shots(views, tag='wip'):
    for v in views:
        rd_preview.shot(v, D + '/renders/' + tag + '_' + v + '.jpg', res=(1500, 750) if v in ('side', 'side_r') else (1200, 800))


def build():
    import bpy
    for o in list(bpy.data.collections['car'].objects) if 'car' in bpy.data.collections else []:
        bpy.data.objects.remove(o, do_unlink=True)
    rd_body.build_body(2)
    rd_wheels.build_wheels()
    rd_details.build_front()
    rd_details.side_seams()
    rd_details.build_rear()
    rd_details.build_wing()
    rd_interior.build_interior()
    rd_interior.build_rocket()
    rd_split.split_panels()
