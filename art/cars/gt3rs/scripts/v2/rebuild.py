import bpy, importlib, traceback, sys, json
import bl_build, bodygen, parts2, geo, cam as C
S="/private/tmp/claude-501/-Users-siddharthlakkoju-Documents-Code/e72b1944-d997-4753-8c97-bcec4f92ddac/scratchpad"
def build(parts=True):
    for m in (geo, bl_build, bodygen): importlib.reload(m)
    res=bodygen.build()
    importlib.reload(parts2); parts2.BG=bodygen
    if parts: parts2.build_all()
    return res
def renders(views=('side','front','rear','high','heck'), engine='BLENDER_EEVEE'):
    importlib.reload(C)
    bl_build.setup_cams()
    cams=C.load_cams()
    for o in bpy.data.objects:
        if o.name=='ground': o.hide_render=True
    for k in views:
        c=cams[k]
        bl_build.render('refcam_'+k, S+'/r_%s.png'%k, w=c.w//2, h=c.h//2, engine=engine)
def sils(views=('side','front','rear','high','heck')):
    cams=C.load_cams()
    for k in views:
        c=cams[k]
        bl_build.silhouette('refcam_'+k, S+'/sil_%s.png'%k, w=c.w//2, h=c.h//2)
def run(views=('side','front','rear','high','heck'), parts=True):
    res=build(parts); renders(views); return res
