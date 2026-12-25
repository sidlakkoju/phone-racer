extends RefCounted

# Ignore shader warm-up and require sustained misses before dropping a tier.
# A faster tier can only be tried once per calibration to avoid oscillation.
const WINDOW := 2.0
var settle := WINDOW
var ceiling := 0
var elapsed := 0.0
var samples := 0
var misses := 0
var limited := false


func reset(highest: int) -> void:
	ceiling = highest
	limited = false
	pause()


func pause() -> void:
	settle = WINDOW
	elapsed = 0.0
	samples = 0
	misses = 0


func observe(seconds: float, tier: int) -> int:
	if seconds <= 0.0 or seconds > 0.5:
		pause()
		return tier
	if settle > 0.0:
		settle -= seconds
		return tier
	elapsed += seconds
	samples += 1
	if seconds > 0.018:
		misses += 1
	if elapsed < WINDOW:
		return tier
	var fps := samples / elapsed
	var too_slow := fps < 59.5 or misses > samples * 0.05
	limited = too_slow and tier == 0
	var next := tier
	if too_slow:
		ceiling = maxi(0, tier - 1)
		next = ceiling
	elif tier < ceiling and fps >= 60.0:
		next += 1
	pause()
	return next
