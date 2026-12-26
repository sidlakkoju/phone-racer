class_name View3D
extends CanvasLayer

static var _live := 0
## The camera of each split-screen pane. Empty without a split.
static var eyes: Array[Camera3D] = []
## The post shader, kept for the whole run once the web loads it, so the scene's
## rebuild on each track change never frees its compiled program. Web only, so
## native builds never load it.
static var _post_shader: Shader
## The post pass's size while it isn't drawing: its buffers (colour and
## depth-stencil, 8 bytes a pixel) would otherwise stay at the 3D's size.
const POST_IDLE := Vector2i(8, 8)
## Let the incremental sky filter, garage probe and deferred line rebuild finish
## before reusing the picture. Count draws so a slow device gets the same work.
const SETTLE_DRAWS := 32

var viewport: SubViewport
var camera: Camera3D
var output := 1.0
var _rect: TextureRect
## Intermediate target for web_post.gdshader when the 3D needs an upscale.
## The 3D viewport is its child so it draws first. Null off the web or when
## both post effects are excluded.
var _post: SubViewport
var _post_rect: TextureRect
## Whether the post pass has drawn once, which builds its shader program.
var _post_warm := false
## False while the lighting has its floodlights on (see Graphics.post_aa).
var _day := true
## The web's motion blur, drawn in the post pass (null without one).
var _blur: MotionBlur
## Whether the motion blur setting is on (MotionBlur.active).
var _blur_on := false
var _still_draws := 0
var _pause_key := []
var _held := false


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
	if Graphics.post_aa_built() or MotionBlur.built():
		_build_post()
	else:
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


# Built before the first frame and drawn in it even while FXAA is off (see
# _apply_post), so its shader compiles behind the loading card and switching it
# on later (the FrameGuard cutting MSAA) compiles nothing.
func _build_post() -> void:
	_post = SubViewport.new()
	_post.name = "Post"
	_post.disable_3d = true
	_post.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_post.handle_input_locally = false
	_post.gui_disable_input = true
	_post.physics_object_picking = false
	add_child(_post)
	_post.add_child(viewport)
	_post_rect = TextureRect.new()
	_post_rect.name = "Antialias"
	_post_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_post_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_post_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# FXAA samples between pixels.
	_post_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if _post_shader == null:
		_post_shader = load("res://scripts/world/web_post.gdshader")
	var material := ShaderMaterial.new()
	material.shader = _post_shader
	_post_rect.material = material
	_post.add_child(_post_rect)
	if MotionBlur.built():
		_blur = MotionBlur.new()


func _ready() -> void:
	var root := get_tree().root
	viewport.world_3d = root.find_world_3d()
	if _post != null:
		_post_rect.texture = viewport.get_texture()
		_warm_post.call_deferred()
	else:
		_rect.texture = viewport.get_texture()
	_live += 1
	root.disable_3d = true
	root.size_changed.connect(_resize)
	_resize()
	camera.make_current()
	# Split screen and the web lighting preview manage the viewport themselves.
	var drive := get_parent() as DriveScene
	if drive != null and drive.receiver.local and Graphics.mobile() and not ShaderWarmup.enabled() \
			and RenderingServer.get_current_rendering_method() == "mobile":
		drive.race.line_built.connect(_wake)
		drive.lighting().panorama_changed.connect(_wake)
		RenderingServer.frame_pre_draw.connect(_pause_frame)


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_pause_frame):
		RenderingServer.frame_pre_draw.disconnect(_pause_frame)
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
	_wake()
	if Graphics.web():
		_resize()
	else:
		set_output(Graphics.settings.output)


## Tells the web's post pass whether the lighting is day (see Graphics.post_aa).
func set_day(day: bool) -> void:
	if day == _day:
		return
	_day = day
	if _post != null:
		_apply_post()


