class_name CrossingSigns
extends RefCounted

## Printed panels on the two outward faces of a crossing. One material for the
## whole course. UV2 holds the row in the trackside signage atlas and the aspect
## ratio of the complete panel, so the lettering spans all of its bent sections.
const BRANDS := [3, 1, 2, 0, 4, 5] # Signage atlas rows for the featured and supporting sponsors.
const DECK_HALF := TrackStructures.DECK_HALF
const SHADER := "res://scripts/world/crossing_sign.gdshader"

var material := ShaderMaterial.new()
var _seed: int
var _next_face := 0
var _badge: Badge


func _init(track: RaceTrack) -> void:
	_seed = track.layout_hash()
	material.shader = Graphics.shader(SHADER, not Graphics.flood)
	material.set_shader_parameter("signage", load("res://env/hd/textures/signage_albedo.jpg"))
	material.set_shader_parameter("weather", preload("res://env/surfaces/noise.webp"))
	if not UserTracks.is_user_id(track.built_id):
		return
	# All the panels share a single print of the saved course. There is no
	# per-frame drawing, including when the track is being built off tree.
	var vp := SubViewport.new()
	vp.name = "CourseBadge"
	vp.size = Vector2i(1024, 256)
	vp.disable_3d = true
	vp.gui_disable_input = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	track.add_child(vp)
	_badge = Badge.new()
	_badge.size = Vector2(vp.size)
	_badge.route = TrackCatalog.outline(track.built_id)
	vp.add_child(_badge)
	set_title(TrackCatalog.display_name(track.built_id))
	material.set_shader_parameter("course", vp.get_texture())
	material.set_shader_parameter("named", true)


func set_lighting(preset: SkyPreset) -> void:
	material.shader = Graphics.shader(SHADER, not Graphics.flood)
	material.set_shader_parameter("wet", preset.key == "rain")


func set_title(title: String) -> void:
	if _badge != null:
		_badge.title = title
		_badge.queue_redraw()
		(_badge.get_parent() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE


func portal(root: Node3D, end: int, frame: Transform3D, brick: bool) -> void:
	# Clear the projecting arch keystone and the cap of the box portal.
	var bottom := 1.18 if brick else 0.62
	var front := 0.31 if brick else 0.15
	var half := 8.8 if brick else 10.25
	var a := frame * Vector3(-half, bottom, front)
	var b := frame * Vector3(half, bottom, front)
	_mount(root, end, [a, b], TrackStructures.HEAD - 0.15 - bottom, front + 0.02)


func bridge(root: Node3D, x: TrackStructures.Crossing) -> void:
	# The two visible spans are offset on a skew bridge. Centre each board over
	# the lower road, then follow the outer edge at every joint of the deck.
	var steel: bool = x.spec["deck"] == "steel_deck"
	var half_run := 5 if steel else 4 # in 2 m modules
	for side: int in [-1, 1]:
		var lat := side * (DECK_HALF + 0.12)
		var center := 0
		var closest := INF
		for k in range(-x.reach + half_run, x.reach - half_run + 1):
			var distance := absf(x.lat_u(x.deck_at(k, lat)))
			if distance < closest:
				closest = distance
				center = k
		var edge: Array[Vector3] = []
		for j in range(-half_run, half_run + 1):
			edge.append(x.deck_at(center + j * side, lat) - Vector3.UP * (1.02 if steel else 0.73))
		_mount(root, side, edge, 2.04 if steel else 1.6, 0.38 if steel else 0.16)


func _mount(root: Node3D, side: int, edge: Array[Vector3], height: float, depth: float) -> void:
	# Give even a single crossing two of the featured sponsors. Rotate
	# within each set of three so a trefoil shows all six without repeats.
	var face := _next_face % BRANDS.size()
	_next_face += 1
	var brand: int = BRANDS[face - face % 3 + posmod(_seed + face, 3)]
	var length := 0.0
	for i in range(1, edge.size()):
		length += edge[i - 1].distance_to(edge[i])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var up := Vector3.UP * height
	var along := 0.0
	var rear := PackedVector3Array()
	for i in edge.size():
		var tangent := edge[mini(i + 1, edge.size() - 1)] - edge[maxi(i - 1, 0)]
		rear.append(edge[i] - tangent.cross(Vector3.UP).normalized() * depth)
	for i in range(1, edge.size()):
		var a := edge[i - 1]
		var b := edge[i]
		var start := along / length
		along += a.distance_to(b)
		st.set_uv2(Vector2(brand, length / height))
		_quad(st, a, a + up, b + up, b, start, along / length)
		# Fold the metal top, bottom and end returns back into the structure.
		st.set_uv2(Vector2(-1, 0))
		_quad(st, a + up, rear[i - 1] + up, rear[i] + up, b + up)
		_quad(st, rear[i - 1], a, b, rear[i])
	_quad(st, rear[0], rear[0] + up, edge[0] + up, edge[0])
	_quad(st, edge[-1], edge[-1] + up, rear[-1] + up, rear[-1])
	var sign := MeshInstance3D.new()
	sign.name = "SponsorLeft" if side < 0 else "SponsorRight"
	sign.mesh = st.commit()
	sign.material_override = material
	sign.visibility_range_end = 650.0
	root.add_child(sign)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u0 := 0.0, u1 := 1.0) -> void:
	st.set_normal((d - a).cross(b - a).normalized())
	st.set_uv(Vector2(u0, 1.0))
	st.add_vertex(a)
	st.set_uv(Vector2(u0, 0.0))
	st.add_vertex(b)
	st.set_uv(Vector2(u1, 0.0))
	st.add_vertex(c)
	st.add_vertex(c)
	st.set_uv(Vector2(u1, 1.0))
	st.add_vertex(d)
	st.set_uv(Vector2(u0, 1.0))
	st.add_vertex(a)


class Badge extends Control:
	var title := ""
	var route := PackedVector2Array()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("171c24"))
		if route.size() >= 2:
			_draw_route()
		var font := Graphite.display()
		# Keep longer names legible at speed by balancing two lines on
		# a word boundary before shrinking the lettering.
		var words := title.to_upper()
		var lines := PackedStringArray([words])
		var width := _width(font, words)
		if width > 662.0:
			for i in words.length():
				if words[i] != " ":
					continue
				var first := words.left(i)
				var second := words.substr(i + 1)
				var widest := maxf(_width(font, first), _width(font, second))
				if widest < width:
					width = widest
					lines = [first, second]
		var px := mini(168 if lines.size() == 1 else 105, floori(100.0 * 660.0 / maxf(width, 1.0)))
		var y := 128.0 + (font.get_ascent(px) - font.get_descent(px)) * 0.5 - 50.0 * (lines.size() - 1)
		draw_set_transform_matrix(Transform2D(Vector2.RIGHT, Vector2(-0.12, 1.0), Vector2(16, 0)))
		for line in lines:
			draw_string(font, Vector2(295, y), line, HORIZONTAL_ALIGNMENT_CENTER, 667, px, Color("fffdf4"))
			y += 100.0

	func _width(font: Font, text: String) -> float:
		return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x

	func _draw_route() -> void:
		var box := Rect2(route[0], Vector2.ZERO)
		for p in route:
			box = box.expand(p)
		var scale_px := minf(212.0 / maxf(box.size.x, 1.0), 168.0 / maxf(box.size.y, 1.0))
		var line := PackedVector2Array()
		for p in route:
			line.append(Vector2(161, 128) + (p - box.get_center()) * scale_px)
		line.append(line[0])
		draw_polyline(line, Color("ff4831"), 15.0, true)
