extends RefCounted
## Loaded by Graphics only when the renderer exposes the RenderingDevice API.


static func supports_ray_queries() -> bool:
	var rd := RenderingServer.get_rendering_device()
	return rd != null and rd.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY) \
		and rd.has_feature(RenderingDevice.SUPPORTS_BUFFER_DEVICE_ADDRESS)


static func limit_texture_size(size: int) -> int:
	var rd := RenderingServer.get_rendering_device()
	if rd == null:
		return size
	return mini(size, int(rd.limit_get(RenderingDevice.LIMIT_MAX_TEXTURE_SIZE_2D)))
