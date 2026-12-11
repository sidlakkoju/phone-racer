class_name BakedSfx
extends Resource
## The sound effects AudioBank renders, baked at export time for the web build
## (game/tools/bake_sfx.gd, run by tools/build_web.sh). They are the 16-bit samples
## the same synthesis code renders at run time, so the web plays exactly what it would
## have rendered, without spending seconds of main-thread time on it. The samples are
## stored as FLAC, which is lossless: a third smaller to download, and decoded back to
## the same bytes when a clip is first used (AudioClip.unpack, NativeFlac).

## One entry per clip: name, rate, stereo, loop, frames, anchor and the samples, plus
## "tone" (the exhaust tone) for the engine pops, which depend on it. The samples are
## in "flac", or in "bytes" as 16-bit PCM for a clip FLAC can't hold exactly.
@export var clips: Array[Dictionary] = []


## Renders every clip with AudioBank, as the game would: all of them once, and the
## pops again for every other exhaust tone in the car catalogue (as shipped, not the
## tuning saved in user://). Other tones render in the game as before.
static func bake() -> BakedSfx:
	var baked := BakedSfx.new()
	var all := tones()
	for k in all.size():
		var tone := all[k]
		var bank := AudioBank.new()
		bank.start({"tone": tone}, k == 0)
		bank.finish()
		var names: Array = bank.clips.keys()
		names.sort()
		for clip_name: String in names:
			baked.clips.append(entry(bank.clips[clip_name], tone if clip_name.begins_with("pop_") else null))
	return baked


## The exhaust tones to bake pops for: the default sound's, then each catalogue car's.
static func tones() -> Array[float]:
	var out: Array[float] = [AudioBank.engine_params(EngineSound.new(), 900.0, 7200.0)["tone"]]
	for i in CarCatalog.count():
		var def := CarCatalog.get_car(i)
		var sound := def.engine_sound if def.engine_sound != null else EngineSound.new()
		var tone: float = AudioBank.engine_params(sound, 900.0, 7200.0)["tone"]
		if not tone in out:
			out.append(tone)
	return out


static func entry(clip: AudioClip, tone: Variant) -> Dictionary:
	var e := {
		"name": clip.name,
		"tone": tone,
		"rate": clip.rate,
		"stereo": clip.stereo,
		"loop": clip.loop,
		"frames": clip.frames,
		"anchor": clip.anchor,
	}
	# Only kept as FLAC once it decodes back to exactly these bytes.
	var flac := NativeFlac.encode(clip.bytes, 2 if clip.stereo else 1, clip.rate)
	if not flac.is_empty() and NativeFlac.decode(flac) == clip.bytes:
		e["flac"] = flac
	else:
		e["bytes"] = clip.bytes
	return e


static func clip(e: Dictionary) -> AudioClip:
	var c := AudioClip.new()
	c.name = e["name"]
	c.rate = e["rate"]
	c.stereo = e["stereo"]
	c.loop = e["loop"]
	c.frames = e["frames"]
	c.anchor = e["anchor"]
	c.bytes = e.get("bytes", PackedByteArray())
	c.flac = e.get("flac", PackedByteArray())
	return c
