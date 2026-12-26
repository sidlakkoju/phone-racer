extends SceneTree
var drive: DriveScene
var room: Showroom
var menu: FrontEnd

func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE","1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	root.add_child(drive)
	run.call_deferred()

func run() -> void:
	menu = drive.menu
	room = drive.showroom
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for i in 60:
		await process_frame
	for k in 52:
		for id in ["gt3rs","roadster"]:
			await process_frame
			var target := room.car_at(CarCatalog.index_of(id))
			var mem := OS.get_static_memory_usage()
			var t0 := Time.get_ticks_usec()
			menu.set_value("car",id)
			var t1 := Time.get_ticks_usec()
			if k in [5,6,7,8,9] and id == "roadster":
				target.apply_finish(true)
			var t2 := Time.get_ticks_usec()
			if k in [5,6,7,8,9,10,11,12,13,14] and id == "roadster":
				room._sync_display()
			var t3 := Time.get_ticks_usec()
			await process_frame
			var t4 := Time.get_ticks_usec()
			await process_frame
			var t5 := Time.get_ticks_usec()
			for i in 2:
				await process_frame
			print("k=%d car=%s times %.3f %.3f %.3f %.3f %.3f total1=%.3f mem=%.3f delta=%.3f nodes=%d faded=%d shapes=%d rss=%s" % [k,id,(t1-t0)*0.001,(t2-t1)*0.001,(t3-t2)*0.001,(t4-t3)*0.001,(t5-t4)*0.001,(t4-t0)*0.001,OS.get_static_memory_usage()/1048576.0,(OS.get_static_memory_usage()-mem)/1048576.0,get_node_count(),CarModel._faded.size(),CarPicker._shapes.size(),FileAccess.get_file_as_string("/proc/self/statm").get_slice(" ",1)])
	quit()
