class_name UnityMinMaxCurve extends Resource
## Unity ParticleSystem.MinMaxCurve. Keys are flat [time, value, in_slope, out_slope] rows evaluated as Unity's unweighted
## Hermite segments, clamped outside the key range. In the two-curve mode Unity multiplies BOTH curves by `scalar`
## (the serialized minScalar is unused there; checked against the real game).

enum Mode { CONSTANT, CURVE, TWO_CURVES, TWO_CONSTANTS }

@export var mode := Mode.CONSTANT
@export var scalar := 0.0
@export var min_scalar := 0.0
@export var max_keys := PackedFloat32Array()
@export var min_keys := PackedFloat32Array()


## `t` is the normalized time and `r` the random number in 0..1 of the "random between" modes.
func evaluate(t: float, r: float) -> float:
	match mode:
		Mode.CURVE:
			return scalar * hermite(max_keys, t)
		Mode.TWO_CURVES:
			return scalar * lerpf(hermite(min_keys, t), hermite(max_keys, t), r)
		Mode.TWO_CONSTANTS:
			return lerpf(min_scalar, scalar, r)
	return scalar


func is_zero() -> bool:
	return scalar == 0.0 and (mode != Mode.TWO_CONSTANTS or min_scalar == 0.0)


static func hermite(k: PackedFloat32Array, t: float) -> float:
	if t <= k[0]:
		return k[1]
	for i in range(4, k.size(), 4):
		if t <= k[i]:
			var d := k[i] - k[i - 4]
			var u := (t - k[i - 4]) / d
			var u2 := u * u
			var u3 := u2 * u
			return (2.0 * u3 - 3.0 * u2 + 1.0) * k[i - 3] + (u3 - 2.0 * u2 + u) * d * k[i - 1] \
				+ (3.0 * u2 - 2.0 * u3) * k[i + 1] + (u3 - u2) * d * k[i + 2]
	return k[k.size() - 3]