## At canvas resolution the picture can run the shader itself. The intermediate
## target is only needed to run FXAA and motion blur before an upscale. Prime the
## shader once at idle size even when neither effect is enabled at startup.
func _apply_post() -> void:
	var fxaa := Graphics.post_aa(_day)
	var on := fxaa or _blur_on
	var material := _post_rect.material as ShaderMaterial
	material.set_shader_parameter("fxaa", fxaa)
	material.set_shader_parameter("blur", _blur_on)
	var upscale := on and viewport.size != get_tree().root.size
	_rect.material = material if on and not upscale else null
	_rect.texture = _post.get_texture() if upscale else viewport.get_texture()
	if upscale:
		_post.size = viewport.size
		_post.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	else:
		_post.size = POST_IDLE
		_post.render_target_update_mode = SubViewport.UPDATE_DISABLED if _post_warm else SubViewport.UPDATE_ONCE


func _warm_post() -> void:
	await RenderingServer.frame_post_draw
	_post_warm = true
	if is_instance_valid(_post) and _post.render_target_update_mode == SubViewport.UPDATE_ONCE:
		_post.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _resize() -> void:
	_wake()
	if Graphics.web():
		output = clampf(Graphics.view_output(get_tree().root.size), 0.25, 1.0)
	var size := Vector2(get_tree().root.size) * output
	viewport.size = Vector2i(maxi(roundi(size.x), 1), maxi(roundi(size.y), 1))
	WebPage.publish("world", "%dx%d" % [viewport.size.x, viewport.size.y])
	if _post != null:
		_apply_post()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_RESUMED, \
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_IN:
			_wake()


func _wake() -> void:
	_still_draws = 0
	if _held:
		_held = false
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


## After the camera copy, controls and deferred work, before this frame draws.
## Only the world rests. The window and touch sheet continue to draw normally.
func _pause_frame() -> void:
	if not get_tree().paused:
		if _still_draws > 0:
			_wake()
		return
	var drive := get_parent() as DriveScene
	# Limit reuse to the spatial mobile preset. A temporal upscaler, compositor
	# or live reflection can change pixels even with a stationary camera.
	if not drive.can_hold_paused_view() or Graphics.tier != "low" or Graphics.settings.aa != "msaa2" \
			or viewport.use_taa or camera.compositor != null \
			or Graphics.settings.car_probe or Graphics.settings.static_probes \
			or drive.refill_pad.animating_in_view(camera):
		_wake()
		return
	var key := [camera.get_camera_transform(), camera.get_camera_projection(), camera.cull_mask,
		drive.camera.cuts, drive.line_view.visible, drive.rig.world_time]
	if key != _pause_key:
		_wake()
		_pause_key = key
	if _still_draws < SETTLE_DRAWS:
		_still_draws += 1
	elif not _held:
		_held = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(delta: float) -> void:
	_sync()
	if _blur != null:
		_update_blur(delta)


# The blur's uniforms for this frame, from the drive scene around this view.
func _update_blur(delta: float) -> void:
	var drive := get_parent() as DriveScene
	var setting := drive.race.settings.motion_blur if drive != null and drive.race != null else -1.0
	# The menu never blurs, so the pass isn't kept drawing for it.
	var on := MotionBlur.active(setting) and drive != null and drive.menu != null and not drive.menu.active
	if on != _blur_on:
		_blur_on = on
		_apply_post()
	var chase: ChaseCamera = null
	var cars: Array = []
	var moving := false
	if on:
		chase = get_tree().root.get_camera_3d() as ChaseCamera
		var time := drive.time
		moving = chase != null and not get_tree().paused and not drive.track_building() \
			and (time == null or not (time.paused or time.rewinding or time.frozen))
		if moving:
			cars.append(drive.car)
			for c: Competitor in drive.race.competitors:
				if c.car != null and c.car != drive.car:
					cars.append(c.car)
	_blur.update(_post_rect.material as ShaderMaterial, camera, delta, moving, chase, cars, _day, WebPage.touch())


func _sync() -> void:
	var src := get_tree().root.get_camera_3d()
	if src != null:
		copy_camera(src, camera)


## The squared distance from `at` to the nearest pane's camera.
static func near2(at: Vector3) -> float:
	var best := INF
	for eye in eyes:
		best = minf(best, at.distance_squared_to(eye.global_position))
	return best


## Makes `camera`, in another viewport, see exactly what `src` does this frame.
static func copy_camera(src: Camera3D, camera: Camera3D) -> void:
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
