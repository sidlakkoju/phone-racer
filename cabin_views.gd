extends SceneTree

var drive: DriveScene
var room: Showroom
var menu: FrontEnd
var out_dir := OS.get_environment("OUT")
var cam: Camera3D
var failed := false

func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE","1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	root.add_child(drive)
	run.call_deferred()

func frames(n: int) -> void:
	for i in n:
		await process_frame

func shot(c: Car, label: String) -> void:
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(out_dir.path_join(label + ".png"))
	var surfaces := []
	for mi: MeshInstance3D in c.model().scene.find_children("*","MeshInstance3D",true,false):
		if mi.mesh == null: continue
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i)
			if mat and mat.resource_name == "carbon":
				surfaces.append(str(mi.name) + ("+" if mi.get_active_material(i).next_pass == c._finish.rain else "-"))
	print("IMAGE ",label," error=",err," graphics=",Graphics.tier," lighting=",drive.lighting().preset.key," model=",c.model().scene.scene_file_path," cockpit=",c.model().interior_view," wet=",c._finish.wet," view=",root.get_camera_3d()==cam," ",",".join(surfaces))
	failed = failed or not c._finish.wet or root.get_camera_3d()!=cam or err!=0
	await process_frame

func frame_car(c: Car, eye: Vector3, target: Vector3, fov: float) -> void:
	var shell := c.model().scene
	cam.h_offset = 0.0
	cam.near = 0.015
	cam.fov = fov
	cam.look_at_from_position(shell.to_global(eye),shell.to_global(target))
	cam.reset_physics_interpolation()
	await frames(24)

func gt(c: Car, tag: String) -> void:
	var shell := c.model().scene
	print("GT ",tag," ",shell.scene_file_path," xform=",shell.global_transform)
	await frame_car(c,Vector3(1.47,1.28,-0.47),Vector3(-0.16,0.76,0.19),39.0)
	await shot(c,tag+"-window")
	await frame_car(c,Vector3(0.45,1.08,0.34),Vector3(-0.09,0.69,-0.31),63.0)
	await shot(c,tag+"-cabin")
	await frame_car(c,Vector3(0.04,1.035,-0.25),Vector3(-0.32,0.71,0.54),56.0)
	await shot(c,tag+"-seat")
	if tag=="lite":
		c.set_interior_view(true)
		await frames(10)
		await shot(c,tag+"-cockpit-seat")
		await frame_car(c,Vector3(0.45,1.08,0.34),Vector3(-0.09,0.69,-0.31),63.0)
		await shot(c,tag+"-cockpit-dash")
		c.set_interior_view(false)
		await frames(7)
		await shot(c,tag+"-back-dash")
		var saved := Graphics.settings
		Graphics.settings = Graphics.MAX.duplicate()
		c.model().apply_graphics()
		await frames(10)
		await shot(c,tag+"-max-dash")
		await frame_car(c,Vector3(1.47,1.28,-0.47),Vector3(-0.16,0.76,0.19),39.0)
		await shot(c,tag+"-max-window")
		Graphics.settings = saved
		c.model().apply_graphics()
	await frame_car(c,Vector3(1.69,1.64,2.77),Vector3(0.38,1.08,1.75),32.0)
	await shot(c,tag+"-wing")

func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	menu = drive.menu
	room = drive.showroom
	cam = room.camera
	drive.receiver.process_mode = Node.PROCESS_MODE_DISABLED
	drive.receiver.connected = true
	drive.receiver.last_packet_age_usec = 12345
	await frames(60)
	root.canvas_cull_mask = 0
	menu.set_value("lighting",3)
	await frames(36)
	menu.set_value("car","gt3rs")
	await frames(14)
	menu.set_value("car","roadster")
	room._snap = true
	await frames(34)
	room.set_process(false)
	var road := room.display
	var xform := road.global_transform
	road.global_position.y += 1.46
	var shell := road.model().scene
	print("ROAD ",shell.global_transform," key=",room.key_light.global_position)
	await frame_car(road,Vector3(0.79,-1.14,2.61),Vector3(0.05,0.12,1.00),46.0)
	await shot(road,"lift")
	var light := room.key_light.global_transform
	room.key_light.look_at_from_position(shell.to_global(Vector3(-1.42,-1.14,2.96)),shell.to_global(Vector3(0,0.1,1.36)))
	await frame_car(road,Vector3(0.44,-0.58,2.12),Vector3(0.02,0.14,1.40),45.0)
	for i in 3:
		await shot(road,"duct-%d"%i)
	await frame_car(road,Vector3(-0.46,-0.87,1.04),Vector3(0.02,0.1,0.25),50.0)
	await shot(road,"pack")
	room.key_light.global_transform = light
	road.global_transform = xform
	room.set_process(true)
	menu.set_value("car","gt3rs")
	room._snap=true
	await frames(35)
	room.set_process(false)
	var hd := room.display
	await gt(hd,"hd")
	hd.visible=false
	var def := CarCatalog.find("gt3rs").duplicate() as CarDefinition
	def.detailed_model_path = ""
	var lite := room._make_car(def, hd.body_color)
	lite.global_transform = hd.global_transform
	Graphics.apply_car(lite,true)
	await frames(35)
	await gt(lite,"lite")
	quit(1 if failed else 0)
