class_name Graphite
extends RefCounted

const TEXT := Color(1, 1, 1)
const SOFT := Color(0.9, 0.9, 0.9)
const MUTED := Color(0.69, 0.69, 0.69)
const DIM := Color(0.604, 0.604, 0.604)
const FAINT := Color(0.42, 0.42, 0.42)
const INK := Color(0.067, 0.067, 0.067)
const LEADER := Color(0.353, 0.353, 0.353)
const LEADER_ON := Color(0.604, 0.604, 0.604)
const AMBER := Color(1.0, 0.69, 0.0)
const GREEN := Color(0.224, 0.851, 0.541)
const GREEN_INK := Color(0.024, 0.149, 0.082)
const NIGHT := Color(0.616, 0.706, 1.0)
const RED := Color(1.0, 0.231, 0.188)
const HAIRLINE := Color(1, 1, 1, 0.07)
const GLASS := 0.7
const GLASS_SOFT := 0.6
const EXTRUDE := [Color(0.267, 0.267, 0.267), Color(0.227, 0.227, 0.227), Color(0.188, 0.188, 0.188), Color(0.149, 0.149, 0.149), Color(0.118, 0.118, 0.118)]

static var _fonts := {}
static var _material: ShaderMaterial
static var _box: StyleBoxFlat
static var _spec: ImageTexture
static var _shade: ImageTexture
static var _soft: ImageTexture


static func _variation(file: String, weight: int, spacing := 0, features := {}) -> Font:
	var key := "%s/%d/%d/%s" % [file, weight, spacing, features]
	if _fonts.has(key):
		return _fonts[key]
	var fv := FontVariation.new()
	fv.base_font = load("res://ui/fonts/%s.ttf" % file)
	var ts := TextServerManager.get_primary_interface()
	fv.variation_opentype = {ts.name_to_tag("wght"): weight}
	if spacing != 0:
		fv.set_spacing(TextServer.SPACING_GLYPH, spacing)
	if not features.is_empty():
		var f := {}
		for k: String in features:
			f[ts.name_to_tag(k)] = features[k]
		fv.opentype_features = f
	_fonts[key] = fv
	return fv


static func mono(weight := 500) -> Font:
	return _variation("JetBrainsMono", weight)


static func caps(weight := 700) -> Font:
	return _variation("JetBrainsMono", weight, 1)


static func title(weight := 800) -> Font:
	return _variation("InterTight", weight)


static func display(weight := 900) -> Font:
	return _variation("BigShouldersDisplay", weight, 0, {"tnum": 1})


static func width(font: Font, s: String, size: int) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


static func glass_material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://scripts/ui/glass.gdshader")
	return _material


static func tune_glass(viewport: Viewport) -> void:
	var h := float(viewport.get_texture().get_height()) if viewport != null and viewport.get_texture() != null else 900.0
	glass_material().set_shader_parameter("lod", clampf(log(maxf(h, 200.0) / 110.0) / log(2.0), 1.5, 5.5))


static func box(col: Color, radius: float, border := 0.0, border_col := Color.TRANSPARENT) -> StyleBoxFlat:
	if _box == null:
		_box = StyleBoxFlat.new()
		_box.anti_aliasing = true
		_box.anti_aliasing_size = 0.8
		_box.corner_detail = 12
	_box.bg_color = col
	_box.draw_center = col.a > 0.0
	_box.set_corner_radius_all(int(round(radius)))
	_box.set_border_width_all(int(round(border)))
	_box.border_color = border_col
	return _box


static func pill(ci: CanvasItem, r: Rect2, col: Color, radius := -1.0) -> void:
	if col.a <= 0.001 or r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	ci.draw_style_box(box(col, minf(r.size.y * 0.5, r.size.x * 0.5) if radius < 0.0 else radius), r)


static func outline(ci: CanvasItem, r: Rect2, col: Color, radius: float, w := 1.0) -> void:
	if col.a <= 0.001:
		return
	ci.draw_style_box(box(Color.TRANSPARENT, radius, w, col), r)


