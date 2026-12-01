class_name EngineSynth
extends RefCounted

const RATE := 24000
const EXHAUST_FORMANTS := [[95.0, 4.0, 2.2], [185.0, 4.5, 1.6], [345.0, 5.0, 1.8], [610.0, 5.0, 1.3], [1080.0, 5.0, 1.0], [1900.0, 4.0, 0.7], [3100.0, 3.0, 0.45]]
const SCREAM_FORMANTS := [[2600.0, 6.0, 1.4], [4300.0, 6.0, 0.9]]


static func pulse(n: int, rise: float, decay: float, spike := 0.0) -> PackedFloat32Array:
	var p := PackedFloat32Array()
	p.resize(n)
	var peak := 0.0
	var spike_decay := decay * 0.22
	for i in n:
		var t := float(i) / RATE
		var v := (1.0 - exp(-t / rise)) * (exp(-t / decay) + spike * exp(-t / spike_decay))
		p[i] = v
		peak = maxf(peak, v)
	AudioDsp.scale(p, 1.0 / maxf(peak, 1e-6))
	return p


static func shaped(p: PackedFloat32Array, formants: Array, tone: float, direct: float, top_scale: float, low := 0.0, scream := 0.0) -> PackedFloat32Array:
	var n := p.size()
	var w := PackedFloat32Array()
	w.resize(n)
	AudioDsp.filter_add(p, w, AudioDsp.highpass(55.0, 0.7, RATE), direct)
	for f in formants:
		var gain: float = f[2] * (top_scale if f[0] > 1500.0 else 1.0)
		if f[0] > 500.0:
			gain *= 1.0 - 0.85 * low
		elif f[0] < 150.0:
			gain *= 1.0 + 0.5 * low
		else:
			gain *= 1.0 + 0.9 * low
		AudioDsp.filter_add(p, w, AudioDsp.bandpass(f[0] * tone, f[1], RATE), gain)
	if scream > 0.0:
		for f in SCREAM_FORMANTS:
			AudioDsp.filter_add(p, w, AudioDsp.bandpass(f[0] * lerpf(1.0, tone, 0.3), f[1], RATE), f[2] * scream * (1.0 - low))
	AudioDsp.fade_tail(w, 0.3)
	return w


static func noise_bursts(count: int, length: int, decay: float, center: float, rng: RandomNumberGenerator) -> Array:
	var out := []
	var bp := AudioDsp.bandpass(center, 0.8, RATE)
	for k in count:
		var raw := AudioDsp.noise(length, rng)
		for i in length:
			var t := float(i) / RATE
			raw[i] *= (1.0 - exp(-t / 0.0003)) * exp(-t / decay)
		var w := PackedFloat32Array()
		w.resize(length)
		AudioDsp.filter_add(raw, w, bp, 1.0)
		AudioDsp.fade_tail(w, 0.3)
		AudioDsp.scale(w, 1.0 / maxf(AudioDsp.rms(w), 1e-6))
		out.append(w)
	return out


static func saturate(buf: PackedFloat32Array, drive: float) -> void:
	var r := AudioDsp.rms(buf)
	if r < 1e-9:
		return
	var g := drive / (r * 3.0)
	for i in buf.size():
		var x := buf[i] * g
		buf[i] = x / sqrt(1.0 + x * x)


static func render_pop(index: int, tone: float) -> AudioClip:
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + index * 13
	var n := int(0.16 * RATE)
	var wavelet_n := int(0.07 * RATE)
	var p := pulse(wavelet_n, 0.00009, rng.randf_range(0.0006, 0.0014))
	var w := shaped(p, EXHAUST_FORMANTS, tone * rng.randf_range(0.95, 1.15), 1.0, 1.0)
	var bursts := noise_bursts(3, int(0.012 * RATE), 0.003, 2200.0 * tone, rng)
	var buf := PackedFloat32Array()
	buf.resize(n + wavelet_n + 64)
	var hits := 1 + index % 3
	var t := 0.002
	var body_rms := AudioDsp.rms(w)
	for h in hits:
		var amp := rng.randf_range(0.5, 1.0) * (1.0 if h == 0 else 0.6)
		AudioDsp.ola(buf, t * RATE, w, amp)
		AudioDsp.ola(buf, t * RATE, bursts[h % bursts.size()], amp * body_rms * 2.0)
		t += rng.randf_range(0.012, 0.035)
	buf.resize(n)
	AudioDsp.fade_tail(buf, 0.25)
	saturate(buf, 1.2)
	AudioDsp.normalize_peak(buf, 0.8)
	var clip := AudioClip.new()
	clip.rate = RATE
	clip.loop = false
	clip.frames = n
	clip.data = buf
	return clip
