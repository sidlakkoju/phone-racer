extends SceneTree
## The split-screen setting, the F4 panel, pairing several phones and their toasts.

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	get_root().add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _frames(n := 4) -> void:
	for i in n:
		await process_frame


func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
	await _frames()


func _phone(i: int, on: bool) -> void:
	var r := drive.players.list[i].receiver
	r.process_mode = Node.PROCESS_MODE_DISABLED
	r.connected = on
	if not on:
		drive.players.list[i].seen = -1


func _run() -> void:
	# Past the quiet start of PlayerToasts.
	await _frames(400)
	await _setting()
	await _pairing()
	await _debug_panel()
	await _pause()
	print("FAILED %d" % failures if failures else "all ok")
	quit(1 if failures else 0)


func _setting() -> void:
	var panel := drive.settings_panel
	var s := drive.menu.settings()
	_check(panel.rows().count("split_direction") == 1, "desktop has the split screen row")
	panel.graphics_panel = MenuDraw.new()
	_check(panel.rows().count("split_direction") == 1, "with the desktop graphics panel too")
	panel.graphics_panel.free()
	panel.graphics_panel = null
	panel.open()
	panel.focus = panel.rows().find("split_direction")
	drive.menu._save_in = -1.0
	await _key(KEY_RIGHT)
	_check(s.split_direction == "horizontal" and drive.menu._save_in > 0.0, "right picks horizontal and queues a save")
	await _key(KEY_LEFT)
	await _key(KEY_LEFT)
	_check(s.split_direction == "vertical", "left goes round to vertical")
	drive.menu._navigate({"panel": "settings", "action": "right"})
	_check(s.split_direction == "auto", "the phone's pad changes it")
	panel._set_row(1, "split_direction", panel.focus)
	_check(s.split_direction == "horizontal", "a click picks one")
	_check(not drive.menu.set_value("split_direction", "sideways") and s.split_direction == "horizontal", "unknown values are refused")
	var file := "user://split_ui_test_%d.tres" % OS.get_process_id()
	ResourceSaver.save(s, file)
	var back := ResourceLoader.load(file, "", ResourceLoader.CACHE_MODE_IGNORE) as RaceSettings
	_check(back.split_direction == "horizontal", "the choice is saved")
	DirAccess.remove_absolute(file)
	panel.close()
	drive.receiver.local = true
	_check(not "split_direction" in panel.rows() and not drive.players.can_add(), "the phone's own game has neither the row nor pairing")
	await _key(KEY_F4)
	_check(not drive.split_debug.visible, "nor the debug panel")
	drive.receiver.local = false
	_phone(0, false)
	await _frames()


func _pairing() -> void:
	var ui := drive.menu_ui
	var code := drive.pairing._qr
	ui._toggle_pairing()
	await _frames(40)
	_check(drive.pairing._qr != code, "opening the card looks up this computer's addresses again")
	_check(drive.pairing.port == drive.receiver.port, "and gives the port the game listens on")
	_check(ui.pair_open and drive.pairing.visible and drive.pairing.players == null, "the first phone gets the plain card")
	_phone(0, true)
	await _frames(60)
	_check(not ui.pair_open and not drive.pairing.visible and ui._toast == "", "which closes when it connects, without a toast")
	ui._toggle_phone()
	await _frames()
	_check(ui._single_phone() and ui._phone_rows[0][0] == "Connection", "one phone shows its connection")
	ui._add_player()
	await _frames(40)
	_check(ui.pair_open and not ui.phone_open and drive.pairing.players == drive.players, "Add a player shows the code again")
	_phone(1, true)
	await _frames()
	_check(ui.pair_open and drive.pairing._phones == 3, "it stays open and counts player 2")
	_check(ui._toast == "Player 2 joined", "player 2's arrival is announced")
	ui._toggle_phone()
	await _frames()
	_check(ui.phone_open and not ui.pair_open and ui._phone_list.size() == 2, "the phone card lists both")
	ui._disconnect_phone(1)
	await _frames()
	_check(drive.receiver.connected and not drive.players.list[1].receiver.connected and ui.phone_open, "player 2 can be disconnected alone")
	_check(ui._toast == "Player 2 left", "and that is announced")
	_phone(1, true)
	await _frames()
	ui._disconnect_phone(0)
	await _frames()
	_check(ui.phone_open and ui._phone_list.size() == 1 and not ui._single_phone(), "player 2 stays when player 1 disconnects")
	ui._add_player()
	for i in LocalPlayers.MAX:
		_phone(i, true)
	await _frames()
	_check(not ui.pair_open and not drive.players.can_add(), "the card closes once all four are in")
	for i in LocalPlayers.MAX:
		_phone(i, false)
	await _frames()