static func leader(ci: CanvasItem, x0: float, x1: float, y: float, col: Color) -> void:
	if x1 - x0 < 6.0 or col.a <= 0.001:
		return
	var pts := PackedVector2Array()
	var x := x0 + fmod(x1 - x0, 3.0) * 0.5
	while x <= x1:
		pts.append(Vector2(x, y))
		pts.append(Vector2(x + 1.3, y))
		x += 3.0
	ci.draw_multiline(pts, col, 1.3)


static func dotted_bar(ci: CanvasItem, r: Rect2, col: Color, pitch := 12.0, dot := 2.0) -> void:
	var y := r.get_center().y
	var x := r.position.x + pitch * 0.5
	while x < r.end.x:
		ci.draw_circle(Vector2(x, y), dot, col, true, -1.0, true)
		x += pitch


static func text(ci: CanvasItem, pos: Vector2, s: String, font: Font, size: int, col: Color, max_w := -1.0) -> void:
	if col.a <= 0.001 or s == "":
		return
	ci.draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, max_w, size, col, TextServer.JUSTIFICATION_NONE)


static func text_r(ci: CanvasItem, pos: Vector2, s: String, font: Font, size: int, col: Color) -> void:
	text(ci, pos - Vector2(width(font, s, size), 0), s, font, size, col)


static func text_c(ci: CanvasItem, pos: Vector2, s: String, font: Font, size: int, col: Color) -> void:
	text(ci, pos - Vector2(width(font, s, size) * 0.5, 0), s, font, size, col)


static func fit(s: String, font: Font, size: int, max_w: float) -> String:
	if width(font, s, size) <= max_w:
		return s
	var cut := s
	while cut.length() > 1 and width(font, cut + "…", size) > max_w:
		cut = cut.left(cut.length() - 1)
	return cut.strip_edges() + "…"


static func hero(ci: CanvasItem, pos: Vector2, s: String, size: int, alpha := 1.0, depth := 5) -> void:
	var f := display()
	var step := maxf(size / 120.0, 0.75)
	var off := pos + Vector2(10, 13) * step
	for k in 4:
		ci.draw_string_outline(f, off, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, int((8 + k * 10) * step), Color(0, 0, 0, 0.045 * alpha))
	ci.draw_string(f, off, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.14 * alpha))
	for k in range(depth, 0, -1):
		var c: Color = EXTRUDE[mini(k - 1, EXTRUDE.size() - 1)]
		ci.draw_string(f, pos + Vector2(k, k) * step, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(c, alpha))
	ci.draw_string(f, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(TEXT, alpha))


static func hero_width(s: String, size: int) -> float:
	return width(display(), s, size)


