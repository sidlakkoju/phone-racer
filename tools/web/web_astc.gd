extends SceneTree
## Re-encodes the mobile pack's ETC2 colour textures as ASTC 8x8 (tools/web/web_astc.py):
##   godot --headless --script web_astc.gd -- <jobs.json> <results.json>
## Each job names a source image, its import settings, the .etc2.ctex the importer made
## from it and where to write the ASTC one. The image goes through the importer's steps
## again (size limit, alpha border, mipmaps, channel detection), and the ETC2 encoding
## of the result must match the importer's byte for byte, so the ASTC texture is made
## from exactly the picture the ETC2 one was. It is written only if it measures at
## least as close to that picture (PSNR) as the ETC2 one.

var jobs: Array = []
var results: Array = []


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	jobs = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	results.resize(jobs.size())
	var task := WorkerThreadPool.add_group_task(_run, jobs.size(), -1, true, "web_astc")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var f := FileAccess.open(args[1], FileAccess.WRITE)
	f.store_string(JSON.stringify(results, "\t"))
	f.close()
	quit()


func _run(i: int) -> void:
	results[i] = _encode(jobs[i])


## The .ctex layout (CompressedTexture2D): a 36-byte header, then for an IMAGE texture
## data format, width and height (16 bits each), mipmap count, image format and the data.
const HEADER := 36


func _encode(job: Dictionary) -> Dictionary:
	var out := {"name": job.name, "astc": false}
	var ctex := FileAccess.get_file_as_bytes(job.etc2)
	if ctex.size() < HEADER + 16 or ctex.slice(0, 4).get_string_from_ascii() != "GST2" or ctex.decode_u32(HEADER) != 0:
		out.why = "not an image .ctex"
		return out
	var w := ctex.decode_u16(HEADER + 4)
	var h := ctex.decode_u16(HEADER + 6)
	var mipmaps := ctex.decode_u32(HEADER + 8)
	var format := ctex.decode_u32(HEADER + 12)
	if format != Image.FORMAT_ETC2_RGB8:
		out.why = "not opaque ETC2"  # alpha cut-outs and RG normal maps stay as they are
		return out
	var image := Image.load_from_file(job.source)
	if image == null:
		out.why = "can't read the source"
		return out
	var limit := int(job.size_limit)
	if limit > 0 and maxi(image.get_width(), image.get_height()) > limit:
		if image.get_width() >= image.get_height():
			image.resize(limit, image.get_height() * limit / image.get_width(), Image.INTERPOLATE_CUBIC)
		else:
			image.resize(image.get_width() * limit / image.get_height(), limit, Image.INTERPOLATE_CUBIC)
	if job.fix_alpha_border:
		image.fix_alpha_edges()
	if mipmaps > 0 and not image.has_mipmaps():
		image.generate_mipmaps()
	var channels := image.detect_used_channels(Image.COMPRESS_SOURCE_SRGB)
	var etc2 := image.duplicate() as Image
	etc2.compress_from_channels(Image.COMPRESS_ETC2, channels)
	if etc2.get_width() != w or etc2.get_height() != h or etc2.get_data() != ctex.slice(HEADER + 16):
		out.why = "differs from the import (new import settings?)"
		return out
	var astc := image.duplicate() as Image
	astc.compress(Image.COMPRESS_ASTC, Image.COMPRESS_SOURCE_SRGB, Image.ASTC_FORMAT_8x8)
	if astc.get_format() != Image.FORMAT_ASTC_8x8 or astc.get_width() != w or astc.get_height() != h:
		out.why = "ASTC encoding failed"
		return out
	# The top level is what decides: measuring every mip would only weight it less.
	var top := image.duplicate() as Image
	top.clear_mipmaps()
	out.psnr_etc2 = _psnr(etc2, top)
	out.psnr_astc = _psnr(astc, top)
	out.etc2_bytes = ctex.size() - HEADER - 16
	out.astc_bytes = astc.get_data().size()
	if out.psnr_astc < out.psnr_etc2:
		out.why = "ASTC 8x8 is worse"
		return out
	var data := ctex.slice(0, HEADER)
	var block := PackedByteArray()
	block.resize(16)
	block.encode_u32(0, 0)  # DATA_FORMAT_IMAGE
	block.encode_u16(4, w)
	block.encode_u16(6, h)
	block.encode_u32(8, astc.get_mipmap_count())
	block.encode_u32(12, astc.get_format())
	data.append_array(block)
	data.append_array(astc.get_data())
	var f := FileAccess.open(job.astc, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
	out.astc = true
	return out


func _psnr(encoded: Image, reference: Image) -> float:
	var top := encoded.duplicate() as Image
	top.decompress()
	top.clear_mipmaps()
	top.convert(reference.get_format())
	return top.compute_image_metrics(reference, false).peak_snr
