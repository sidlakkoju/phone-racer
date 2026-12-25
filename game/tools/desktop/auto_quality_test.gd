extends SceneTree

var guard := preload("auto_quality.gd").new()
var failures := 0


func sample(tier: int, fps: float) -> int:
	for i in int(5 * fps):
		var next := guard.observe(1.0 / fps, tier)
		if next != tier:
			return next
	return tier


func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ", message)
	if not ok:
		failures += 1


func _initialize() -> void:
	guard.reset(5)
	check(sample(3, 100) == 4, "headroom raises quality")
	check(sample(4, 30) == 3, "persistent misses lower quality")
	check(sample(3, 100) == 3, "no oscillation into rejected tier")
	guard.reset(5)
	check(sample(3, 59.94) == 4, "a 59.94 Hz display can raise quality")
	guard.reset(5)
	check(sample(3, 90) == 4, "a new resolution retries higher quality")
	check(sample(0, 40) == 0 and guard.limited, "minimum tier signals a resolution limit")
	check(sample(0, 60) == 0 and not guard.limited, "recovery clears the warning")
	quit(int(failures > 0))