static func swatch(ci: CanvasItem, c: Vector2, radius: float, col: Color, lift: float, ring: float, alpha := 1.0) -> void:
	_textures()
	var sh := Vector2(0, 4.0 + 6.0 * lift)
	var sr := radius * (1.25 + 0.25 * lift)
	ci.draw_texture_rect(_soft, Rect2(c + sh - Vector2(sr, sr), Vector2(sr, sr) * 2.0), false, Color(0, 0, 0, (0.5 + 0.15 * lift) * alpha))
	if ring > 0.01:
		ci.draw_circle(c, radius + 6.5, Color(TEXT, ring * alpha), true, -1.0, true)
		ci.draw_circle(c, radius + 3.8, Color(0.055, 0.055, 0.055, ring * alpha), true, -1.0, true)
	ci.draw_circle(c, radius, Color(col, alpha), true, -1.0, true)
	var q := Rect2(c - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
	ci.draw_texture_rect(_shade, q, false, Color(1, 1, 1, alpha))
	ci.draw_texture_rect(_spec, q, false, Color(1, 1, 1, alpha))


static func _textures() -> void:
	if _spec != null:
		return
	var n := 144
	var spec := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var shade := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var soft := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var u := n / 36.0
	var hl := Vector2(0.35, 0.30) * n
	var mid := Vector2(n, n) * 0.5
	for y in n:
		for x in n:
			var p := Vector2(x + 0.5, y + 0.5)
			var cover := clampf(n * 0.5 - p.distance_to(mid) + 0.5, 0.0, 1.0)
			var d := p.distance_to(hl) / u
			var s := clampf(1.0 - d / 12.4, 0.0, 1.0)
			spec.set_pixel(x, y, Color(1, 1, 1, s * s * 0.95 * cover))
			var k := clampf((d - 20.6) / 22.4, 0.0, 1.0) * 0.7
			shade.set_pixel(x, y, Color(0, 0, 0, k * cover))
			var r := p.distance_to(mid) / (n * 0.5)
			soft.set_pixel(x, y, Color(1, 1, 1, exp(-r * r * 4.0) * clampf(1.0 - r, 0.0, 1.0)))
	_spec = ImageTexture.create_from_image(spec)
	_shade = ImageTexture.create_from_image(shade)
	_soft = ImageTexture.create_from_image(soft)


class Glass:
	var rid: RID

	func _init(owner: CanvasItem) -> void:
		rid = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(rid, owner.get_canvas_item())
		RenderingServer.canvas_item_set_draw_behind_parent(rid, true)
		RenderingServer.canvas_item_set_material(rid, Graphite.glass_material().get_rid())

	func clear() -> void:
		RenderingServer.canvas_item_clear(rid)

	func panel(r: Rect2, radius: float, tint := Graphite.GLASS, alpha := 1.0, xf := Transform2D.IDENTITY) -> void:
		if alpha <= 0.002 or r.size.x <= 0.0 or r.size.y <= 0.0:
			return
		RenderingServer.canvas_item_add_set_transform(rid, xf)
		Graphite.box(Color(tint, 0, 0, alpha), minf(radius, minf(r.size.x, r.size.y) * 0.5)).draw(rid, r)

	func release() -> void:
		if rid.is_valid():
			RenderingServer.free_rid(rid)
			rid = RID()


class Springs:
	var _s := {}

	func value(key: String, target: float, omega := 16.0, zeta := 0.62) -> float:
		var s: Array = _s.get(key, [])
		if s.is_empty():
			_s[key] = [target, 0.0, target, omega, zeta]
			return target
		s[2] = target
		s[3] = omega
		s[4] = zeta
		return s[0]

	func peek(key: String, fallback := 0.0) -> float:
		var s: Array = _s.get(key, [])
		return fallback if s.is_empty() else float(s[0])

	func snap(key: String, x: float) -> void:
		var s: Array = _s.get(key, [])
		if s.is_empty():
			_s[key] = [x, 0.0, x, 16.0, 0.62]
		else:
			s[0] = x
			s[1] = 0.0

	func kick(key: String, x: float, v := 0.0) -> void:
		var s: Array = _s.get(key, [])
		if s.is_empty():
			return
		s[0] = x
		s[1] = v

	func forget(prefix: String) -> void:
		for k: String in _s.keys():
			if k.begins_with(prefix):
				_s.erase(k)

	func step(dt: float) -> void:
		if dt <= 0.0:
			return
		for s: Array in _s.values():
			var x: float = s[0] - s[2]
			var v: float = s[1]
			if absf(x) < 0.0005 and absf(v) < 0.005:
				s[0] = s[2]
				s[1] = 0.0
				continue
			var w: float = s[3]
			var z: float = minf(s[4], 0.999)
			var e := exp(-z * w * dt)
			var wd := w * sqrt(1.0 - z * z)
			var c := cos(wd * dt)
			var sn := sin(wd * dt)
			s[0] = s[2] + e * (x * c + (v + z * w * x) / wd * sn)
			s[1] = e * (v * c - (z * w * v + w * w * x) / wd * sn)
