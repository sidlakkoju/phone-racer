class_name TrackStructures
extends Node3D

## Bridges and tunnels where a drawn track crosses itself.
##
## This is a blockout: plain concrete boxes that give the right shape, clearance and
## collision, so a crossing can be driven and judged. The real models replace the meshes
## here; the collision boxes and the numbers below are the contract they have to meet.
##
## Physically both kinds are the same. The road on top runs on a deck (the triangles in
## Track::deck, raycast by the wheels like the terrain), and the ground follows the road
## underneath. A bridge leaves the sides open; a tunnel closes them with walls and a
## portal at each end, as if the upper road were on an embankment.

const DECK_HALF := RaceTrack.HALF_WIDTH + RaceTrack.CURB_WIDTH + 1.0
const DECK_DEPTH := 1.3
const PARAPET_HEIGHT := 1.0
const PARAPET_THICK := 0.45
## Tunnel walls stand this far from the under road's centre line.
const TUNNEL_HALF := RaceTrack.HALF_WIDTH + RaceTrack.CURB_WIDTH + 2.0
## How far the tunnel runs beyond the deck on each side of the upper road.
const TUNNEL_EXTRA := 6.0
const WALL_FRICTION := 0.3

var track: RaceTrack
var _body: StaticBody3D
var _concrete: StandardMaterial3D
var _dark: StandardMaterial3D
var _grass: StandardMaterial3D


func build() -> void:
	_concrete = _mat(Color(0.62, 0.61, 0.58), 0.9)
	_dark = _mat(Color(0.32, 0.31, 0.3), 0.95)
	_grass = _mat(Color(0.26, 0.36, 0.17), 1.0)
	_body = StaticBody3D.new()
	_body.name = "StructureWalls"
	_body.collision_layer = Car.WALL_LAYER
	_body.collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = WALL_FRICTION
	_body.physics_material_override = pm
	add_child(_body)
	var c := track.crossings
	for k in range(0, c.size(), 5):
		var over := int(c[k])
		var under := int(c[k + 1])
		var tunnel := int(c[k + 2]) == 1
		var span := int(c[k + 3])
		var angle := float(c[k + 4])
		_deck(over, span, tunnel)
		if tunnel:
			_tunnel(over, under, span, angle)
		else:
			_bridge_ends(over, under, span, angle)
		print("structure: %s at %.0f m over %.0f m, %.0f deg, clearance %.1f m" % [
			"tunnel" if tunnel else "bridge", track.surfaces.s_at_fi(over) if track.surfaces else 0.0,
			track.surfaces.s_at_fi(under) if track.surfaces else 0.0, rad_to_deg(angle),
			track.points[over].y - track.points[under].y])


## The slab under the upper road, its parapets, and (for a tunnel) the earth cover on top.
func _deck(over: int, span: int, tunnel: bool) -> void:
	var n := track.points.size()
	for d in range(-span - 2, span + 2):
		var i := posmod(over + d, n)
		var j := posmod(over + d + 1, n)
		var a := track.points[i]
		var b := track.points[j]
		var mid := (a + b) * 0.5
		var fwd := (b - a)
		var seg := fwd.length() + 0.05
		var bank := (track.bank[i] + track.bank[j]) * 0.5
		var basis := _frame(fwd, bank)
		var depth := DECK_DEPTH + (0.6 if tunnel else 0.0)
		_box(Vector3(DECK_HALF * 2.0, depth, seg), Transform3D(basis, mid - basis.y * (depth * 0.5 + 0.02)), _concrete if not tunnel else _dark, false)
		for sd in [-1.0, 1.0]:
			var off: Vector3 = basis.x * sd * (DECK_HALF - PARAPET_THICK * 0.5)
			var at := mid + off + basis.y * (PARAPET_HEIGHT * 0.5)
			_box(Vector3(PARAPET_THICK, PARAPET_HEIGHT, seg), Transform3D(basis, at), _concrete, true)
			if tunnel:
				# Grass-topped earth behind the parapets, so from the upper road it reads as a
				# road on an embankment rather than a bridge.
				var bank_off: Vector3 = basis.x * sd * (DECK_HALF + 3.0)
				_box(Vector3(6.0, 1.2, seg), Transform3D(basis, mid + bank_off - basis.y * 0.4), _grass, false)


