extends SceneTree
## Images of the split-screen setting, the debug panel, pairing more players and the
## pause menu. Phones are set to connected by hand.

var drive: DriveScene


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	get_root().add_child(drive)
	_go.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _wait(40)
	# This computer's own code and addresses stay out of the images.
	drive.pairing._qr = QrCode.encode("phoneracer://pair?hosts=192.168.1.20&port=47800&id=%s&key=%s" % ["0".repeat(16), "0".repeat(16)])
	drive.pairing._host_lines = PackedStringArray(["192.168.1.20  port 47800"])
	drive.pairing.queue_redraw()
	await _wait(5)
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png("%s/%s.png" % [OS.get_environment("OUT"), name])
	print("saved ", name)


func _phone(i: int, link: String, ip: String) -> void:
	var r := drive.players.list[i].receiver
	r.process_mode = Node.PROCESS_MODE_DISABLED
	r.connected = true
	r.link = link
	r.peer_ip = ip
	r.peer_address = "%s:%d" % [ip, 50312] if link == "lan" else r.link_title()
	r.last_packet_age_usec = 4200
	r.received = 12000
	r.lost = 14
	r._latencies = {PhoneReceiver.LINK_NAMES.find(link): {"at": 0, "us": PackedInt64Array([2100, 3200, 3400, 5900])}}


func _go() -> void:
	await _wait(240)
	drive.settings_panel.open()
	drive.settings_panel.focus = drive.settings_panel.rows().find("split_direction")
	drive.menu.set_value("split_direction", "horizontal")
	await _shot("settings")
	drive.menu.set_value("split_direction", "auto")
	drive.settings_panel.close()
	drive.menu_ui._toggle_pairing()
	await _shot("pair_first")
	_phone(0, "usb", "127.0.0.1")
	await _wait(30)
	drive.menu_ui._toggle_phone()
	await _shot("phone_card_1")
	_phone(1, "lan", "192.168.1.31")
	await _shot("phone_card_2")
	await _wait(100)
	drive.menu_ui._add_player()
	await _shot("add_player_menu")
	drive.split_debug.visible = true
	await _shot("debug_menu")
	drive.split_debug.visible = false
	drive.menu.set_value("mode", "free")
	drive.menu.start()
	await _wait(200)
	drive.split_debug.visible = true
	SplitDebug.players = 3
	SplitDebug.bots = true
	await _shot("debug_drive")
	drive.goto("race")
	await _shot("debug_race")
	drive.split_debug.visible = false
	SplitDebug.players = 0
	SplitDebug.bots = false
	drive.goto("race")
	_phone(2, "p2p", "127.0.0.1")
	await _wait(5)
	await _shot("toast_race")
	await _wait(120)
	drive.time.pause()
	drive.pause_menu.focus = 4
	await _shot("pause")
	drive.pause_menu.choose("pair")
	await _shot("add_player_pause")
	quit()
