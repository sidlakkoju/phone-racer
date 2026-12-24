class_name CarModel
extends Node3D

# Loaded by path rather than by class name: a checkout that pulls a new class
# without reopening the editor has a stale class cache, and a missing name here
# stops every car from getting a model.
const Actuators := preload("res://scripts/car/car_actuators.gd")
const Finish := preload("res://scripts/car/car_finish.gd")
const Shadow := preload("res://scripts/car/car_shadow.gd")
const Suspension := preload("res://scripts/car/roadster_suspension.gd")
const WHEEL_KEYS := ["fl", "fr", "rl", "rr"]
# Hub travel relative to the wheel openings in art/cars/wheel_wells.py.
# These are visual limits only, independent of the simulated bump stops.
const DROOP := 0.075
const STEERING_RATIO := 13.0
const BRAKE_ON := 0.15
const TACH_MODEL_RPM := 5046.0
const TACH_DEG_PER_RPM := 0.0233
const TACH_MAX_RPM := 10200.0
const NEEDLE_FREQ := 55.0
const NEEDLE_DAMPING := 0.6
const READOUT_OFFSET := Vector3(-0.0016, 0.0025, 0.0187)
const READOUT_SIZE := Vector2(0.0245, 0.0092)
const REACH_FADE := 0.15
const LOD_BIAS_OTHER := 0.5
const CABIN_PARTS := ["interior", "steering", "tach", "seat_", "dash", "screen", "door_card", "copv_cabin"]
const SMALL_PARTS := ["branding", "caliper_", "disc_", "thruster_", "fan_", "copv_trunk", "plumbing", "wing_arm", "wing_knuckle", "wing_clevis", "wing_pushrod", "aero_vane", "aero_blade"]
const UNDER_PARTS := ["body_under", "drive_unit", "battery_pack", "skirt"]

static var _faded := {}

var scene: Node3D
var rest_y: float
var bump: Vector2
var paint_material: StandardMaterial3D
var matte_paint := false
var _roadster_paint: StandardMaterial3D
var _ano_white: Color
var _gt3rs_white: Color
var brake_material: StandardMaterial3D
var reverse_material: StandardMaterial3D
var tail_material: StandardMaterial3D
var head_material: StandardMaterial3D
# Daytime running light strip (light_bar_*), driven by CarLights.
var drl_material: StandardMaterial3D
var steering_wheel: Node3D
var tach_needle: Node3D
var needle_rpm := 0.0
var readout: Label3D
var actuators: Actuators
var suspension: Suspension
var _steering_rest: Transform3D
var _steering_axis := Vector3.FORWARD
# Half the lock-to-lock turn of a steer-by-wire yoke, from the model's
# lock_to_lock_deg extra; 0 keeps the mechanical STEERING_RATIO rule.
var _yoke_half := 0.0
var _yoke := 0.0
var _steer_smoothing := 0.035
var _tach_rest: Transform3D
var _tach_axis := Vector3.UP
var _needle_vel := 0.0
var _readout_key := -1
var interior_view := false
var _brake_lit := -1
var _reverse_lit := -1
var _screen: MeshInstance3D
var _instruments: SubViewport
var _cabin: Array[MeshInstance3D] = []
var _cabin_reach := PackedFloat32Array()
var _glass: Array[MeshInstance3D] = []
# The web's paint coat (car_finish.gd): wanted on the watched car, and on now.
var _coat_watched := true
var _coated := true
# The web's glass, as [mesh, surface, web glass, the material it replaced], and
# whether the night has put the replaced ones back.
var _web_glass: Array = []
var _web_night := false
var _shadow: Shadow


