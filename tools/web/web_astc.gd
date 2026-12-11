extends SceneTree
## Re-encodes the mobile pack's ETC2 colour textures as ASTC 8x8 (tools/web/web_astc.py):
##   godot --headless --script web_astc.gd -- <jobs.json> <results.json>
## Each job names a source image, its import settings, the .etc2.ctex the importer made
## from it and where to write the ASTC one. The image goes through the importer's steps
## again (size limit, alpha border, mipmaps, channel detection), and the ETC2 encoding
## of the result must match the importer's byte for byte, so the ASTC texture is made
## from exactly the picture the ETC2 one was. It is written only if, at every mip
## level, it measures at least as close to that picture (PSNR) as the ETC2 one and
## no 8x8 block loses its colour (_compare).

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
	out.etc2_bytes = ctex.size() - HEADER - 16
	out.astc_bytes = astc.get_data().size()
	var why := _compare(image, etc2, astc, out)
	if why != "":
		out.why = why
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


## A block with a pixel whose colour ASTC 8x8 gets this wrong (error off the grey
## axis, out of 255), and twice as wrong as ETC2's worst in that block, keeps the
## texture ETC2: small saturated details, such as the start lights' red lenses, can
## lose their colour in an 8x8 block while the texture's PSNR still rises. 24 flags
## the start lights, the flags and the fine brick and stone, and none of the big
## atlases.
const CHROMA_LIMIT := 24.0
## Levels this small or smaller don't count for PSNR (a handful of pixels).
const PSNR_MIN_SIDE := 32


## "" if ASTC 8x8 is at least as good as ETC2 at every mip level, else why not.
func _compare(source: Image, etc2: Image, astc: Image, out: Dictionary) -> String:
	var src := source.duplicate() as Image
	src.convert(Image.FORMAT_RGBA8)
	var e := etc2.duplicate() as Image
	e.decompress()
	e.convert(Image.FORMAT_RGBA8)
	var a := astc.duplicate() as Image
	a.decompress()
	a.convert(Image.FORMAT_RGBA8)
	var levels := mini(src.get_mipmap_count(), mini(e.get_mipmap_count(), a.get_mipmap_count())) + 1
	out.psnr_etc2 = []
	out.psnr_astc = []
	var bad := 0
	for level in levels:
		var lw := maxi(1, src.get_width() >> level)
		var lh := maxi(1, src.get_height() >> level)
		if mini(lw, lh) < 8:
			break
		var s := _level(src, level, lw, lh)
		var le := _level(e, level, lw, lh)
		var la := _level(a, level, lw, lh)
		if mini(lw, lh) >= PSNR_MIN_SIDE:
			out.psnr_etc2.append(le.compute_image_metrics(s, false).peak_snr)
			out.psnr_astc.append(la.compute_image_metrics(s, false).peak_snr)
			if out.psnr_astc[-1] < out.psnr_etc2[-1]:
				return "ASTC 8x8 is worse at %dx%d" % [lw, lh]
		bad = _chroma_blocks(s.get_data(), le.get_data(), la.get_data(), lw, lh)
		if bad > 0:
			return "ASTC 8x8 loses colour in %d blocks at %dx%d" % [bad, lw, lh]
	return ""


func _level(image: Image, level: int, w: int, h: int) -> Image:
	var start := image.get_mipmap_offset(level)
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, image.get_data().slice(start, start + w * h * 4))


## Counts the 8x8 blocks whose worst colour error (off the grey axis) is over
## CHROMA_LIMIT in the ASTC image and over twice the ETC2 image's.
func _chroma_blocks(s: PackedByteArray, e: PackedByteArray, a: PackedByteArray, w: int, h: int) -> int:
	var columns := w / 8
	var max_a := PackedFloat32Array()
	var max_e := PackedFloat32Array()
	max_a.resize(columns)
	max_e.resize(columns)
	var bad := 0
	for by in h / 8:
		max_a.fill(0.0)
		max_e.fill(0.0)
		for y in range(by * 8, by * 8 + 8):
			var i := y * w * 4
			for x in w:
				var r: int = s[i]
				var g: int = s[i + 1]
				var b: int = s[i + 2]
				var c := x >> 3
				max_a[c] = maxf(max_a[c], _chroma(a[i] - r, a[i + 1] - g, a[i + 2] - b))
				max_e[c] = maxf(max_e[c], _chroma(e[i] - r, e[i + 1] - g, e[i + 2] - b))
				i += 4
		for bx in columns:
			if max_a[bx] > CHROMA_LIMIT and max_a[bx] > 2.0 * max_e[bx]:
				bad += 1
	return bad


## How far an error (dr, dg, db) is off the grey axis: its largest channel minus the mean.
func _chroma(dr: int, dg: int, db: int) -> float:
	var m := (dr + dg + db) / 3.0
	return maxf(absf(dr - m), maxf(absf(dg - m), absf(db - m)))
