extends CompositorEffect
## A hardware ray query pass between opaque shading and particles/glass.
## The main camera keeps its raster color for sky, misses and distant detail.

const Geometry := preload("geometry.gd")
const FORMAT := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
const HISTORY := [&"history_a", &"history_b"]
const ROOT := "res://tools/desktop/rt/"

var rd: RenderingDevice
var geometry := Geometry.new()
var trace: RID
var resolve: RID
var trace_pipeline: RID
var resolve_pipeline: RID
var sampler: RID
var params: RID
var light := PackedFloat32Array()
var sequence := 0
var frame_count := 0
var previous_eye := Vector3.ZERO
var last_size := Vector2i.ZERO
var failed := false
var ready := false
var diagnostic := OS.get_environment("GFX_RT_DEBUG").to_int()


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	needs_normal_roughness = true
	needs_motion_vectors = true
	access_resolved_color = true
	access_resolved_depth = true


func _compile(file: String) -> RID:
	var source := RDShaderSource.new()
	source.source_compute = FileAccess.get_file_as_string(ROOT + file)
	var spirv := rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		return RID()
	return rd.shader_create_from_spirv(spirv)


func _prepare() -> bool:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		return false
	geometry.rd = rd
	trace = _compile("trace.glslinc")
	resolve = _compile("resolve.glslinc")
	if not trace.is_valid() or not resolve.is_valid():
		return false
	trace_pipeline = rd.compute_pipeline_create(trace)
	resolve_pipeline = rd.compute_pipeline_create(resolve)
	sampler = rd.sampler_create(RDSamplerState.new())
	params = rd.uniform_buffer_create(256)
	return trace_pipeline.is_valid() and resolve_pipeline.is_valid() and sampler.is_valid() and params.is_valid()


func sync(fixed: Array, cars: Array, rebuild: bool, poses: Array[Transform3D], state: PackedFloat32Array, cut: bool) -> void:
	if failed:
		return
	if rd == null and not _prepare():
		_disable()
		return
	if cut or rebuild or light != state:
		sequence = 0
	light = state
	if not geometry.update(fixed, cars, rebuild, poses):
		_disable()
		return
	ready = true


func _disable() -> void:
	failed = true
	push_warning("Ultra RT unavailable. Keeping Max reflections and shadows.")
	release()


func release() -> void:
	ready = false
	if rd == null:
		return
	geometry.release()
	for rid in [trace_pipeline, resolve_pipeline, trace, resolve, sampler, params]:
		if rid.is_valid():
			rd.free_rid(rid)
	rd = null


func _uniform(type: int, slot: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = slot
	if type == RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE:
		u.add_id(sampler)
	u.add_id(rid)
	return u


func _sample(slot: int, texture: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, slot, texture)


func _dispatch(shader: RID, pipeline: RID, uniforms: Array, size: Vector2i) -> void:
	var bindings := UniformSetCacheRD.get_cache(shader, 0, uniforms)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, bindings, 0)
	rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	rd.compute_list_end()


func _write_frame(scene: RenderSceneData) -> void:
	var cam := scene.get_cam_transform()
	var proj := scene.get_cam_projection()
	var data := PackedFloat32Array()
	for m: Projection in [proj, proj.inverse(), Projection(cam)]:
		for i in 4:
			var v: Vector4 = m[i]
			data.append_array([v.x, v.y, v.z, v.w])
	data.append_array(light)
	data[59] = diagnostic
	var reset := sequence == 0 or cam.origin.distance_squared_to(previous_eye) > 16.0
	data.append_array([previous_eye.x, previous_eye.y, previous_eye.z, -1.0 if reset else float(sequence % 4096)])
	rd.buffer_update(params, 0, data.size() * 4, data.to_byte_array())
	previous_eye = cam.origin


func _render_callback(_type: int, data: RenderData) -> void:
	if not ready:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null or not buffers.has_texture(&"forward_clustered", &"normal_roughness"):
		return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	if size != last_size:
		last_size = size
		sequence = 0
	var small := (size + Vector2i.ONE) / 2
	var flags := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	var textures: Array[RID] = []
	for key in HISTORY:
		textures.append(buffers.create_texture(&"road_rt", key, FORMAT, flags, RenderingDevice.TEXTURE_SAMPLES_1, small, 1, 1, false, false))
	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	var normal := buffers.get_texture_slice(&"forward_clustered", &"normal_roughness", 0, 0, 1, 1)
	var output := textures[sequence % 2]
	_write_frame(data.get_render_scene_data())
	var uniform := _uniform(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, params)
	_dispatch(trace, trace_pipeline, [
		uniform, _sample(1, depth), _sample(2, normal), _sample(3, color),
		_sample(4, buffers.get_velocity_layer(0)), _sample(5, textures[1 - sequence % 2]),
		_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 6, output),
		_uniform(RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE, 7, geometry.tlas),
		_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 8, geometry.materials),
	], small)
	_dispatch(resolve, resolve_pipeline, [
		uniform, _sample(1, depth), _sample(2, normal), _sample(3, output),
		_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 4, color),
	], size)
	frame_count += 1
	sequence += 1