func _debug_panel() -> void:
	var panel: SplitDebugPanel = drive.split_debug
	await _key(KEY_F4)
	_check(panel.visible, "F4 opens the panel in the menu")
	await _key(KEY_RIGHT)
	_check(SplitDebug.players == 1 and drive.menu.screen == "car", "right forces one player")
	drive.goto("track")
	await _frames(20)
	for i in 5:
		panel.choose(i, "players")
		_check(SplitDebug.players == i, "players %s" % SplitDebugPanel.PLAYERS[i])
		panel.choose(i, "aspect")
		_check(is_equal_approx(SplitDebug.aspect, SplitDebugPanel.ASPECTS[i]) and panel.selected("aspect") == i, "aspect %s" % SplitDebugPanel.ASPECT_NAMES[i])
	for i in 4:
		panel.choose(i, "direction")
		_check(SplitDebug.direction == SplitDebugPanel.DIRECTIONS[i] and panel.selected("direction") == i, "split %s" % SplitDebugPanel.DIRECTION_NAMES[i])
	panel.choose(1, "bots")
	await _frames(60)
	_check(SplitDebug.bots and drive.players.playing().size() == 4, "four players join a free drive at once")

	panel.focus = 0
	var place := drive.place
	Input.parse_input_event(_held(KEY_LEFT, true))
	await _frames(20)
	_check(SplitDebug.players == 3, "left steps the players")
	_check(is_zero_approx(drive._keyboard_steer), "and doesn't steer")
	Input.parse_input_event(_held(KEY_LEFT, false))
	Input.parse_input_event(_held(KEY_A, true))
	await _frames(20)
	_check(drive._keyboard_steer < 0.0, "A still does")
	Input.parse_input_event(_held(KEY_A, false))

	panel.focus = panel.rows().find("reset")
	await _key(KEY_ENTER)
	_check(SplitDebug.players == 0 and SplitDebug.aspect == 0.0 and SplitDebug.direction == "" and not SplitDebug.bots, "Reset clears everything")
	_check(not "restart" in panel.rows(), "a free drive needs no Restart")
	await _key(KEY_ESCAPE)
	_check(not panel.visible and not paused and drive.place == place, "Esc closes the panel and nothing else")

	drive.goto("race")
	await _frames()
	panel.visible = true
	panel.choose(2, "players")
	await _frames(30)
	_check(drive.players.playing().size() == 1, "a race waits for its next start")
	panel.focus = panel.rows().find("restart")
	await _key(KEY_ENTER)
	_check(drive.race.in_race() and drive.players.playing().size() == 2, "Restart brings player 2 in")
	var r := panel.get_global_rect()
	_check(panel.over(r.get_center()) and not panel.over(r.end + Vector2.ONE), "the panel knows what it covers")
	var yaw := drive.camera.orbit_yaw
	await _drag(r.get_center())
	_check(drive.camera.orbit_yaw == yaw and not drive.camera.orbiting, "dragging on it leaves the camera alone")
	panel.choose(0, "reset")
	await _key(KEY_F4)
	_check(not panel.visible, "F4 closes it")
	var link := drive.players.list[1].receiver
	link.connected = true
	link.link = "lan"
	link.peer_address = "10.0.0.2:5000"
	link.last_packet_age_usec = 4000
	link.received = 99
	link.lost = 1
	link._latencies = {2: {"at": 0, "us": PackedInt64Array([2000, 3000, 4000])}}
	_check(SplitDebugPanel.describe(link) == ["Wi-Fi  10.0.0.2:5000", "age 4.0 ms   loss 1.0%   p50 3.0  p95 4.0 ms"], "a phone's link, address, age, loss and latency")
	link.connected = false


func _held(code: Key, down: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = down
	return e


func _drag(at: Vector2) -> void:
	for step in 3:
		var e: InputEventMouse
		if step == 1:
			e = InputEventMouseMotion.new()
			(e as InputEventMouseMotion).relative = Vector2(60, 0)
			e.button_mask = MOUSE_BUTTON_MASK_LEFT
			at.x += 60
		else:
			e = InputEventMouseButton.new()
			(e as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
			(e as InputEventMouseButton).pressed = step == 0
		e.position = at
		e.global_position = at
		get_root().push_input(e, true)
		await process_frame


func _pause() -> void:
	var toasts := drive.get_node("UI/PlayerToasts") as PlayerToasts
	for i in LocalPlayers.MAX:
		_phone(i, i == 0)
	drive.goto("race")
	await _frames()
	_phone(1, true)
	await _frames()
	_check(toasts.message == "Player 2 joins at the next start" and toasts._left > 0.0, "a race says player 2 joins later")
	drive.goto("track")
	await _frames(20)
	_phone(2, true)
	await _frames()
	_check(toasts.message == "Player 3 joined", "a free drive says player 3 joined")
	drive.time.pause()
	await _frames()
	var menu := drive.pause_menu
	var at := menu.items().map(func(item: Array) -> String: return item[0]).find("pair")
	_check(at > 0 and menu.items()[at][1] == "Add a player", "Pause offers Add a player")
	menu.focus = at
	await _key(KEY_ENTER)
	await _frames(40)
	_check(menu.pair_open and drive.pairing.visible and drive.pairing.players == drive.players and paused, "which shows the code while paused")
	await _key(KEY_ESCAPE)
	_check(not menu.pair_open and paused and menu.visible, "Esc goes back to Pause")
	menu.choose("pair")
	_phone(3, true)
	await _frames()
	_check(not menu.pair_open and menu.items().all(func(item: Array) -> bool: return item[0] != "pair"), "four phones leave nobody to add")
	drive.time.resume()
	await _frames(30)
	_check(not drive.pairing.visible, "driving shows no code")
