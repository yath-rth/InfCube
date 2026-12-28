class_name MenuOpener
extends UguiComponent
## Menu.cs: when enabled, scales its objects from 0 to `size` one after another with OutBounce (unscaled time).

@export var objects: Array[NodePath] = []
@export var open_time := 1.0
@export var wait_time := 0.2
@export var target_size := Vector3.ONE

var _tweens := []  # [rect, start scale, elapsed]
var _next := -1
var _wait := 0.0


func _on_enable() -> void:
	_next = -1
	for p in objects:
		if p.is_empty():
			# A missing reference throws in Unity and ends the coroutine: nothing below it is animated.
			return
		(get_node(p) as UguiRect).local_scale = Vector3.ZERO
	_next = 0
	_wait = 0.0
	_start_next()


func _on_disable() -> void:
	_next = -1  # the coroutine dies with the object, running tweens keep going


func _start_next() -> void:
	if _next >= objects.size():
		_next = -1
		return
	var r := get_node(objects[_next]) as UguiRect
	_tweens.append([r, r.local_scale, 0.0])
	_next += 1


func _process(dt: float) -> void:
	dt = UiTween.unscaled(dt)
	for t: Array in _tweens.duplicate():
		t[2] += dt
		var k := clampf(t[2] / open_time, 0.0, 1.0)
		var from: Vector3 = t[1]
		(t[0] as UguiRect).local_scale = from + (target_size - from) * UiTween.out_bounce(k)
		if k >= 1.0:
			_tweens.erase(t)
	if _next >= 0:
		_wait += dt
		if _wait >= wait_time:
			_wait = 0.0
			_start_next()
