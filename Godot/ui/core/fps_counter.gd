class_name FPSCounter
extends Node
## FPSCounter.cs (not in the enabled scene): average over the last 50 unscaled frame times.

@export var text := NodePath()

var _i := 0
var _dt := PackedFloat64Array()


func _init() -> void:
	_dt.resize(50)


func _process(dt: float) -> void:
	_dt[_i] = UiTween.unscaled(dt)
	_i = (_i + 1) % _dt.size()
	(get_node(text) as TmpText).text = str(roundi(calculate_fps()))


func calculate_fps() -> float:
	var total := 0.0
	for d in _dt:
		total += d
	return _dt.size() / total
