class_name AudioDsp
extends RefCounted


static func bandpass(f: float, q: float, rate: float) -> PackedFloat64Array:
	var w := TAU * minf(f, rate * 0.45) / rate
	var alpha := sin(w) / (2.0 * q)
	var a0 := 1.0 + alpha
	return PackedFloat64Array([alpha / a0, 0.0, -alpha / a0, -2.0 * cos(w) / a0, (1.0 - alpha) / a0])


static func lowpass(f: float, q: float, rate: float) -> PackedFloat64Array:
	var w := TAU * minf(f, rate * 0.45) / rate
	var alpha := sin(w) / (2.0 * q)
	var c := cos(w)
	var a0 := 1.0 + alpha
	return PackedFloat64Array([(1.0 - c) * 0.5 / a0, (1.0 - c) / a0, (1.0 - c) * 0.5 / a0, -2.0 * c / a0, (1.0 - alpha) / a0])


static func highpass(f: float, q: float, rate: float) -> PackedFloat64Array:
	var w := TAU * minf(f, rate * 0.45) / rate
	var alpha := sin(w) / (2.0 * q)
	var c := cos(w)
	var a0 := 1.0 + alpha
	return PackedFloat64Array([(1.0 + c) * 0.5 / a0, -(1.0 + c) / a0, (1.0 + c) * 0.5 / a0, -2.0 * c / a0, (1.0 - alpha) / a0])


static func filter_add(src: PackedFloat32Array, dst: PackedFloat32Array, coef: PackedFloat64Array, gain: float) -> void:
	var b0 := coef[0] * gain
	var b1 := coef[1] * gain
	var b2 := coef[2] * gain
	var a1 := coef[3]
	var a2 := coef[4]
	var z1 := 0.0
	var z2 := 0.0
	var n := src.size()
	for i in n:
		var x := src[i]
		var y := b0 * x + z1
		z1 = b1 * x - a1 * y + z2
		z2 = b2 * x - a2 * y
		dst[i] += y


static func filter(src: PackedFloat32Array, coef: PackedFloat64Array, warm := 0) -> PackedFloat32Array:
	var b0 := coef[0]
	var b1 := coef[1]
	var b2 := coef[2]
	var a1 := coef[3]
	var a2 := coef[4]
	var z1 := 0.0
	var z2 := 0.0
	var n := src.size()
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n - warm, n):
		var x := src[i]
		var y := b0 * x + z1
		z1 = b1 * x - a1 * y + z2
		z2 = b2 * x - a2 * y
	for i in n:
		var x := src[i]
		var y := b0 * x + z1
		z1 = b1 * x - a1 * y + z2
		z2 = b2 * x - a2 * y
		out[i] = y
	return out


static func noise(n: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = rng.randf() * 2.0 - 1.0
	return out


static func smooth_random(n: int, knot_hz: float, rate: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var knots := maxi(2, int(round(n / rate * knot_hz)))
	var values := PackedFloat32Array()
	values.resize(knots + 1)
	for k in knots:
		values[k] = rng.randf() * 2.0 - 1.0
	values[knots] = values[0]
	var out := PackedFloat32Array()
	out.resize(n)
	var scale := float(knots) / n
	for i in n:
		var p := i * scale
		var k := int(p)
		var f := p - k
		f = f * f * (3.0 - 2.0 * f)
		out[i] = values[k] + (values[k + 1] - values[k]) * f
	return out


static func rms(buf: PackedFloat32Array) -> float:
	var sum := 0.0
	var n := buf.size()
	for i in n:
		sum += buf[i] * buf[i]
	return sqrt(sum / maxi(n, 1))


static func peak(buf: PackedFloat32Array) -> float:
	var p := 0.0
	for i in buf.size():
		p = maxf(p, absf(buf[i]))
	return p


static func remove_dc(buf: PackedFloat32Array) -> void:
	var sum := 0.0
	var n := buf.size()
	for i in n:
		sum += buf[i]
	var mean := sum / maxi(n, 1)
	for i in n:
		buf[i] -= mean


static func scale(buf: PackedFloat32Array, g: float) -> void:
	for i in buf.size():
		buf[i] *= g


static func normalize_rms(buf: PackedFloat32Array, target: float, peak_cap := 0.92) -> void:
	var r := rms(buf)
	if r < 1e-9:
		return
	var g := target / r
	var p := peak(buf) * g
	if p > peak_cap:
		var knee := peak_cap * 0.7
		for i in buf.size():
			var x := buf[i] * g
			var a := absf(x)
			if a > knee:
				a = knee + (peak_cap - knee) * tanh((a - knee) / (peak_cap - knee))
				x = a if x > 0.0 else -a
			buf[i] = x
	else:
		scale(buf, g)


static func normalize_peak(buf: PackedFloat32Array, target: float) -> void:
	var p := peak(buf)
	if p > 1e-9:
		scale(buf, target / p)


static func add_scaled(dst: PackedFloat32Array, src: PackedFloat32Array, g: float) -> void:
	var n := mini(dst.size(), src.size())
	for i in n:
		dst[i] += src[i] * g


static func ola(dst: PackedFloat32Array, pos: float, w: PackedFloat32Array, amp: float) -> void:
	var i0 := int(pos)
	var f := pos - i0
	var g0 := amp * (1.0 - f)
	var g1 := amp * f
	var n := w.size()
	var prev := 0.0
	for j in n:
		var x := w[j]
		dst[i0 + j] += g0 * x + g1 * prev
		prev = x
	dst[i0 + n] += g1 * prev


static func fold(buf: PackedFloat32Array, frames: int) -> PackedFloat32Array:
	var n := buf.size()
	for i in range(frames, n):
		buf[i % frames] += buf[i]
	buf.resize(frames)
	return buf


static func seamless(buf: PackedFloat32Array, frames: int) -> PackedFloat32Array:
	var x := buf.size() - frames
	for i in x:
		var t := float(i) / x
		buf[i] = buf[i] * sin(t * PI * 0.5) + buf[frames + i] * cos(t * PI * 0.5)
	buf.resize(frames)
	return buf


static func fade_tail(buf: PackedFloat32Array, fraction: float) -> void:
	var n := buf.size()
	var start := int(n * (1.0 - fraction))
	for i in range(start, n):
		var t := float(i - start) / (n - start)
		buf[i] *= 0.5 + 0.5 * cos(t * PI)


static func interleave(l: PackedFloat32Array, r: PackedFloat32Array) -> PackedFloat32Array:
	var n := l.size()
	var out := PackedFloat32Array()
	out.resize(n * 2)
	for i in n:
		out[i * 2] = l[i]
		out[i * 2 + 1] = r[i]
	return out


static func gauss(rng: RandomNumberGenerator) -> float:
	return clampf(rng.randfn(0.0, 1.0), -3.0, 3.0)