func build(def: CarDefinition, tuning: CarTuning, wheels: Array, paint: Color, solid_shadow: bool) -> void:
	scene = def.model_scene().instantiate() as Node3D
	scene.position = def.model_offset
	add_child(scene)
	apply_trim(scene, def.trim)
	actuators = Actuators.new()
	actuators.build(scene)
	# The shell is authored at factory ride height. A soft spring's theoretical
	# sag can be greater than the entire car's ground clearance.
	rest_y = def.factory_tuning.ground_offset()
	bump = Vector2(0.020 if def.id == "roadster" else 0.014, 0.016)
	position.y = rest_y
	for i in 4:
		var w = wheels[i]
		var key: String = WHEEL_KEYS[i]
		var hub := _find(scene, "wheel_" + key)
		var centre := hub.global_position if hub != null else Vector3.ZERO
		for prefix in ["wheel_", "disc_", "branding_wheel_"]:
			var n := _find(scene, prefix + key)
			if n != null:
				_attach(n, w.spinner, centre)
		if not Car.Rims.options(def.id).is_empty():
			Car.Rims.prepare(w)
		var caliper := _find(scene, "caliper_" + key)
		if caliper != null:
			_attach(caliper, w.steered, centre)
			if def.id == "gt3rs" and scene.scene_file_path != def.detailed_model_path:
				# The lightweight model's brakes intersect the backs of the
				# factory spokes, especially in the deeper rear dish.
				var inset := (0.034 if w.front else 0.062) * (1.0 if w.left else -1.0)
				caliper.position.x += inset
				w.spinner.get_node("disc_" + key).position.x += inset
	steering_wheel = _find(scene, "steering_wheel")
	if steering_wheel != null:
		_steering_rest = steering_wheel.transform
		_steering_axis = _thin_axis(steering_wheel)
		if _steering_axis.z < 0.0:
			_steering_axis = -_steering_axis
		read_steering_lock()
	_steer_smoothing = tuning.steer_smoothing
	tach_needle = _find(scene, "tach_needle")
	if tach_needle != null:
		_tach_rest = tach_needle.transform
		_tach_axis = _tach_rest.basis.y.normalized()
	if not def.show_branding:
		for n in _find_all(scene, "branding"):
			n.visible = false
	if def.id == "roadster":
		suspension = Suspension.new()
		add_child(suspension)
		for w: Car.Wheel in wheels:
			suspension.pose(w, w.pivot.position - position)
		_ano_white = def.paint(0)
		_screen = _find(scene, "screen") as MeshInstance3D
	elif def.id == "gt3rs":
		_gt3rs_white = def.paint(def.default_paint)
		_screen = _find(scene, "screen_gt3rs") as MeshInstance3D
	if tach_needle != null and _screen == null:
		_build_readout()
	_setup_materials(paint, def.id == "roadster")
	_setup_visibility()
	if solid_shadow:
		_shadow = Shadow.new()
		if not _shadow.setup(self, def, wheels):
			_shadow = null


func read_steering_lock() -> void:
	var extras = steering_wheel.get_meta("extras", {})
	_yoke_half = deg_to_rad(float(extras.get("lock_to_lock_deg", 0.0)) * 0.5) if extras is Dictionary else 0.0


func set_paint(color: Color) -> void:
	if paint_material == null:
		return
	paint_material.albedo_color = color
	if _roadster_paint == null:
		# Match the desktop lacquer's solid White on the portable renderers.
		paint_material.metallic = 0.06 if color.is_equal_approx(_gt3rs_white) else 0.6
		return
	# A single per-car material backs every panel, including moving ones.
	# Restore the imported finish when switching away from Ano White.
	matte_paint = color.is_equal_approx(_ano_white)
	paint_material.metallic = 0.0 if matte_paint else _roadster_paint.metallic
	paint_material.metallic_specular = 0.32 if matte_paint else _roadster_paint.metallic_specular
	paint_material.roughness = 0.67 if matte_paint else _roadster_paint.roughness
	paint_material.clearcoat_enabled = not matte_paint and _roadster_paint.clearcoat_enabled
	if Finish.active():
		if matte_paint:
			paint_material.next_pass = null
		else:
			Finish.set_coat(paint_material, _coated)


