extends Node
## One camera, one road texture. Native Metal runs on the same queue as
## Godot, ahead of the mobile render pass. No screen copy or CPU readback.

const Geometry := preload("res://scripts/rain/metal_geometry.gd")
const WIDTH := 512
const HEIGHT := 240
const MAX_CARS := 12

var drive: DriveScene
var geometry := Geometry.new()
var slots := {}
var worker := Worker.new()
var texture := Texture2DRD.new()
var active := false
var _started := false
var _empty_frame := false
var suspended := false
var failed := false
var _poll_at := 0


# Only the render thread may look up Metal handles or manipulate the RD RID.
# Keep callbacks alive independently of the scene while a track is replaced.
class Worker:
	extends RefCounted
	var native: RefCounted
	var output: RID
	var uploaded := 0
	var failed := false
	var _announced := false

	func _start() -> bool:
		var rd := RenderingServer.get_rendering_device()
		if rd == null:
			return false
		var format := RDTextureFormat.new()
		format.width = WIDTH
		format.height = HEIGHT
		format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		if OS.has_feature("macos"):
			format.usage_bits |= RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		output = rd.texture_create(format, RDTextureView.new())
		native = ClassDB.instantiate("NativeMetalRays")
		return output.is_valid() and native != null and native.call("start", output)

	func draw(uploads: Array, frame: PackedFloat32Array, notify: Callable) -> void:
		if failed:
			return
		if native == null and not _start():
			_fail(notify)
			return
		for mesh: Array in uploads:
			if native.call("upload", mesh[0], mesh[1], mesh[2]) != uploaded:
				_fail(notify)
				return
			uploaded += 1
		var status: int = native.call("trace", frame)
		if status < 0:
			_fail(notify)
		elif status == 1 and notify.is_valid() and not _announced:
			_announced = true
			notify.call_deferred(output)

	func _fail(notify: Callable) -> void:
		failed = true
		if notify.is_valid():
			notify.call_deferred(RID())

	func release() -> void:
		native = null
		if output.is_valid():
			RenderingServer.get_rendering_device().free_rid(output)
			output = RID()


func _ready() -> void:
	name = "MetalRays"
	drive = get_parent() as DriveScene
	# View3D copies the active camera to the MetalFX subviewport at 1,000,000.
	process_priority = 1000001


func _result(rid: RID) -> void:
	if not is_inside_tree():
		return
	if not rid.is_valid():
		push_warning("Metal rays could not start or stopped. Using the regular road material.")
		failed = true
		set_process(false)
		_release()
		return
	texture.texture_rd_rid = rid
	active = true


func _disconnect_road() -> void:
	if is_instance_valid(drive.track) and is_instance_valid(drive.track.surfaces):
		drive.track.surfaces.set_metal_rays(false)


# A method Callable alone does not retain its target. Bind the worker as
# an argument so queued draws and the final RID release can finish after exit.
static func _release_worker(w: Worker) -> void:
	w.release()


func _release() -> void:
	active = false
	if worker == null:
		return
	_disconnect_road()
	texture.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_release_worker.bind(worker))
	worker = null
	geometry = null
	slots.clear()


func _exit_tree() -> void:
	_release()


static func _append(frame: PackedFloat32Array, v: Vector3, w := 0.0) -> void:
	frame.append(v.x)
	frame.append(v.y)
	frame.append(v.z)
	frame.append(w)


static func camera_packet(eye: Camera3D, wet: bool) -> PackedFloat32Array:
	var cam := eye.get_camera_transform()
	var projection := eye.get_camera_projection()
	var frame := PackedFloat32Array()
	_append(frame, cam.origin, float(wet))
	_append(frame, cam.basis.x / projection.x.x)
	_append(frame, cam.basis.y / projection.y.y)
	_append(frame, -cam.basis.z)
	return frame


func _process(_delta: float) -> void:
	var surfaces := drive.track.surfaces
	if surfaces == null:
		return
	var now := Time.get_ticks_msec()
	if now >= _poll_at:
		_poll_at = now + 1000
		# iOS reports serious and critical thermal pressure as 2 and 3.
		suspended = NativeDevice.low_power() or NativeDevice.thermal_state() >= 2
	var eye := drive.view_3d().get_camera_3d()
	if suspended or eye == null or eye.projection != Camera3D.PROJECTION_PERSPECTIVE:
		_disconnect_road()
		return
	var uploads := []
	if not _started:
		var road := geometry.road_mesh(drive.track)
		if road.is_empty():
			return
		uploads.append(road)
		_started = true
	var camera := eye.get_camera_transform().origin
	var frame := camera_packet(eye, drive.lighting().preset.key == "rain")
	var count := 0
	for car: Car in drive._marking_cars():
		if not is_instance_valid(car) or not car.visuals or not car.is_visible_in_tree():
			continue
		var pose := car.get_global_transform_interpolated()
		if pose.origin.distance_squared_to(camera) > 72.0 * 72.0:
			continue
		var key := geometry.car_key(car)
		if not slots.has(key):
			var mesh := geometry.car_mesh(car)
			if mesh.is_empty():
				continue
			slots[key] = slots.size() + 1
			uploads.append(mesh)
		_append(frame, pose.basis.x, slots[key])
		_append(frame, pose.basis.y)
		_append(frame, pose.basis.z)
		_append(frame, pose.origin)
		var color := car.body_color.srgb_to_linear()
		_append(frame, Vector3(color.r, color.g, color.b))
		count += 1
		if count == MAX_CARS:
			break
	# Clear the previous silhouette once. Leave the texture empty while
	# the camera looks down an empty stretch or the player is in a menu.
	if count == 0 and _empty_frame:
		return
	_empty_frame = count == 0 and active
	RenderingServer.call_on_render_thread(worker.draw.bind(uploads, frame, _result))
	if not active:
		return
	surfaces.set_metal_rays(true)
	var position := Vector4(camera.x, camera.y, camera.z, 1.0)
	for road: ShaderMaterial in [surfaces.road_material, surfaces.road_far_material]:
		road.set_shader_parameter("metal_rays", texture)
		road.set_shader_parameter("metal_eye", position)
