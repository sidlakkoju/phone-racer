extends "res://tools/woodland/groves.gd"
## The Frontier's trees and boulders on the desktop: the circuit's 3D trees in the front
## rows, which hand over to one crown card each with distance, and its horizon cards behind.

var cards := ShaderMaterial.new()
var sward := preload("res://tools/frontier/sward.gd").new()


func grow(s: FrontierScatter, landscape: Rect2) -> void:
	layer.name = "DetailedScatter"
	s.frontier.add_child(layer)
	rng.seed = Frontier.SEED
	sward.build(s.frontier, landscape)
	layer.add_child(sward)
	set_rain(Vector3.ZERO)
	cards.set_shader_parameter("canopy", ATLAS)
	var meshes := []
	for variety in 2:
		meshes.append([_deciduous(false, variety), _deciduous(true, variety), _spruce(variety), _understory()])
	var cells := {}
	for v in s.near + s.scrub:
		_stand(cells, v, s.tall(v, rng))
	var crowns: Array[Transform3D] = []
	var colours := PackedColorArray()
	for tile: Vector3i in cells:
		_batch(tile.y, meshes[hash(tile) & 1][tile.y], cells[tile], crowns, colours)
	_distant_crowns(crowns, colours)
	_behind(s)
	var stone := ShaderMaterial.new()
	stone.shader = Graphics.shader("res://scripts/world/frontier_rock.gdshader", false, "FRONTIER_HD")
	stone.set_shader_parameter("rock_ar", load("res://tools/frontier/limestone_ar.webp"))
	stone.set_shader_parameter("rock_nh", load("res://tools/frontier/limestone_nh.webp"))
	FrontierScatter.boulders(s.rocks, FrontierScatter._boulder(28, 16, stone), rng, layer, false)


func set_rain(sun: Vector3) -> void:
	set_wet(sun != Vector3.ZERO)
	sward.set_rain(sun != Vector3.ZERO)
	cards.shader = preload("res://tools/woodland/horizon.gdshader")
	cards.set_shader_parameter("rain_sun", sun)


## Wild woods are duller than the circuit's, and scrub on dry ground duller still.
func _shade(kind: Kind) -> Color:
	return super(kind) * (Color(0.84, 0.70, 0.62) if kind == Kind.SCRUB else Color(0.90, 0.88, 0.86))


func _stand(cells: Dictionary, v: FrontierScatter.Plant, tall: float) -> void:
	if v.bush:
		for i in rng.randi_range(2, 5):
			var h := tall * rng.randf_range(0.5, 1.05)
			var r := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, 0.8 + tall * 0.5)
			_plant(cells, Kind.SCRUB, v.at + Vector3(r.x, -0.15, r.y), minf(0.6 + h * 1.2, 3.4), h, 0.05)
		return
	var kind := Kind.OAK
	if rng.randf() < v.kind:
		kind = Kind.PINE
		tall *= 1.25
	elif rng.randf() < 0.3:
		kind = Kind.BIRCH
	_plant(cells, kind, v.at - Vector3.UP * tall * 0.03, minf(tall * rng.randf_range(0.74, 1.25), 18.0), tall, 0.045)


func _behind(s: FrontierScatter) -> void:
	var quad := FrontierScatter.card(cards)
	var tiles := FrontierScatter.tiles_of(s.trees)
	for key: Vector2i in tiles:
		var batch := FrontierScatter.batch_of(quad, tiles[key].size())
		for i in batch.instance_count:
			var v: FrontierScatter.Plant = tiles[key][i]
			var fir := rng.randf() < v.kind
			var h := s.tall(v, rng) * (1.25 if fir else 1.0)
			var w := h * rng.randf_range(0.8, 1.15) * (0.5 if fir else 1.0)
			var species := 0.75 if fir else 0.0
			if v.bush:
				w = h * 1.4
				species = -1.0
			batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(w, h, w)), v.at - Vector3.UP * h * 0.04))
			batch.set_instance_custom_data(i, Color(species, 0.5, rng.randf(), rng.randf()))
		FrontierScatter._show(layer, "Woods", batch, true)