## A bridge needs abutments where the embankment ends; the deck spans the gap between them.
func _bridge_ends(over: int, under: int, span: int, angle: float) -> void:
	var n := track.points.size()
	var under_dir := track.tangents[under]
	under_dir.y = 0.0
	under_dir = under_dir.normalized()
	for end in [-span, span]:
		var i := posmod(over + end, n)
		var top := track.points[i]
		var ground := track.points[under].y
		var h := top.y - DECK_DEPTH - ground + 1.5
		var width := (DECK_HALF * 2.0 + 2.0) / maxf(sin(angle), 0.4)
		var basis := Basis.looking_at(under_dir, Vector3.UP)
		var centre := Vector3(top.x, ground - 1.5 + h * 0.5, top.z)
		_box(Vector3(2.0, h, width), Transform3D(basis, centre), _concrete, false)


## A tunnel encloses the under road for the width of the upper road plus a margin, with
## a headwall over each portal.
func _tunnel(over: int, under: int, span: int, angle: float) -> void:
	var n := track.points.size()
	var half_len := (DECK_HALF + TUNNEL_EXTRA) / maxf(sin(angle), 0.4)
	var reach := int(ceil(half_len / RaceTrack.SAMPLE_SPACING)) + 1
	var roof := track.points[over].y - DECK_DEPTH - 0.6
	for d in range(-reach, reach):
		var i := posmod(under + d, n)
		var j := posmod(under + d + 1, n)
		var a := track.points[i]
		var b := track.points[j]
		var mid := (a + b) * 0.5
		var fwd := b - a
		var seg := fwd.length() + 0.05
		var basis := _frame(fwd, 0.0)
		var wall_h := roof - mid.y + 0.5
		for sd in [-1.0, 1.0]:
			var at: Vector3 = mid + basis.x * sd * (TUNNEL_HALF + 0.4) + Vector3.UP * (wall_h * 0.5 - 0.5)
			_box(Vector3(0.8, wall_h, seg), Transform3D(basis, at), _dark, true)
		_box(Vector3(TUNNEL_HALF * 2.0 + 1.6, 0.6, seg), Transform3D(basis, Vector3(mid.x, roof + 0.3, mid.z)), _dark, false)
	for end in [-reach, reach]:
		var i := posmod(under + end, n)
		var p := track.points[i]
		var basis := _frame(track.tangents[i], 0.0)
		var top := track.points[over].y + PARAPET_HEIGHT
		var h := top - roof
		_box(Vector3(TUNNEL_HALF * 2.0 + 4.0, h, 1.0), Transform3D(basis, Vector3(p.x, roof + h * 0.5, p.z)), _concrete, false)
		for sd in [-1.0, 1.0]:
			var post: Vector3 = p + basis.x * sd * (TUNNEL_HALF + 1.4)
			_box(Vector3(2.0, top - p.y, 1.6), Transform3D(basis, Vector3(post.x, p.y + (top - p.y) * 0.5 - 0.3, post.z)), _concrete, true)


static func _frame(fwd: Vector3, bank: float) -> Basis:
	var z := fwd.normalized()
	var x := z.cross(Vector3.UP).normalized()
	var y := x.cross(z).normalized()
	var b := Basis(x, y, -z)
	if bank != 0.0:
		b = b.rotated(z, -atan(bank))
	return b


func _box(size: Vector3, xf: Transform3D, mat: Material, collide: bool) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	mi.mesh = mesh
	mi.transform = xf
	add_child(mi)
	if collide:
		var shape := BoxShape3D.new()
		shape.size = size
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = xf
		_body.add_child(cs)


static func _mat(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m
