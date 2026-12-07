class_name SfxSynth
extends RefCounted

const RATE := 24000
const CURB_RATES := [14.0, 36.0, 90.0]


static func _clip(data: PackedFloat32Array, stereo: bool, loop: bool, anchor := 1.0) -> AudioClip:
	var clip := AudioClip.new()
	clip.rate = RATE
	clip.stereo = stereo
	clip.loop = loop
	clip.frames = data.size() / (2 if stereo else 1)
	clip.anchor = anchor
	clip.data = data
	return clip


static func _rng(seed_value: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


static func _stereo_noise_loop(seconds: float, seed_value: int, shape: Callable, shared := 0.35) -> PackedFloat32Array:
	var frames := int(seconds * RATE)
	var extra := int(0.4 * RATE)
	var rng := _rng(seed_value)
	var common := AudioDsp.noise(frames + extra, rng)
	var channels := []
	for ch in 2:
		var raw := AudioDsp.noise(frames + extra, rng)
		AudioDsp.scale(raw, 1.0 - shared)
		AudioDsp.add_scaled(raw, common, shared)
		var out: PackedFloat32Array = shape.call(raw, rng)
		channels.append(AudioDsp.seamless(out, frames))
	return AudioDsp.interleave(channels[0], channels[1])


static func wind_low() -> AudioClip:
	var shape := func(raw: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
		var out := AudioDsp.filter(AudioDsp.filter(raw, AudioDsp.lowpass(380.0, 0.6, RATE)), AudioDsp.highpass(45.0, 0.7, RATE))
		var gust := AudioDsp.smooth_random(out.size(), 0.9, RATE, rng)
		var buffet := AudioDsp.smooth_random(out.size(), 9.0, RATE, rng)
		for i in out.size():
			out[i] *= 1.0 + 0.22 * gust[i] + 0.12 * buffet[i]
		return out
	var data := _stereo_noise_loop(5.2, 11, shape)
	AudioDsp.normalize_rms(data, 0.16)
	return _clip(data, true, true)


static func wind_high() -> AudioClip:
	var shape := func(raw: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
		var out := AudioDsp.filter(AudioDsp.filter(raw, AudioDsp.bandpass(2100.0, 0.5, RATE)), AudioDsp.highpass(700.0, 0.7, RATE))
		var flutter := AudioDsp.smooth_random(out.size(), 4.0, RATE, rng)
		var gust := AudioDsp.smooth_random(out.size(), 0.6, RATE, rng)
		for i in out.size():
			out[i] *= 1.0 + 0.18 * flutter[i] + 0.2 * gust[i]
		return out
	var data := _stereo_noise_loop(4.7, 12, shape, 0.2)
	AudioDsp.normalize_rms(data, 0.12)
	return _clip(data, true, true)


static func road() -> AudioClip:
	var shape := func(raw: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
		var n := raw.size()
		var out := AudioDsp.filter(raw, AudioDsp.lowpass(650.0, 0.7, RATE))
		AudioDsp.filter_add(raw, out, AudioDsp.bandpass(215.0, 1.4, RATE), 1.6)
		out = AudioDsp.filter(out, AudioDsp.highpass(60.0, 0.7, RATE))
		var rough := AudioDsp.smooth_random(n, 38.0, RATE, rng)
		var slow := AudioDsp.smooth_random(n, 1.3, RATE, rng)
		var drift := AudioDsp.smooth_random(n, 2.5, RATE, rng)
		var level := AudioDsp.rms(out)
		var phase := rng.randf()
		for i in n:
			phase += 520.0 * (1.0 + 0.012 * drift[i]) / RATE
			phase -= floorf(phase)
			var whirr := sin(TAU * phase) + 0.35 * sin(2.0 * TAU * phase)
			out[i] = out[i] * (1.0 + 0.2 * rough[i] + 0.15 * slow[i]) + whirr * level * 0.16 * (1.0 + 0.4 * slow[i])
		return out
	var data := _stereo_noise_loop(4.3, 13, shape, 0.5)
	AudioDsp.normalize_rms(data, 0.16)
	return _clip(data, true, true)


static func hiss() -> AudioClip:
	var shape := func(raw: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
		var out := AudioDsp.filter(AudioDsp.filter(AudioDsp.filter(raw, AudioDsp.bandpass(1200.0, 0.45, RATE)), AudioDsp.highpass(400.0, 0.7, RATE)), AudioDsp.lowpass(2600.0, 0.6, RATE))
		var grain := AudioDsp.smooth_random(out.size(), 30.0, RATE, rng)
		var slow := AudioDsp.smooth_random(out.size(), 3.0, RATE, rng)
		for i in out.size():
			out[i] *= 1.0 + 0.2 * grain[i] + 0.2 * slow[i]
		return out
	var data := _stereo_noise_loop(3.3, 14, shape, 0.2)
	AudioDsp.normalize_rms(data, 0.12)
	return _clip(data, true, true)


static func grass() -> AudioClip:
	var shape := func(raw: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
		var n := raw.size()
		var out := AudioDsp.filter(AudioDsp.filter(raw, AudioDsp.lowpass(240.0, 0.8, RATE)), AudioDsp.highpass(35.0, 0.7, RATE))
		var rustle := AudioDsp.filter(raw, AudioDsp.highpass(1400.0, 0.7, RATE))
		var lumps := AudioDsp.smooth_random(n, 13.0, RATE, rng)
		var wide := AudioDsp.smooth_random(n, 2.2, RATE, rng)
		var grain := AudioDsp.smooth_random(n, 70.0, RATE, rng)
		var low_level := AudioDsp.rms(out)
		var high_level := maxf(AudioDsp.rms(rustle), 1e-9)
		for i in n:
			var lump := maxf(0.0, 0.35 + 0.9 * lumps[i] + 0.5 * wide[i])
			out[i] = out[i] * (0.35 + 1.3 * lump * lump) + rustle[i] * (low_level / high_level) * 0.22 * grain[i] * grain[i] * 2.0
		return out
	var data := _stereo_noise_loop(4.9, 15, shape, 0.3)
	AudioDsp.normalize_rms(data, 0.17)
	return _clip(data, true, true)


static func gravel() -> AudioClip:
	# Built from stone impacts, not filtered hiss: a lumpy low bed of tyres ploughing through the trap,
	# heavy thumps of stones against the tyre and floor, and crunch from many small stones clicking together.
	var shape := func(raw: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
		var n := raw.size()
		var bed := AudioDsp.filter(AudioDsp.filter(raw, AudioDsp.lowpass(260.0, 0.7, RATE)), AudioDsp.highpass(28.0, 0.7, RATE))
		var churn := AudioDsp.smooth_random(n, 18.0, RATE, rng)
		var surge := AudioDsp.smooth_random(n, 1.7, RATE, rng)
		var thumps := PackedFloat32Array()
		thumps.resize(n)
		var t := 0
		while t < n:
			var f0 := rng.randf_range(48.0, 130.0)
			var life := rng.randf_range(0.03, 0.08) * RATE
			var amp := pow(rng.randf(), 1.8) * (1.0 if rng.randf() < 0.85 else 2.2)
			var phase := rng.randf() * TAU
			var len := mini(int(life * 4.0), n - t)
			for j in len:
				var env := (1.0 - exp(-j / (0.0015 * RATE))) * exp(-j / life)
				thumps[t + j] += sin(phase + TAU * f0 * (1.0 - 0.25 * j / (life * 4.0)) * j / RATE) * env * amp
			t += int(rng.randf_range(0.012, 0.075) * RATE)
		var clicks := PackedFloat32Array()
		clicks.resize(n)
		for i in n:
			if rng.randf() < 650.0 / RATE:
				clicks[i] = rng.randf_range(-1.0, 1.0) * pow(rng.randf(), 2.2)
		var stones := PackedFloat32Array()
		stones.resize(n)
		AudioDsp.filter_add(clicks, stones, AudioDsp.bandpass(420.0, 1.4, RATE), 1.0)
		AudioDsp.filter_add(clicks, stones, AudioDsp.bandpass(900.0, 1.8, RATE), 0.7)
		AudioDsp.filter_add(clicks, stones, AudioDsp.bandpass(1700.0, 2.2, RATE), 0.45)
		AudioDsp.filter_add(clicks, stones, AudioDsp.bandpass(3100.0, 2.6, RATE), 0.25)
		stones = AudioDsp.filter(stones, AudioDsp.lowpass(4500.0, 0.6, RATE))
		var bed_level := maxf(AudioDsp.rms(bed), 1e-9)
		var thump_level := maxf(AudioDsp.rms(thumps), 1e-9)
		var stone_level := maxf(AudioDsp.rms(stones), 1e-9)
		var out := PackedFloat32Array()
		out.resize(n)
		for i in n:
			var lump := maxf(0.0, 0.55 + 0.55 * churn[i] + 0.25 * surge[i])
			out[i] = bed[i] / bed_level * 0.55 * lump + thumps[i] / thump_level * 0.5 + stones[i] / stone_level * 0.34 * (0.6 + 0.4 * lump)
		return AudioDsp.filter(out, AudioDsp.highpass(30.0, 0.7, RATE))
	var data := _stereo_noise_loop(4.1, 16, shape, 0.3)
	AudioDsp.normalize_rms(data, 0.17)
	return _clip(data, true, true)


static func _squeal(seconds: float, seed_value: int, partials: Array, flutter: float, tonal_mix: float, bed_low: float, bed_high: float, grain_hz: float, grain_depth: float, top: float) -> AudioClip:
	var frames := int(seconds * RATE)
	var n := frames + int(0.35 * RATE)
	var rng := _rng(seed_value)
	var tonal := PackedFloat32Array()
	tonal.resize(n)
	for partial in partials:
		var slow := AudioDsp.smooth_random(n, rng.randf_range(2.0, 4.0), RATE, rng)
		var fast := AudioDsp.smooth_random(n, rng.randf_range(90.0, 180.0), RATE, rng)
		var level := AudioDsp.smooth_random(n, rng.randf_range(3.0, 7.0), RATE, rng)
		var shimmer := AudioDsp.smooth_random(n, rng.randf_range(8.0, 15.0), RATE, rng)
		var phase := rng.randf()
		var f0: float = partial[0]
		var weight: float = partial[1]
		var bias := rng.randf_range(-0.25, 0.15)
		for i in n:
			phase += f0 * (1.0 + 0.012 * slow[i] + flutter * fast[i]) / RATE
			phase -= floorf(phase)
			var gate := clampf(bias + 1.3 * level[i], 0.0, 1.0)
			tonal[i] += sin(TAU * phase) * gate * gate * (1.0 + 0.35 * shimmer[i]) * weight
	var raw := AudioDsp.noise(n, rng)
	var bed := AudioDsp.filter(AudioDsp.filter(raw, AudioDsp.highpass(bed_low, 0.7, RATE)), AudioDsp.lowpass(bed_high, 0.7, RATE))
	var grain := AudioDsp.smooth_random(n, grain_hz, RATE, rng)
	var swell := AudioDsp.smooth_random(n, 2.3, RATE, rng)
	var tonal_level := maxf(AudioDsp.rms(tonal), 1e-9)
	var bed_level := maxf(AudioDsp.rms(bed), 1e-9)
	for i in n:
		var g := 1.0 + grain_depth * grain[i]
		tonal[i] = tonal[i] / tonal_level * tonal_mix + bed[i] / bed_level * (1.0 - tonal_mix) * g * g * (1.0 + 0.2 * swell[i])
	var soft := AudioDsp.filter(tonal, AudioDsp.lowpass(top, 0.6, RATE))
	var data := AudioDsp.seamless(soft, frames)
	AudioDsp.normalize_rms(data, 0.15)
	return _clip(data, false, true)


static func tire_scrub() -> AudioClip:
	return _squeal(3.7, 21, [[690.0, 1.0], [930.0, 0.8], [1270.0, 0.5]], 0.06, 0.18, 350.0, 1800.0, 38.0, 0.4, 2600.0)


static func tire_squeal() -> AudioClip:
	return _squeal(4.1, 22, [[960.0, 1.0], [1270.0, 0.9], [1660.0, 0.6], [2130.0, 0.25]], 0.05, 0.36, 550.0, 2200.0, 34.0, 0.35, 3000.0)


static func tire_skid() -> AudioClip:
	return _squeal(3.3, 23, [[840.0, 1.0], [1110.0, 0.9], [1500.0, 0.6]], 0.06, 0.28, 450.0, 2100.0, 45.0, 0.45, 2800.0)


static func tire_spin() -> AudioClip:
	return _squeal(3.9, 24, [[1020.0, 1.0], [1360.0, 0.7], [1780.0, 0.4]], 0.07, 0.14, 350.0, 2000.0, 22.0, 0.45, 2800.0)


static func _thump_wavelet(rng: RandomNumberGenerator, formants: Array, rise: float, decay: float, seconds: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var p := PackedFloat32Array()
	p.resize(n)
	for i in n:
		var t := float(i) / RATE
		p[i] = (1.0 - exp(-t / rise)) * exp(-t / decay)
	var w := PackedFloat32Array()
	w.resize(n)
	for f in formants:
		AudioDsp.filter_add(p, w, AudioDsp.bandpass(f[0] * rng.randf_range(0.94, 1.06), f[1], RATE), f[2])
	AudioDsp.fade_tail(w, 0.3)
	return w


static func _slap(rng: RandomNumberGenerator, center: float, decay: float, seconds: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var raw := AudioDsp.noise(n, rng)
	for i in n:
		var t := float(i) / RATE
		raw[i] *= (1.0 - exp(-t / 0.0004)) * exp(-t / decay)
	var w := PackedFloat32Array()
	w.resize(n)
	AudioDsp.filter_add(raw, w, AudioDsp.bandpass(center, 0.9, RATE), 1.0)
	AudioDsp.fade_tail(w, 0.3)
	return w


static func curb(index: int) -> AudioClip:
	var rate_hz: float = CURB_RATES[index]
	var rng := _rng(40 + index)
	var count := int(round(2.6 * rate_hz))
	var frames := int(round(count / rate_hz * RATE))
	var period := float(frames) / count
	var ring := minf(0.09, 2.2 / rate_hz)
	var formants := [[68.0, 3.0, 2.0], [128.0, 3.0, 1.5], [232.0, 5.0, 1.6], [470.0, 3.0, 0.8], [1100.0, 2.0, 0.45]]
	var thumps := []
	var slaps := []
	for k in 5:
		thumps.append(_thump_wavelet(rng, formants, 0.0005, 0.0028, ring + 0.02))
		slaps.append(_slap(rng, rng.randf_range(1200.0, 1900.0), 0.0035, 0.02))
	var buf := PackedFloat32Array()
	buf.resize(frames + int(0.13 * RATE))
	var thump_rms := AudioDsp.rms(thumps[0])
	var slap_rms := maxf(AudioDsp.rms(slaps[0]), 1e-9)
	for k in count:
		var pos := fposmod((k + 0.03 * AudioDsp.gauss(rng)) * period, float(frames))
		var amp := (1.0 if k % 2 == 0 else 0.82) * rng.randf_range(0.85, 1.15)
		AudioDsp.ola(buf, pos, thumps[rng.randi() % 5], amp)
		AudioDsp.ola(buf, pos, slaps[rng.randi() % 5], amp * 0.5 * thump_rms / slap_rms)
		var rear := fposmod(pos + 0.41 * period, float(frames))
		AudioDsp.ola(buf, rear, thumps[rng.randi() % 5], amp * 0.6)
	var data := AudioDsp.fold(buf, frames)
	AudioDsp.normalize_rms(data, 0.17)
	return _clip(data, false, true, rate_hz)


static func _sweep(n: int, f_start: float, f_end: float, decay: float, attack: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := f_end + (f_start - f_end) * exp(-t / (decay * 0.6))
		phase += f / RATE
		out[i] = sin(TAU * phase) * (1.0 - exp(-t / attack)) * exp(-t / decay)
	return out


static func _rattle(buf: PackedFloat32Array, rng: RandomNumberGenerator, count: int, start: float, spread: float, gain: float) -> void:
	for k in count:
		var w := _slap(rng, rng.randf_range(1400.0, 3200.0), 0.002, 0.012)
		var pos := (start + rng.randf() * spread) * RATE
		if pos + w.size() + 2 < buf.size():
			AudioDsp.ola(buf, pos, w, gain * rng.randf_range(0.3, 1.0) / maxf(AudioDsp.peak(w), 1e-9))


static func bump(index: int) -> AudioClip:
	var rng := _rng(60 + index)
	var n := int(0.22 * RATE)
	var tune := 1.0 + 0.12 * (index - 1)
	var buf := _sweep(n, 105.0 * tune, 58.0 * tune, 0.05, 0.0015)
	AudioDsp.add_scaled(buf, _sweep(n, 210.0 * tune, 170.0 * tune, 0.02, 0.001), 0.35)
	var click := _slap(rng, 900.0, 0.004, 0.03)
	AudioDsp.ola(buf, 0.0, click, 0.5 / maxf(AudioDsp.peak(click), 1e-9))
	_rattle(buf, rng, 3, 0.01, 0.05, 0.12)
	AudioDsp.fade_tail(buf, 0.3)
	AudioDsp.normalize_peak(buf, 0.85)
	return _clip(buf, false, false)


static func land(index: int) -> AudioClip:
	var rng := _rng(70 + index)
	var n := int(0.5 * RATE)
	var tune := 1.0 + 0.1 * index
	var buf := _sweep(n, 78.0 * tune, 36.0 * tune, 0.13, 0.002)
	AudioDsp.add_scaled(buf, _sweep(n, 160.0 * tune, 120.0 * tune, 0.04, 0.001), 0.4)
	var whump := _slap(rng, 320.0, 0.05, 0.25)
	AudioDsp.ola(buf, 0.0, whump, 0.6 / maxf(AudioDsp.peak(whump), 1e-9))
	_rattle(buf, rng, 7, 0.01, 0.16, 0.14)
	AudioDsp.fade_tail(buf, 0.3)
	AudioDsp.normalize_peak(buf, 0.9)
	return _clip(buf, false, false)


static func curb_hit(index: int) -> AudioClip:
	var rng := _rng(80 + index)
	var n := int(0.16 * RATE)
	var tune := 1.0 + 0.1 * (index - 1)
	var buf := _sweep(n, 190.0 * tune, 95.0 * tune, 0.028, 0.0006)
	AudioDsp.add_scaled(buf, _sweep(n, 236.0, 228.0, 0.035, 0.0005), 0.5)
	var crack := _slap(rng, 1700.0, 0.0035, 0.025)
	AudioDsp.ola(buf, 0.0, crack, 0.8 / maxf(AudioDsp.peak(crack), 1e-9))
	AudioDsp.fade_tail(buf, 0.3)
	AudioDsp.normalize_peak(buf, 0.85)
	return _clip(buf, false, false)


static func offtrack() -> AudioClip:
	var rng := _rng(85)
	var n := int(0.5 * RATE)
	var buf := _sweep(n, 120.0, 60.0, 0.05, 0.001)
	var second := _sweep(n - int(0.09 * RATE), 85.0, 40.0, 0.1, 0.002)
	for i in second.size():
		buf[i + int(0.09 * RATE)] += second[i] * 1.1
	var dirt := _slap(rng, 500.0, 0.09, 0.4)
	AudioDsp.ola(buf, 0.02 * RATE, dirt, 0.45 / maxf(AudioDsp.peak(dirt), 1e-9))
	_rattle(buf, rng, 8, 0.0, 0.22, 0.12)
	AudioDsp.fade_tail(buf, 0.3)
	AudioDsp.normalize_peak(buf, 0.9)
	return _clip(buf, false, false)


static func rejoin() -> AudioClip:
	var rng := _rng(86)
	var n := int(0.14 * RATE)
	var buf := _sweep(n, 150.0, 90.0, 0.03, 0.0008)
	var slap := _slap(rng, 1100.0, 0.006, 0.04)
	AudioDsp.ola(buf, 0.0, slap, 0.6 / maxf(AudioDsp.peak(slap), 1e-9))
	AudioDsp.fade_tail(buf, 0.3)
	AudioDsp.normalize_peak(buf, 0.8)
	return _clip(buf, false, false)


static func shift(up: bool) -> AudioClip:
	var rng := _rng(90 + int(up))
	var n := int(0.12 * RATE)
	var buf := _sweep(n, 170.0 if up else 140.0, 110.0, 0.018, 0.0008)
	var gaps := [0.0, 0.014] if up else [0.0]
	for gap in gaps:
		var click := _slap(rng, rng.randf_range(2000.0, 2900.0), 0.0018, 0.012)
		AudioDsp.ola(buf, gap * RATE, click, 0.7 / maxf(AudioDsp.peak(click), 1e-9))
	AudioDsp.fade_tail(buf, 0.3)
	AudioDsp.normalize_peak(buf, 0.7)
	return _clip(buf, false, false)


static func chirp(index: int) -> AudioClip:
	var rng := _rng(95 + index)
	var n := int((0.14 + 0.05 * index) * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for ratio in [1.0, 1.33, 1.78]:
		var phase := rng.randf()
		var wobble := AudioDsp.smooth_random(n, 110.0, RATE, rng)
		var level := AudioDsp.smooth_random(n, 30.0, RATE, rng)
		var f0: float = (980.0 - 80.0 * index) * ratio
		for i in n:
			var t := float(i) / n
			phase += f0 * (1.03 - 0.06 * t + 0.04 * wobble[i]) / RATE
			phase -= floorf(phase)
			out[i] += sin(TAU * phase) * (0.7 + 0.5 * level[i]) / ratio
	var raw := AudioDsp.noise(n, rng)
	var bed := AudioDsp.filter(AudioDsp.filter(raw, AudioDsp.highpass(700.0, 0.7, RATE)), AudioDsp.lowpass(2600.0, 0.7, RATE))
	AudioDsp.add_scaled(out, bed, AudioDsp.rms(out) / maxf(AudioDsp.rms(bed), 1e-9) * 1.1)
	for i in n:
		var t := float(i) / RATE
		out[i] *= (1.0 - exp(-t / 0.004)) * exp(-t / (0.05 + 0.02 * index))
	AudioDsp.fade_tail(out, 0.3)
	AudioDsp.normalize_peak(out, 0.75)
	return _clip(out, false, false)


static func grip_tick() -> AudioClip:
	var rng := _rng(99)
	var n := int(0.06 * RATE)
	var buf := _slap(rng, 1300.0, 0.008, 0.06)
	AudioDsp.add_scaled(buf, _sweep(n, 260.0, 180.0, 0.012, 0.0008), AudioDsp.peak(buf) * 0.6)
	AudioDsp.fade_tail(buf, 0.3)
	AudioDsp.normalize_peak(buf, 0.6)
	return _clip(buf, false, false)
