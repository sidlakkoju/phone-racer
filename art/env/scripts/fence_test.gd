extends SceneTree

var frames := 0
var cam: Camera3D


func _initialize() -> void:
	var root3d := Node3D.new()
	get_root().add_child(root3d)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	root3d.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	root3d.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1000, 1000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.3, 0.3)
	ground.material_override = gm
	root3d.add_child(ground)
	var scene: PackedScene = load("res://env/hd/concrete_fence.glb")
	var dists := [25.0, 50.0, 100.0, 200.0]
	for i in dists.size():
		for k in 3:
			var inst := scene.instantiate()
			for c in inst.get_children():
				c.visible = c.name == ("concrete_fence_lod0" if i < 2 else "concrete_fence_lod1") or c.name == "concrete_fence_grass"
			inst.position = Vector3(-24.0 + i * 12.5 + k * 4.0, 0, -dists[i])
			root3d.add_child(inst)
	cam = Camera3D.new()
	cam.position = Vector3(0, 1.1, 0)
	cam.fov = 50
	cam.far = 1000
	root3d.add_child(cam)
	cam.make_current()


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 30:
		var img := get_root().get_texture().get_image()
		img.save_png(OS.get_environment("FENCE_OUT"))
		return true
	return false
