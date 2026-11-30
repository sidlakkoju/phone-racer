class_name QrCode
extends RefCounted

const ECC_CODEWORDS_PER_BLOCK_M := [-1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26]
const NUM_BLOCKS_M := [-1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5]
const MAX_VERSION := 10
const FORMAT_ECC_BITS_M := 0

var version := 0
var size := 0
var _modules := PackedByteArray()
var _function := PackedByteArray()


static func encode(text: String) -> QrCode:
	var data := text.to_utf8_buffer()
	for v in range(1, MAX_VERSION + 1):
		var capacity_bits := _num_data_codewords(v) * 8
		var count_bits := 8 if v <= 9 else 16
		if 4 + count_bits + data.size() * 8 <= capacity_bits:
			var qr := QrCode.new()
			qr._build(v, data, count_bits)
			return qr
	push_error("QR payload too long: %d bytes" % data.size())
	return null


func is_dark(x: int, y: int) -> bool:
	return _modules[y * size + x] == 1


func _build(v: int, data: PackedByteArray, count_bits: int) -> void:
	version = v
	size = v * 4 + 17
	_modules.resize(size * size)
	_function.resize(size * size)
	var bits: Array[int] = []
	_append_bits(bits, 0x4, 4)
	_append_bits(bits, data.size(), count_bits)
	for b in data:
		_append_bits(bits, b, 8)
	var capacity_bits := _num_data_codewords(v) * 8
	_append_bits(bits, 0, mini(4, capacity_bits - bits.size()))
	_append_bits(bits, 0, (8 - bits.size() % 8) % 8)
	var pad := 0xEC
	while bits.size() < capacity_bits:
		_append_bits(bits, pad, 8)
		pad = 0x11 if pad == 0xEC else 0xEC
	var codewords := PackedByteArray()
	codewords.resize(bits.size() / 8)
	for i in bits.size():
		codewords[i >> 3] |= bits[i] << (7 - (i & 7))

	_draw_function_patterns()
	_draw_codewords(_add_ecc_and_interleave(codewords))
	var best_mask := 0
	var best_penalty := 1 << 30
	for mask in 8:
		_apply_mask(mask)
		_draw_format_bits(mask)
		var penalty := _penalty()
		if penalty < best_penalty:
			best_penalty = penalty
			best_mask = mask
		_apply_mask(mask)
	_apply_mask(best_mask)
	_draw_format_bits(best_mask)


static func _num_raw_data_modules(v: int) -> int:
	var result := (16 * v + 128) * v + 64
	if v >= 2:
		var num_align := v / 7 + 2
		result -= (25 * num_align - 10) * num_align - 55
		if v >= 7:
			result -= 36
	return result


static func _num_data_codewords(v: int) -> int:
	return _num_raw_data_modules(v) / 8 - ECC_CODEWORDS_PER_BLOCK_M[v] * NUM_BLOCKS_M[v]


static func _append_bits(bits: Array[int], value: int, length: int) -> void:
	for i in range(length - 1, -1, -1):
		bits.append((value >> i) & 1)


func _set_function(x: int, y: int, dark: bool) -> void:
	_modules[y * size + x] = 1 if dark else 0
	_function[y * size + x] = 1


func _draw_function_patterns() -> void:
	for i in size:
		_set_function(6, i, i % 2 == 0)
		_set_function(i, 6, i % 2 == 0)
	_draw_finder(3, 3)
	_draw_finder(size - 4, 3)
	_draw_finder(3, size - 4)
	var positions := _alignment_positions()
	var n := positions.size()
	for i in n:
		for j in n:
			if (i == 0 and j == 0) or (i == 0 and j == n - 1) or (i == n - 1 and j == 0):
				continue
			_draw_alignment(positions[i], positions[j])
	_draw_format_bits(0)
	_draw_version()


func _draw_finder(cx: int, cy: int) -> void:
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var x := cx + dx
			var y := cy + dy
			if x >= 0 and x < size and y >= 0 and y < size:
				var dist := maxi(absi(dx), absi(dy))
				_set_function(x, y, dist != 2 and dist != 4)


func _draw_alignment(cx: int, cy: int) -> void:
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			_set_function(cx + dx, cy + dy, maxi(absi(dx), absi(dy)) != 1)


func _alignment_positions() -> Array[int]:
	var result: Array[int] = []
	if version == 1:
		return result
	var num_align := version / 7 + 2
	var step := (version * 8 + num_align * 3 + 5) / (num_align * 4 - 4) * 2
	result.resize(num_align)
	result[0] = 6
	var pos := size - 7
	for i in range(num_align - 1, 0, -1):
		result[i] = pos
		pos -= step
	return result


