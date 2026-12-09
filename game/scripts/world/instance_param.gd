class_name InstanceParam
## Per-object shader values (lamp colours, glare strength, which flag is printed).
##
## Forward+ keeps them as instance uniforms. The Compatibility renderer (the web
## version) reserves 16 slots of one small buffer for every object that has any
## instance uniform, which runs out at 256 objects, or 64 in Safari. There the
## shaders declare these values as plain uniforms instead, and each object gets its
## own copy of its material to hold them.


static func compat() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## Sets `name` on `gi` alone, whichever renderer is running.
static func put(gi: GeometryInstance3D, name: StringName, value: Variant) -> void:
	if not compat():
		gi.set_instance_shader_parameter(name, value)
		return
	var m := own_material(gi)
	if m != null:
		m.set_shader_parameter(name, value)


## The object's own ShaderMaterial on Compatibility, copied from its override or its
## mesh's first surface the first time it is asked for.
static func own_material(gi: GeometryInstance3D) -> ShaderMaterial:
	if gi.has_meta(&"own_material"):
		return gi.material_override as ShaderMaterial
	var src: Material = gi.material_override
	if src == null and gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null:
		var mi := gi as MeshInstance3D
		src = mi.get_surface_override_material(0)
		if src == null:
			src = mi.mesh.surface_get_material(0)
	if not src is ShaderMaterial:
		return null
	var copy := src.duplicate() as ShaderMaterial
	gi.material_override = copy
	gi.set_meta(&"own_material", true)
	return copy
