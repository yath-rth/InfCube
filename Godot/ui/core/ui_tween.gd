class_name UiTween
extends RefCounted
## The few DOTween pieces the UI uses. Every curve is DOTween's own formula.


static func unscaled(dt: float) -> float:
	# Engine.time_scale 0 gives dt 0, so fall back to the frame rate then.
	if Engine.time_scale > 0.0001:
		return dt / Engine.time_scale
	return 1.0 / maxf(Engine.get_frames_per_second(), 1.0)


static func out_quad(k: float) -> float:
	return -k * (k - 2.0)


static func out_bounce(k: float) -> float:
	if k < 1.0 / 2.75:
		return 7.5625 * k * k
	if k < 2.0 / 2.75:
		k -= 1.5 / 2.75
		return 7.5625 * k * k + 0.75
	if k < 2.5 / 2.75:
		k -= 2.25 / 2.75
		return 7.5625 * k * k + 0.9375
	k -= 2.625 / 2.75
	return 7.5625 * k * k + 0.984375


## DOPunchScale(Vector3.one * strength, duration, vibrato 10, elasticity 1) as an offset from the start value.
## `keys` is [[duration, end offset], ...], each segment eased with OutQuad.
static func punch_keys(strength: float, duration: float, vibrato := 10, elasticity := 1.0) -> Array:
	var iterations := int(vibrato * duration)
	if iterations < 2:
		iterations = 2
	var decay := strength / iterations
	var total := 0.0
	var d: Array[float] = []
	for i in iterations:
		var it := (i + 1) / float(iterations)
		d.append(duration * it)
		total += d[i]
	var out := []
	var s := strength
	for i in iterations:
		var to := 0.0
		if i < iterations - 1:
			if i == 0:
				to = strength
			elif i % 2 != 0:
				to = -s * elasticity
			else:
				to = s
			s -= decay
		out.append([d[i] * duration / total, to])
	return out


static func punch_value(keys: Array, t: float) -> float:
	var from := 0.0
	for k in keys:
		if t < k[0]:
			return lerpf(from, k[1], out_quad(t / k[0]))
		t -= k[0]
		from = k[1]
	return from
