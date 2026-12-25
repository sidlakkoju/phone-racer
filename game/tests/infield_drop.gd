extends SceneTree

var drive: DriveScene
var t := 0.0
var placed := false
var spot := Vector3.ZERO


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _physics_process(delta: float) -> bool:
	t += delta
	if t > 0.3 and not placed:
		var tr := drive.track
		var c := tr.bounds.get_center()
		var best := Vector2(c.x, c.y)
		var best_d := 0.0
		for i in 40:
			for j in 40:
				var p := Vector2(tr.bounds.position.x + tr.bounds.size.x * i / 40.0, tr.bounds.position.y + tr.bounds.size.y * j / 40.0)
				var k := tr.nearest(Vector3(p.x, 0, p.y), -1)
				var d := p.distance_to(Vector2(tr.points[k].x, tr.points[k].z))
				if d > best_d and d < 130.0:
					best_d = d
					best = p
		spot = Vector3(best.x, tr.surface_height(best.x, best.y), best.y)
		print("dropping car %.0f m from the track, ground at %.2f m" % [best_d, spot.y])
		drive.car.reset_to(Transform3D(Basis(), spot + Vector3(0, 0.8, 0)))
		drive.car.input_throttle = 0.5
		placed = true
	if placed and t > 4.3:
		var p := drive.car.global_position
		var ground := drive.track.surface_height(p.x, p.z)
		var ok := absf(p.y - ground) < 1.5
		print("RESULT after 4 s: car at y %.2f, ground %.2f, height above ground %.2f m -> %s" % [p.y, ground, p.y - ground, "ok" if ok else "FELL"])
		quit(0 if ok else 1)
	return false