func _draw_format_bits(mask: int) -> void:
	var data := FORMAT_ECC_BITS_M << 3 | mask
	var rem := data
	for i in 10:
		rem = (rem << 1) ^ ((rem >> 9) * 0x537)
	var bits := (data << 10 | rem) ^ 0x5412
	for i in range(0, 6):
		_set_function(8, i, _bit(bits, i))
	_set_function(8, 7, _bit(bits, 6))
	_set_function(8, 8, _bit(bits, 7))
	_set_function(7, 8, _bit(bits, 8))
	for i in range(9, 15):
		_set_function(14 - i, 8, _bit(bits, i))
	for i in range(0, 8):
		_set_function(size - 1 - i, 8, _bit(bits, i))
	for i in range(8, 15):
		_set_function(8, size - 15 + i, _bit(bits, i))
	_set_function(8, size - 8, true)


func _draw_version() -> void:
	if version < 7:
		return
	var rem := version
	for i in 12:
		rem = (rem << 1) ^ ((rem >> 11) * 0x1F25)
	var bits := version << 12 | rem
	for i in 18:
		var a := size - 11 + i % 3
		var b := i / 3
		_set_function(a, b, _bit(bits, i))
		_set_function(b, a, _bit(bits, i))


static func _bit(value: int, i: int) -> bool:
	return ((value >> i) & 1) != 0


func _add_ecc_and_interleave(data: PackedByteArray) -> PackedByteArray:
	var num_blocks: int = NUM_BLOCKS_M[version]
	var ecc_len: int = ECC_CODEWORDS_PER_BLOCK_M[version]
	var raw_codewords := _num_raw_data_modules(version) / 8
	var num_short := num_blocks - raw_codewords % num_blocks
	var short_len := raw_codewords / num_blocks
	var divisor := _rs_divisor(ecc_len)
	var blocks: Array[PackedByteArray] = []
	var k := 0
	for i in num_blocks:
		var data_len := short_len - ecc_len + (0 if i < num_short else 1)
		var block := data.slice(k, k + data_len)
		k += data_len
		var ecc := _rs_remainder(block, divisor)
		if i < num_short:
			block.append(0)
		block.append_array(ecc)
		blocks.append(block)
	var result := PackedByteArray()
	for i in blocks[0].size():
		for j in blocks.size():
			if i != short_len - ecc_len or j >= num_short:
				result.append(blocks[j][i])
	return result


static func _rs_divisor(degree: int) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(degree)
	result[degree - 1] = 1
	var root := 1
	for i in degree:
		for j in degree:
			result[j] = _gf_mul(result[j], root)
			if j + 1 < degree:
				result[j] ^= result[j + 1]
		root = _gf_mul(root, 0x02)
	return result


static func _rs_remainder(data: PackedByteArray, divisor: PackedByteArray) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(divisor.size())
	for b in data:
		var factor := b ^ result[0]
		result.remove_at(0)
		result.append(0)
		for i in result.size():
			result[i] ^= _gf_mul(divisor[i], factor)
	return result


static func _gf_mul(x: int, y: int) -> int:
	var z := 0
	for i in range(7, -1, -1):
		z = (z << 1) ^ ((z >> 7) * 0x11D)
		z ^= ((y >> i) & 1) * x
	return z & 0xFF


func _draw_codewords(data: PackedByteArray) -> void:
	var i := 0
	var total_bits := data.size() * 8
	var right := size - 1
	while right >= 1:
		if right == 6:
			right = 5
		for vert in size:
			for j in 2:
				var x := right - j
				var upward := ((right + 1) & 2) == 0
				var y := size - 1 - vert if upward else vert
				if _function[y * size + x] == 0 and i < total_bits:
					_modules[y * size + x] = (data[i >> 3] >> (7 - (i & 7))) & 1
					i += 1
		right -= 2


func _apply_mask(mask: int) -> void:
	for y in size:
		for x in size:
			if _function[y * size + x] == 1:
				continue
			var invert := false
			match mask:
				0: invert = (x + y) % 2 == 0
				1: invert = y % 2 == 0
				2: invert = x % 3 == 0
				3: invert = (x + y) % 3 == 0
				4: invert = (x / 3 + y / 2) % 2 == 0
				5: invert = x * y % 2 + x * y % 3 == 0
				6: invert = (x * y % 2 + x * y % 3) % 2 == 0
				7: invert = ((x + y) % 2 + x * y % 3) % 2 == 0
			if invert:
				_modules[y * size + x] ^= 1


func _penalty() -> int:
	var result := 0
	for horizontal in [true, false]:
		for a in size:
			var run := 1
			for b in range(1, size):
				var cur := _modules[(a * size + b) if horizontal else (b * size + a)]
				var prev := _modules[(a * size + b - 1) if horizontal else ((b - 1) * size + a)]
				if cur == prev:
					run += 1
					if run == 5:
						result += 3
					elif run > 5:
						result += 1
				else:
					run = 1
	var dark := 0
	for y in size:
		for x in size:
			var c := _modules[y * size + x]
			dark += c
			if x < size - 1 and y < size - 1:
				if c == _modules[y * size + x + 1] and c == _modules[(y + 1) * size + x] and c == _modules[(y + 1) * size + x + 1]:
					result += 3
	var total := size * size
	result += (absi(dark * 20 - total * 10) + total - 1) / total * 10
	return result
