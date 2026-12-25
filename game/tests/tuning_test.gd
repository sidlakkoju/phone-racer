extends SceneTree

const PACKET_LIMIT := 1150

var drive: DriveScene
var frames := 0
var stage := 0
var failed := false
var start_category := 0
var row := -1
var before := 0.0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed = true


func _key(code: Key, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.shift_pressed = shift
		e.pressed = down
		Input.parse_input_event(e)


func _schema_checks() -> void:
	var schema: TuningSchema = drive.schema
	var fields := {}
	var missing: PackedStringArray = []
	var bad_category: PackedStringArray = []
	for i in schema.rows.size():
		var f := schema.field(i)
		fields[f] = fields.get(f, 0) + 1
		if not TuningSchema.META.has(f) or schema.label(i) == "" or schema.help(i) == "":
			missing.append(f)
		if not schema.category(i) in TuningSchema.CATEGORIES:
			bad_category.append(f)
	var dupes: PackedStringArray = []
	for f: String in fields:
		if fields[f] > 1:
			dupes.append(f)
	_check(schema.rows.size() >= 60, "schema has %d rows" % schema.rows.size())
	_check(missing.is_empty(), "every row has a label and help text %s" % ", ".join(missing))
	_check(bad_category.is_empty(), "every row is in a known category %s" % ", ".join(bad_category))
	_check(dupes.is_empty(), "field names are unique %s" % ", ".join(dupes))
	_check(schema.categories() == TuningSchema.CATEGORIES, "categories in order: %s" % ", ".join(schema.categories()))
	for f: String in ["car", "paint", "lighting", "graphics"]:
		_check(schema.find_row(f) < 0, "front-end setting %s is not a tuning row" % f)
	var unused: PackedStringArray = []
	for f: String in TuningSchema.META:
		if schema.find_row(f) < 0:
			unused.append(f)
	_check(unused.is_empty(), "every metadata entry has a row %s" % ", ".join(unused))

	_check(schema.display(schema.find_row("spring_front")).contains(".") and schema.unit(schema.find_row("spring_front")) == "kN/m", "springs show kN/m with one decimal (%s)" % schema.display(schema.find_row("spring_front")))
	var expect := {"deadzone": "%.1f" % (schema.value(schema.find_row("deadzone")) * 100.0), "flat": "Off" if schema.value(schema.find_row("flat")) < 0.5 else "On", "tc_enabled": "On" if schema.value(schema.find_row("tc_enabled")) > 0.5 else "Off"}
	for f: String in expect:
		var shown := schema.display(schema.find_row(f))
		_check(shown == expect[f], "%s shows %s (%s)" % [f, expect[f], shown])
	_check(TuningSchema.decimals(1.0) == 0 and TuningSchema.decimals(0.25) == 2 and TuningSchema.decimals(0.5) == 1 and TuningSchema.decimals(3.6) == 1, "decimals follow the step")
	_check(schema.is_toggle(schema.find_row("flat")), "flat engine is a switch")

	var full := schema.schema_dict()
	var biggest_row := 0
	for r: Dictionary in full["rows"]:
		for k: String in ["g", "n", "s", "min", "max", "d", "b"]:
			if not r.has(k):
				_check(false, "row %s keeps old key %s" % [r.get("n", "?"), k])
		biggest_row = maxi(biggest_row, JSON.stringify(r).to_utf8_buffer().size())
	_check(biggest_row < TuningRemote.MAX_CHUNK - 200, "largest schema row is %d bytes" % biggest_row)
	var status := "Save failed: car, shaper, haptics, audio, engine"
	var biggest := 0
	var count := 0
	for kind: Array in [["schema", "rows", full["rows"]], ["values", "v", full["v"]]]:
		var seen := 0
		for body: Dictionary in TuningRemote.chunks(kind[0], kind[1], kind[2], status, {"car": "Porsche 911 GT3 RS (992) Weissach", "dirty": true}):
			biggest = maxi(biggest, JSON.stringify(body).to_utf8_buffer().size() + 4)
			seen += (body[kind[1]] as Array).size()
			count += 1
		_check(seen == (kind[2] as Array).size(), "%s chunks cover all %d items" % [kind[0], seen])
	_check(biggest <= PACKET_LIMIT, "largest tuning packet is %d bytes over %d packets" % [biggest, count])


func _reset_checks() -> void:
	for car in CarCatalog.count():
		drive.menu.set_value("car", car)
		drive._refresh_car()
		drive.schema.nudge(drive.schema.find_row("tire_grip"), 1.0)
		drive.schema.reset_all()
		var off: PackedStringArray = []
		for i in drive.schema.rows.size():
			if not is_equal_approx(drive.schema.value(i), drive.schema.default_value(i)):
				off.append("%s %s, not %s" % [drive.schema.field(i), drive.schema.value(i), drive.schema.default_value(i)])
		_check(off.is_empty(), "Reset all restores the factory %s %s" % [drive.car.definition.id, ", ".join(off)])


func _process(_delta: float) -> bool:
	frames += 1
	var panel := drive.tuning_panel
	match stage:
		0:
			if frames > 20:
				_schema_checks()
				panel.visible = true
				panel.set_category(0)
				start_category = panel.category
				stage = 1
		1:
			_key(KEY_TAB)
			stage = 2
		2:
			_check(panel.category == start_category + 1, "Tab moves to the next category")
			_key(KEY_TAB, true)
			stage = 3
		3:
			_check(panel.category == start_category, "Shift-Tab moves back")
			panel.select_field("tire_grip")
			row = panel.selected_row()
			_check(drive.schema.field(row) == "tire_grip" and drive.schema.category(row) == "Tyres & brakes", "select_field opens the right category")
			before = drive.schema.value(row)
			_key(KEY_RIGHT)
			stage = 4
		4:
			_check(is_equal_approx(drive.schema.value(row), before + drive.schema.step(row)), "Right raises the value by one step")
			_check(drive.schema.changed(row) and drive.schema.changed_count("Tyres & brakes") >= 1, "changed row is counted for its category")
			_key(KEY_BACKSPACE)
			stage = 5
		5:
			_check(is_equal_approx(drive.schema.value(row), drive.schema.default_value(row)), "Backspace resets the row")
			_key(KEY_DOWN)
			stage = 6
		6:
			_check(panel.selected_row() != row, "Down moves to the next row")
			_key(KEY_ESCAPE)
			stage = 7
		7:
			_check(not panel.visible, "Esc closes the panel")
			_reset_checks()
			print("tuning test %s" % ("FAILED" if failed else "passed"))
			quit(1 if failed else 0)
	return false
