class_name EngineSynth
extends RefCounted

const RATE := 24000
const ANCHORS := 8
const MODE_OFF := 0
const MODE_ON := 1
const MODE_LIMITER := 2
const EXHAUST_FORMANTS := [[95.0, 4.0, 2.2], [185.0, 4.5, 1.6], [345.0, 5.0, 1.8], [610.0, 5.0, 1.3], [1080.0, 5.0, 1.0], [1900.0, 4.0, 0.7], [3100.0, 3.0, 0.45]]
const INTAKE_FORMANTS := [[170.0, 3.0, 1.5], [420.0, 4.0, 2.4], [760.0, 5.0, 2.0], [1350.0, 4.0, 1.2], [2400.0, 3.0, 0.5]]
const CROSS_BANKS := [0.0, 1.0, 1.0, 0.0, 1.0, 0.0, 0.0, 1.0]
const SCREAM_FORMANTS := [[2600.0, 6.0, 1.4], [4300.0, 6.0, 0.9]]


static func anchor_rpms(idle: float, redline: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in ANCHORS:
		out.append(idle * pow(redline / idle, float(i) / (ANCHORS - 1)))
	return out


static func firing_plan(cylinders: int, burble: float) -> Array:
	var personality := RandomNumberGenerator.new()
	personality.seed = 7919 + cylinders
	var plan := []
	var two_banks := cylinders >= 6 and cylinders % 2 == 0
	for k in cylinders:
		var angle := float(k) / cylinders
		var bank := 0.0
		var amp := 1.0
		var delay := 0.0
		if two_banks:
			bank = float(k % 2)
			if cylinders == 8:
				bank = lerpf(bank, CROSS_BANKS[k], burble)
			elif k % 2 == 1:
				angle += burble * 0.04 / cylinders * 6.0
		else:
			if k % 2 == 1:
				amp *= 1.0 - 0.3 * burble
				delay = 0.0011 * burble
		amp *= 1.0 + 0.05 * AudioDsp.gauss(personality)
		angle += 0.0012 * AudioDsp.gauss(personality)
		plan.append({"angle": angle, "bank": bank, "amp": amp, "delay": delay})
	if cylinders == 8 and burble > 0.0:
		for k in 8:
			var gap := 1.0
			for back in range(1, 8):
				if CROSS_BANKS[(k - back + 8) % 8] == CROSS_BANKS[k]:
					gap = back / 8.0
					break
			plan[k]["amp"] *= 1.0 + burble * 0.6 * (gap / 0.25 - 1.0)
	return [plan, two_banks]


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


static func ticks(count: int, rng: RandomNumberGenerator) -> Array:
	var out := []
	var n := int(0.004 * RATE)
	for k in count:
		var w := PackedFloat32Array()
		w.resize(n)
		var f1 := rng.randf_range(2400.0, 3200.0)
		var f2 := rng.randf_range(3900.0, 5200.0)
		for i in n:
			var t := float(i) / RATE
			w[i] = (sin(TAU * f1 * t) + 0.6 * sin(TAU * f2 * t)) * exp(-t / 0.0006) * (1.0 - exp(-t / 0.00008))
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


static func render_loop(spec: Dictionary) -> AudioClip:
	var rpm: float = spec["rpm"]
	var norm: float = spec["norm"]
	var mode: int = spec["mode"]
	var cylinders: int = spec["cylinders"]
	var burble: float = spec["burble"]
	var tone: float = spec["tone"]
	var rasp: float = spec["rasp"]
	var intake_level: float = spec["intake"]
	var crackle: float = spec["crackle"]
	var scream: float = spec.get("scream", 0.0)
	var on_load := mode != MODE_OFF
	var low := clampf(1.0 - norm / 0.28, 0.0, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + int(spec["index"]) * 17
	var voice_rng := RandomNumberGenerator.new()
	voice_rng.seed = 5000 + int(spec["index"]) * 31 + mode * 7

	var cycle_s := 120.0 / rpm
	var cycles := maxi(16, int(round(lerpf(3.4, 1.6, sqrt(norm)) / cycle_s)))
	if mode == MODE_LIMITER:
		cycles = int(round(2.0 / cycle_s))
	var frames := int(round(cycles * cycle_s * RATE))
	var cyc := float(frames) / cycles

	var planned := firing_plan(cylinders, burble)
	var plan: Array = planned[0]
	var two_banks: bool = planned[1]

	var rise := lerpf(0.00030, 0.00013, norm) / (0.6 + 0.8 * rasp)
	var decay := clampf(0.035 * cycle_s, 0.00045, 0.0045)
	var top_scale := 1.0 - 0.35 * norm * (1.0 - scream) + 0.6 * scream * pow(norm, 1.5)
	rise /= 1.0 + 0.6 * scream * norm
	var scream_here := scream * pow(norm, 1.2) * (1.0 if on_load else 0.4)
	if not on_load:
		rise *= 2.5
		decay *= 1.5
		top_scale *= 0.6
	rise *= 1.0 + (2.0 if on_load else 4.0) * low
	var wavelet_n := int(clampf(0.5 * cycle_s + 0.025, 0.03, 0.07) * RATE)
	var p := pulse(wavelet_n, rise, decay, (0.9 + 1.2 * rasp) if on_load else 0.3)
	var bank_wavelets := [shaped(p, EXHAUST_FORMANTS, tone, 1.0, top_scale, low, scream_here)]
	if two_banks:
		bank_wavelets.append(shaped(p, EXHAUST_FORMANTS, tone * 1.11, 1.0, top_scale, low, scream_here))
	var flow := noise_bursts(12, int(clampf(decay * 5.0, 0.004, 0.02) * RATE), decay * 1.5, 1700.0 * tone, voice_rng)
	var intake_width := clampf(0.08 * cycle_s, 0.0005, 0.005)
	var intake_n := int(clampf(0.4 * cycle_s + 0.02, 0.025, 0.05) * RATE)
	var ip := PackedFloat32Array()
	ip.resize(intake_n)
	for i in intake_n:
		var t := float(i) / RATE
		ip[i] = 0.5 - 0.5 * cos(TAU * t / intake_width) if t < intake_width else 0.0
	var intake_wavelet := shaped(ip, INTAKE_FORMANTS, lerpf(1.0, tone, 0.5), 0.6, 1.0, low)
	var intake_noise := noise_bursts(8, int(clampf(intake_width * 3.0, 0.003, 0.012) * RATE), intake_width, 1700.0, voice_rng)
	var tick_set := ticks(10, voice_rng)

	var pad := wavelet_n + 64
	var banks := []
	for b in bank_wavelets.size():
		var buf := PackedFloat32Array()
		buf.resize(frames + pad)
		banks.append(buf)
	var noise_buf := PackedFloat32Array()
	noise_buf.resize(frames + pad)
	var intake_buf := PackedFloat32Array()
	intake_buf.resize(frames + pad)
	var mech_buf := PackedFloat32Array()
	mech_buf.resize(frames + pad)

	var wander_scale := lerpf(0.012, 0.003, clampf(norm * 3.0, 0.0, 1.0)) - 0.003 * low
	var wander_m := [1, 2, 3, 5]
	var wander_a := []
	var wander_p := []
	for m in wander_m:
		wander_a.append(wander_scale * 0.5 * cycles / (TAU * m))
		wander_p.append(rng.randf() * TAU)

	var gate := PackedFloat32Array()
	gate.resize(cycles * 4)
	gate.fill(1.0)
	if mode == MODE_LIMITER:
		var q := 0
		while q < gate.size():
			var fire_len := voice_rng.randi_range(9, 12)
			var cut_len := voice_rng.randi_range(8, 11)
			for j in cut_len:
				if q + fire_len + j < gate.size():
					gate[q + fire_len + j] = 0.0
			q += fire_len + cut_len

	var amp_sigma := 0.045 if on_load else lerpf(0.22, 0.06, low)
	var time_sigma := 0.0008 if on_load else lerpf(0.0016, 0.0008, low)
	var misfire := 0.0 if on_load else 0.05 * (1.0 - low)
	var pop_chance := 0.0 if on_load else crackle * 0.008 * norm
	var prev_gate := 1.0
	for c in cycles:
		for k in plan.size():
			var cyl: Dictionary = plan[k]
			var jitter := AudioDsp.gauss(rng) * time_sigma
			var amp_jitter := AudioDsp.gauss(rng)
			var u: float = c + cyl["angle"] + jitter
			var warp := 0.0
			for m in wander_m.size():
				warp += wander_a[m] * sin(TAU * wander_m[m] * u / cycles + wander_p[m])
			var pos := (u + warp) * cyc + float(cyl["delay"]) * RATE
			pos = fposmod(pos, float(frames))
			var amp: float = cyl["amp"] * (1.0 + amp_sigma * amp_jitter)
			var noise_amp := 1.0
			var chance := voice_rng.randf()
			if chance < misfire:
				amp *= 0.15
			elif chance < misfire + pop_chance:
				amp *= 2.4
				noise_amp = 3.0
			var g := gate[int(fposmod(u, float(cycles)) * 4.0) % gate.size()]
			if g < 0.5:
				amp *= 0.1
				noise_amp = 0.2
			elif prev_gate < 0.5:
				amp *= 1.4
				noise_amp = 2.2
			prev_gate = g
			var bank: float = cyl["bank"]
			if two_banks:
				if bank < 0.999:
					AudioDsp.ola(banks[0], pos, bank_wavelets[0], amp * (1.0 - bank))
				if bank > 0.001:
					AudioDsp.ola(banks[1], pos + 0.0004 * RATE, bank_wavelets[1], amp * bank)
			else:
				AudioDsp.ola(banks[0], pos, bank_wavelets[0], amp)
			AudioDsp.ola(noise_buf, pos, flow[voice_rng.randi() % flow.size()], amp * noise_amp * voice_rng.randf_range(0.6, 1.4))
			var ipos := fposmod(pos + 0.47 * cyc, float(frames))
			var iamp := (1.0 + 0.03 * amp_jitter) * (0.75 if g < 0.5 else 1.0)
			AudioDsp.ola(intake_buf, ipos, intake_wavelet, iamp)
			AudioDsp.ola(intake_buf, ipos, intake_noise[voice_rng.randi() % intake_noise.size()], iamp * 0.05 * (1.0 - low) * voice_rng.randf_range(0.5, 1.5))
			for tick_offset in [0.21, 0.62]:
				var tpos := fposmod(pos + tick_offset * cyc, float(frames))
				AudioDsp.ola(mech_buf, tpos, tick_set[voice_rng.randi() % tick_set.size()], voice_rng.randf_range(0.4, 1.0))

	for b in banks.size():
		AudioDsp.fold(banks[b], frames)
	AudioDsp.fold(noise_buf, frames)
	AudioDsp.fold(intake_buf, frames)
	AudioDsp.fold(mech_buf, frames)

	var exhaust_rms := 0.0
	for b in banks.size():
		exhaust_rms += AudioDsp.rms(banks[b])
	exhaust_rms /= banks.size()
	var flow_rel := (0.035 + 0.11 * norm * norm) * (0.4 + 1.2 * rasp) * (1.0 if on_load else 0.4) * (1.0 - 0.92 * low)
	var noise_gain := flow_rel * exhaust_rms / maxf(AudioDsp.rms(noise_buf), 1e-9)
	var drive := (1.1 if on_load else 0.35 + 0.55 * low) / (exhaust_rms * 3.0)
	var intake_rel := intake_level * (0.25 + (0.55 + 0.35 * scream) * pow(norm, 1.5)) if on_load else 0.05
	var mech_rel := ((0.04 + 0.04 * norm) if on_load else (0.10 + 0.06 * norm)) * (1.0 - 0.9 * low)
	var whine_rel := (0.012 + 0.025 * norm) * (1.0 - low)
	var sat_level := drive * exhaust_rms / sqrt(1.0 + drive * drive * exhaust_rms * exhaust_rms)
	var intake_gain := intake_rel * sat_level / maxf(AudioDsp.rms(intake_buf), 1e-9)
	var mech_gain := mech_rel * sat_level / maxf(AudioDsp.rms(mech_buf), 1e-9)
	var whine_a := TAU * 23.0 * cycles / frames
	var whine_b := TAU * 37.0 * cycles / frames
	var whine_gain := whine_rel * sat_level
	var a: PackedFloat32Array = banks[0]
	var b2: PackedFloat32Array = banks[banks.size() - 1]
	var second_noise := 0.8 if banks.size() > 1 else 1.0
	var both := PackedFloat32Array()
	both.resize(frames * 2)
	var sum_l := 0.0
	var sum_r := 0.0
	var power := 0.0
	var lowpassed := PackedFloat32Array()
	if low > 0.02:
		lowpassed.resize(frames * 2)
	for i in frames:
		var n := noise_buf[i] * noise_gain
		var xa := (a[i] + n) * drive
		xa = xa / sqrt(1.0 + xa * xa)
		var xb := (b2[i] + n * second_noise) * drive
		xb = xb / sqrt(1.0 + xb * xb)
		var mid := intake_buf[i] * intake_gain + mech_buf[i] * mech_gain + whine_gain * (sin(whine_a * i) + 0.5 * sin(whine_b * i))
		var l := xa * 0.8 + xb * 0.5 + mid
		var r := xa * 0.5 + xb * 0.8 + mid
		both[i * 2] = l
		both[i * 2 + 1] = r
		sum_l += l
		sum_r += r
		power += l * l + r * r
	if low > 0.02:
		var cutoff := lerpf(7000.0, 1700.0 if on_load else 1000.0, pow(low, 0.6))
		var lp := AudioDsp.lowpass(cutoff, 0.6, RATE)
		var b0 := lp[0]
		var b1 := lp[1]
		var b2c := lp[2]
		var a1 := lp[3]
		var a2 := lp[4]
		sum_l = 0.0
		sum_r = 0.0
		power = 0.0
		for ch in 2:
			var z1 := 0.0
			var z2 := 0.0
			for pass_index in 2:
				for i in range(frames - 2000 if pass_index == 0 else 0, frames):
					var x := both[i * 2 + ch]
					var y := b0 * x + z1
					z1 = b1 * x - a1 * y + z2
					z2 = b2c * x - a2 * y
					if pass_index == 1:
						lowpassed[i * 2 + ch] = y
		for i in frames:
			var l := lowpassed[i * 2]
			var r := lowpassed[i * 2 + 1]
			sum_l += l
			sum_r += r
			power += l * l + r * r
		both = lowpassed
	var dc_l := sum_l / frames
	var dc_r := sum_r / frames
	var level := sqrt(maxf(power / (2.0 * frames) - (dc_l * dc_l + dc_r * dc_r) * 0.5, 1e-12))
	var gain := loop_level(norm, mode) / level
	var cap := 0.92
	var knee := cap * 0.7
	var bytes := PackedByteArray()
	bytes.resize(frames * 4)
	var keep: bool = spec.get("keep_float", false)
	for i in frames * 2:
		var x := (both[i] - (dc_l if i % 2 == 0 else dc_r)) * gain
		var mag := absf(x)
		if mag > knee:
			mag = knee + (cap - knee) * tanh((mag - knee) / (cap - knee))
			x = mag if x > 0.0 else -mag
		if keep:
			both[i] = x
		bytes.encode_s16(i * 2, int(x * 32767.0))
	var clip := AudioClip.new()
	clip.rate = RATE
	clip.stereo = true
	clip.frames = frames
	clip.anchor = cycles * 120.0 * RATE / frames
	clip.bytes = bytes
	if keep:
		clip.data = both
	return clip


static func loop_level(norm: float, mode: int) -> float:
	if mode == MODE_OFF:
		return 0.2 * lerpf(0.30, 0.42, norm) * (1.0 + 0.25 * clampf(1.0 - norm / 0.28, 0.0, 1.0))
	if mode == MODE_LIMITER:
		return 0.18
	return 0.2 * lerpf(0.45, 1.0, pow(norm, 0.9))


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