func set_interior_view(on: bool, car: Car) -> void:
	if on == interior_view:
		return
	interior_view = on
	if _shadow != null:
		_shadow.set_interior(on)
	for i in _cabin.size():
		var mi := _cabin[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if on:
			mi.visibility_range_end = 0.0
			_fade_materials(mi, 0.0, 0.0)
		else:
			_reach(mi)
	for mi in _glass:
		mi.visible = not on
	# The cabin loop above restores the base material when leaving the car.
	if _instruments != null:
		_instruments.queue_free()
		_instruments = null
	if on and _screen != null:
		if car.definition.id == "gt3rs":
			_instruments = preload("res://scripts/car/gt3rs_display.gd").new().attach(car, _screen)
		else:
			_instruments = preload("res://scripts/car/roadster_display.gd").new().attach(car, _screen)


func update(car: Car, delta: float) -> void:
	sync_finish()
	var braking := (1 if car.input_brake > BRAKE_ON else 0) + (2 if CarLights.on else 0)
	if braking != _brake_lit and brake_material != null:
		_brake_lit = braking
		brake_material.emission_energy_multiplier = (30.0 if CarLights.on else 10.0) if braking % 2 == 1 else 0.0
	var reversing := 1 if car.gear < 0 else 0
	if reversing != _reverse_lit and reverse_material != null:
		_reverse_lit = reversing
		reverse_material.emission_energy_multiplier = 4.0 if reversing == 1 else 0.0
	actuators.update(car, delta)
	if steering_wheel != null:
		var angle := -car.steer_angle * STEERING_RATIO
		if _yoke_half > 0.0:
			# Steer-by-wire: the yoke follows the driver's input, not the road
			# wheels, so speed-dependent lock and countersteer assist don't turn it.
			var want := -clampf(car.input_steer, -1.0, 1.0) * _yoke_half
			_yoke = want if delta <= 0.0 else lerpf(_yoke, want, 1.0 - exp(-delta / maxf(_steer_smoothing, 0.001)))
			angle = _yoke
		steering_wheel.transform = Transform3D(Basis(_steering_axis, angle) * _steering_rest.basis, _steering_rest.origin)
	if tach_needle != null:
		_update_needle(car.engine_rpm, delta)
	if readout != null:
		_update_readout(car)


func _build_readout() -> void:
	var b := _tach_rest.basis.orthonormalized()
	var face := Basis(b.x, -b.z, b.y)
	var xf := Transform3D(face, _tach_rest.origin + b * READOUT_OFFSET)
	var parent := tach_needle.get_parent()
	var back := MeshInstance3D.new()
	back.name = "tach_readout_back"
	var quad := QuadMesh.new()
	quad.size = READOUT_SIZE
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = Color(0.015, 0.016, 0.02)
	quad.material = dark
	back.mesh = quad
	back.transform = xf
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(back)
	readout = Label3D.new()
	readout.name = "tach_readout"
	readout.transform = xf.translated_local(Vector3(0, 0, 0.0004))
	readout.pixel_size = 0.00005
	readout.font = Graphite.display()
	readout.font_size = 128
	readout.outline_size = 0
	readout.modulate = Color(0.9, 0.92, 0.95)
	readout.shaded = false
	readout.double_sided = false
	readout.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	readout.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	readout.text = ""
	parent.add_child(readout)
	for n in [back, readout]:
		n.set_meta("gfx_reach", 45.0)
		_reach(n)


func _update_readout(car: Car) -> void:
	if not interior_view:
		if _readout_key != -2:
			_readout_key = -2
			readout.text = ""
		return
	var shown := int(roundf(SpeedUnits.from_mps(absf(car.speed))))
	var key := (shown * 16 + clampi(car.gear + 1, 0, 15)) * 2 + int(SpeedUnits.metric)
	if key == _readout_key:
		return
	_readout_key = key
	readout.text = "%s   %d" % ["R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear)), shown]


func _update_needle(rpm: float, delta: float) -> void:
	var want := clampf(rpm, 0.0, TACH_MAX_RPM)
	if delta <= 0.0:
		needle_rpm = want
		_needle_vel = 0.0
	else:
		var accel := NEEDLE_FREQ * NEEDLE_FREQ * (want - needle_rpm) - 2.0 * NEEDLE_DAMPING * NEEDLE_FREQ * _needle_vel
		_needle_vel += accel * delta
		needle_rpm = clampf(needle_rpm + _needle_vel * delta, 0.0, TACH_MAX_RPM)
	var angle := -deg_to_rad((needle_rpm - TACH_MODEL_RPM) * TACH_DEG_PER_RPM)
	tach_needle.transform = Transform3D(Basis(_tach_axis, angle) * _tach_rest.basis, _tach_rest.origin)


static func apply_trim(root: Node, trim: String) -> void:
	for n in root.find_children("*", "Node3D", true, false):
		var extras = n.get_meta("extras", {})
		if extras is Dictionary and extras.has("trim"):
			(n as Node3D).visible = String(extras["trim"]) == trim


func _attach(n: Node3D, parent: Node3D, centre: Vector3) -> void:
	var basis := n.global_transform.basis
	var inv := parent.global_transform.basis.inverse()
	var offset := inv * (n.global_position - centre)
	n.get_parent().remove_child(n)
	parent.add_child(n)
	n.transform = Transform3D(inv * basis, offset)


func _setup_materials(paint: Color, roadster: bool) -> void:
	for mi in _meshes(scene):
		# Identify the windows to hide in the cockpit before changing the
		# exterior roof finish. The interior has its own tinted skylights.
		if String(mi.name).begins_with("glass") and _all_glass(mi):
			_glass.append(mi)
		var light := _light_kind(mi)
		if String(mi.name).begins_with("light_bar"):
			for s in mi.mesh.get_surface_count():
				var base := mi.get_active_material(s) as StandardMaterial3D
				if base != null:
					if drl_material == null:
						drl_material = _lamp(base, Color(0.92, 0.94, 0.97), Color(0.93, 0.96, 1.0), 0.0)
					mi.set_surface_override_material(s, drl_material)
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as StandardMaterial3D
			if m == null:
				continue
			var key := m.resource_name.to_lower()
			if key.begins_with("paint"):
				if paint_material == null:
					paint_material = m.duplicate() as StandardMaterial3D
					if roadster:
						_roadster_paint = m
					else:
						# Legacy models rely on the original shared paint defaults.
						paint_material.roughness = 0.32
						paint_material.clearcoat_enabled = true
						paint_material.clearcoat = 1.0
						paint_material.clearcoat_roughness = 0.04
					if Finish.active():
						Finish.paint(paint_material)
					set_paint(paint)
				mi.set_surface_override_material(s, paint_material)
			elif key.begins_with("glass") and m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				# The hatch glass extends over the cabin and meets the fixed roof.
				var roof := roadster and key == "glass" and mi.name in [&"glass", &"glass_trunk"]
				var glass := Finish.glass(m, roof)
				mi.set_surface_override_material(s, glass)
				if Finish.active():
					_web_glass.append([mi, s, Finish.glass(m, roof, true), glass])
			elif key.begins_with("light") and light != "":
				mi.set_surface_override_material(s, _light_material(light, m))
	if Finish.active():
		_update_finish()


func _light_kind(mi: MeshInstance3D) -> String:
	for kind in ["light_brake", "light_reverse", "light_tail", "light_head"]:
		if String(mi.name).begins_with(kind):
			return kind
	return ""


func _light_material(kind: String, base: StandardMaterial3D) -> StandardMaterial3D:
	match kind:
		"light_brake":
			if brake_material == null:
				brake_material = _lamp(base, Color(0.45, 0.02, 0.02), Color(1.0, 0.03, 0.015), 0.0)
			return brake_material
		"light_reverse":
			if reverse_material == null:
				reverse_material = _lamp(base, Color(0.6, 0.6, 0.6), Color(1.0, 1.0, 0.95), 0.0)
			return reverse_material
		"light_tail":
			if tail_material == null:
				tail_material = _lamp(base, Color(0.5, 0.02, 0.02), Color(1.0, 0.05, 0.03), 1.6)
			return tail_material
		_:
			if head_material == null:
				head_material = _lamp(base, Color(0.9, 0.92, 0.95), Color(1.0, 0.98, 0.92), 2.5)
			return head_material


func _lamp(base: StandardMaterial3D, albedo: Color, glow: Color, energy: float) -> StandardMaterial3D:
	var m := base.duplicate() as StandardMaterial3D
	m.albedo_color = albedo
	m.emission_enabled = true
	m.emission = glow
	m.emission_energy_multiplier = energy
	m.roughness = 0.2
	return m


func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			out.append(mi)
	return out


func _find(root: Node, prefix: String) -> Node3D:
	var all := _find_all(root, prefix)
	return all[0] if not all.is_empty() else null


func _find_all(root: Node, prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n in root.find_children(prefix + "*", "Node3D", true, false):
		out.append(n as Node3D)
	return out


func _thin_axis(n: Node3D) -> Vector3:
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null:
		return n.transform.basis.z.normalized()
	var size := mi.mesh.get_aabb().size
	var local := Vector3.RIGHT
	if size.y <= size.x and size.y <= size.z:
		local = Vector3.UP
	elif size.z <= size.x and size.z <= size.y:
		local = Vector3.BACK
	return (n.transform.basis * local).normalized()


func _setup_visibility() -> void:
	for mi in _meshes(scene):
		var n := String(mi.name)
		var cabin := _named(n, CABIN_PARTS)
		var small := _named(n, SMALL_PARTS)
		var under := _named(n, UNDER_PARTS)
		if cabin or small or under or n.begins_with("glass") or n.begins_with("light_"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var reach := 0.0
		if cabin:
			reach = 45.0
		elif small:
			reach = 70.0
		elif under or n.begins_with("light_reverse"):
			reach = 120.0
		if cabin and not n.begins_with("tach"):
			_cabin.append(mi)
			_cabin_reach.append(reach)
		if reach > 0.0:
			mi.set_meta("gfx_reach", reach)
			_reach(mi)
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


static func _all_glass(mi: MeshInstance3D) -> bool:
	for s in mi.mesh.get_surface_count():
		var m := mi.get_active_material(s) as BaseMaterial3D
		if m == null or m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
	return true


static func _named(n: String, prefixes: Array) -> bool:
	for p: String in prefixes:
		if n.begins_with(p):
			return true
	return false


func apply_graphics(watched := true) -> void:
	for n in find_children("*", "GeometryInstance3D", true, false):
		if n.has_meta("gfx_reach") and not (interior_view and n is MeshInstance3D and _cabin.has(n)):
			_reach(n as GeometryInstance3D)
		(n as GeometryInstance3D).lod_bias = 1.0 if watched else LOD_BIAS_OTHER
	_coat_watched = watched
	if Finish.active():
		_update_finish()


## Switches the web's coat and glass as the lighting changes. Runs every frame,
## from update() or, for a parked car, from Car.animate_parked().
func sync_finish() -> void:
	if Finish.active() and (_web_night != Graphics.flood or _coated != (_coat_watched and not Graphics.flood)):
		_update_finish()


# The night keeps the paint and glass the web had without them: under
# floodlights the coat only darkens the paint against the desktop's, and the
# paint's own clearcoat matches it there.
func _update_finish() -> void:
	# Rain also switches the headlights on. Keep reflecting its bright sky.
	_web_night = Graphics.flood
	_coated = _coat_watched and not _web_night
	if paint_material != null and not matte_paint:
		Finish.set_coat(paint_material, _coated)
	for g in _web_glass:
		_set_surface(g[0], g[1], g[3] if _web_night else g[2])


# Sets a surface's own material, and the one its distance fade starts from.
func _set_surface(mi: MeshInstance3D, s: int, m: Material) -> void:
	mi.set_surface_override_material(s, m)
	if not mi.has_meta("gfx_base"):
		return
	var bases: Array = mi.get_meta("gfx_base")
	bases[s] = m
	if mi.has_meta("gfx_reach") and not (interior_view and _cabin.has(mi)):
		_reach(mi)
	else:
		_fade_materials(mi, 0.0, 0.0)


func _reach(g: GeometryInstance3D) -> void:
	var r: float = g.get_meta("gfx_reach") * Graphics.settings.lod_scale
	var mi := g as MeshInstance3D
	if mi == null or not Graphics.settings.lod_fade:
		g.visibility_range_end = r
		g.visibility_range_end_margin = r * 0.1
		if mi != null:
			_fade_materials(mi, 0.0, 0.0)
		return
	var m := r * REACH_FADE
	g.visibility_range_end = r + m
	g.visibility_range_end_margin = 0.0
	_fade_materials(mi, r - m, r + m)


func _fade_materials(mi: MeshInstance3D, near: float, far: float) -> void:
	if not mi.has_meta("gfx_base"):
		var bases: Array[Material] = []
		for s in mi.mesh.get_surface_count():
			bases.append(mi.get_surface_override_material(s))
		mi.set_meta("gfx_base", bases)
	var bases: Array = mi.get_meta("gfx_base")
	for s in mi.mesh.get_surface_count():
		var own: Material = bases[s]
		var base := (own if own != null else mi.mesh.surface_get_material(s)) as StandardMaterial3D
		if far <= 0.0 or base == null or base in [paint_material, brake_material, reverse_material, tail_material, head_material, drl_material]:
			mi.set_surface_override_material(s, own)
			continue
		var key := "%d|%.2f|%.2f" % [base.get_instance_id(), near, far]
		if not _faded.has(key):
			var copy := base.duplicate() as StandardMaterial3D
			copy.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_OBJECT_DITHER
			copy.distance_fade_max_distance = near
			copy.distance_fade_min_distance = far
			_faded[key] = copy
		mi.set_surface_override_material(s, _faded[key])
