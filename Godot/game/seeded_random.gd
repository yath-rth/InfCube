class_name SeededRandom
extends RefCounted
## System.Random(seed): the subtractive generator of .NET/Mono, bit for bit. Not referenced by the scene.

const MBIG := 2147483647
const MSEED := 161803398

var _seed_array := PackedInt64Array()
var _inext := 0
var _inextp := 21


func _init(p_seed: int) -> void:
	_seed_array.resize(56)
	var subtraction := MBIG if p_seed == -2147483648 else absi(p_seed)
	var mj := MSEED - subtraction
	if mj < 0:
		mj += MBIG
	_seed_array[55] = mj
	var mk := 1
	for i in range(1, 55):
		var ii := (21 * i) % 55
		_seed_array[ii] = mk
		mk = mj - mk
		if mk < 0:
			mk += MBIG
		mj = _seed_array[ii]
	for k in range(1, 5):
		for i in range(1, 56):
			var v := _wrap32(_seed_array[i] - _seed_array[1 + (i + 30) % 55])
			_seed_array[i] = v + MBIG if v < 0 else v


static func _wrap32(v: int) -> int:
	return ((v + 0x80000000) & 0xFFFFFFFF) - 0x80000000


func _sample_int() -> int:
	_inext = _inext + 1 if _inext + 1 < 56 else 1
	_inextp = _inextp + 1 if _inextp + 1 < 56 else 1
	var v := _seed_array[_inext] - _seed_array[_inextp]
	if v == MBIG:
		v -= 1
	if v < 0:
		v += MBIG
	_seed_array[_inext] = v
	return v


func next() -> int:
	return _sample_int()


func next_max(max_value: int) -> int:
	return int(_sample_int() * (1.0 / MBIG) * max_value)


func next_range(min_value: int, max_value: int) -> int:
	return int(_sample_int() * (1.0 / MBIG) * (max_value - min_value)) + min_value


func next_float(min_value: float, max_value: float) -> float:
	return min_value + (max_value - min_value) * (_sample_int() * (1.0 / MBIG))
