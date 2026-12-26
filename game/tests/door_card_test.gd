extends SceneTree

# Selecting the Roadster again in the garage fits new door seals. Its doors must
# still light up whole and take clicks on the seals, and their cards must open
# where they did the first time.
#   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/door_card_test.gd

const Finish := preload("res://tools/rain/finish.gd")

var drive: DriveScene
var cards: CarControls
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + label)
	if not ok:
		failures += 1


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _glowing(car: Car) -> Array:
	var out := []
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if mi.material_overlay != null:
			out.append(String(mi.name))
	out.sort()
	return out


## Opens a door's card. Returns what glows, where the card is and the door's outline.
func _open(id: String) -> Array:
	var car := drive.showroom.display
	var door := car.model().scene.find_child(id, true, false) as MeshInstance3D
	cards.reveal(id, door, door.get_aabb().get_center())
	await _wait(60)
	var out := [_glowing(car), cards.card_rect, cards.picker.part_rect(id, cards.camera())]
	cards.open_id = ""
	await _wait(5)
	_check(_glowing(car).is_empty(), id + " stops glowing when its card closes")
	return out


func _run() -> void:
	await _wait(15)
	cards = drive.car_controls
	drive.menu.set_value("car", "roadster")
	await _wait(60)
	var car := drive.showroom.display
	_check(cards.car == car and car.definition.id == "roadster", "the garage shows the Roadster")
	# Headless runs skip the desktop finish, so fit it here. Then build the picker
	# again, as on a desktop, where the seals are on before the first click.
	var finish := Finish.new()
	finish.fit(car)
	finish.update(true, false)
	for body in car.find_children("Pick", "StaticBody3D", true, false):
		body.free()
	car.model().remove_meta("picker")
	cards._select(car)
	var first := {}
	for id in ["door_l", "door_r"]:
		first[id] = await _open(id)
		_check(first[id][0] == ["DoorSeals", id, "glass_" + id], "%s, its window and seals glow: %s" % [id, first[id][0]])
	for visit in 3:
		finish.update(false, false)
		await _wait(2)
		finish.update(true, false)
		for id: String in first:
			var again: Array = await _open(id)
			_check(again[0] == first[id][0], "visit %d: all of %s glows: %s" % [visit + 2, id, again[0]])
			var a: Rect2 = first[id][1]
			var b: Rect2 = again[1]
			_check(a.has_area() and a.position.distance_to(b.position) < 1.0 and a.size.is_equal_approx(b.size),
					"visit %d: the %s card opens in the same place: %s, first %s" % [visit + 2, id, b, a])
			_check(first[id][2].is_equal_approx(again[2]), "visit %d: %s keeps its outline" % [visit + 2, id])
			var seals := car.model().scene.find_child(id, true, false).get_node("DoorSeals") as MeshInstance3D
			var pick := seals.get_node_or_null("Pick") as StaticBody3D
			_check(cards.picker.meshes[id].size() == 3 and pick != null and pick.get_meta("control") == id
					and pick.get_meta("picker") == cards.picker and pick.collision_layer == CarPicker.LAYER
					and (pick.get_child(0).shape as ConcavePolygonShape3D).get_faces() == seals.mesh.get_faces(),
					"visit %d: the new seals take clicks for %s" % [visit + 2, id])
	finish.restore()
	print("door card: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(1 if failures else 0)
