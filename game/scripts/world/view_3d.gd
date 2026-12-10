class_name View3D
extends CanvasLayer

static var _live := 0

var viewport: SubViewport
var camera: Camera3D
var output := 1.0
var _rect: TextureRect


func _init() -> void:
	name = "View3D"
	layer = -100
	process_priority = 1000000
	process_mode = Node.PROCESS_MODE_ALWAYS
	viewport = SubViewport.new()
	viewport.name = "World"
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.physics_object_picking = false
	add_child(viewport)
	camera = Camera3D.new()
	camera.name = "Eye"
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	viewport.add_child(camera)
	_rect = TextureRect.new()
	_rect.name = "Picture"
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(_rect)


func _ready() -> void:
	var root := get_tree().root
	viewport.world_3d = root.find_world_3d()
	_rect.texture = viewport.get_texture()
	_live += 1
	root.disable_3d = true
	root.size_changed.connect(_resize)
	_resize()
	camera.make_current()


func _exit_tree() -> void:
	var root := get_tree().root
	if root.size_changed.is_connected(_resize):
		root.size_changed.disconnect(_resize)
	_live -= 1
	if _live <= 0:
		_live = 0
		root.disable_3d = false


func set_output(k: float) -> void:
	k = clampf(k, 0.25, 1.0)
	if is_equal_approx(k, output):
		return
	output = k
	_resize()


## Resizes the picture after the graphics settings or the web FrameGuard change.
## On the web the size comes from Graphics.view_output and follows the window, so
## going fullscreen or resizing the page keeps the 3D at the intended density.
func refresh() -> void:
	if Graphics.web():
		_resize()
	else:
		set_output(Graphics.settings.output)


func _resize() -> void:
	if Graphics.web():
		output = clampf(Graphics.view_output(float(get_tree().root.size.y)), 0.25, 1.0)
	var size := Vector2(get_tree().root.size) * output
	viewport.size = Vector2i(maxi(roundi(size.x), 1), maxi(roundi(size.y), 1))


func _process(_delta: float) -> void:
	_sync()


func _sync() -> void:
	var src := get_tree().root.get_camera_3d()
	if src == null:
		return
	camera.global_transform = src.get_global_transform_interpolated() if src.is_physics_interpolated_and_enabled() else src.global_transform
	camera.projection = src.projection
	camera.fov = src.fov
	camera.size = src.size
	camera.near = src.near
	camera.far = src.far
	camera.keep_aspect = src.keep_aspect
	camera.h_offset = src.h_offset
	camera.v_offset = src.v_offset
	camera.frustum_offset = src.frustum_offset
	camera.cull_mask = src.cull_mask
	camera.environment = src.environment
	camera.attributes = src.attributes
	camera.compositor = src.compositor
