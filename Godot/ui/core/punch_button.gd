class_name PunchButton
extends UguiComponent
## button.cs: scale reset to 1, then DOPunchScale(0.15, 0.1 s), unscaled time.

const STRENGTH := 0.15
const DURATION := 0.1

var _t := -1.0
var _keys := []


func on_click() -> void:
	rect.local_scale = Vector3.ONE
	_keys = UiTween.punch_keys(STRENGTH, DURATION)
	_t = 0.0


func _process(dt: float) -> void:
	if _t < 0.0:
		return
	_t += UiTween.unscaled(dt)
	rect.local_scale = Vector3.ONE * (1.0 + UiTween.punch_value(_keys, _t))
	if _t >= DURATION:
		rect.local_scale = Vector3.ONE
		_t = -1.0
