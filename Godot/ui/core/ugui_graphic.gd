@tool
class_name UguiGraphic
extends UguiRect
## Graphic + CanvasRenderer colour (the tint written by CrossFadeColor).

@export var color := Color.WHITE:
	set(v):
		color = v
		queue_redraw()
@export var raycast_target := true
@export var graphic_enabled := true:
	set(v):
		graphic_enabled = v
		queue_redraw()

## CanvasRenderer.SetColor, multiplied in gamma space with the vertex colour.
var renderer_color := Color.WHITE:
	set(v):
		if v != renderer_color:
			renderer_color = v
			queue_redraw()

var _fade_from := Color.WHITE
var _fade_to := Color.WHITE
var _fade_t := -1.0
var _fade_len := 0.0


func final_color() -> Color:
	return color * renderer_color


## Graphic.CrossFadeColor(target, duration, ignoreTimeScale: true, useAlpha: true)
func cross_fade_color(to: Color, duration: float) -> void:
	if duration <= 0.0 or not is_visible_in_tree():
		_fade_t = -1.0
		renderer_color = to
		return
	if renderer_color == to:
		_fade_t = -1.0
		return
	_fade_from = renderer_color
	_fade_to = to
	_fade_t = 0.0
	_fade_len = duration
	set_process(true)


func _process(dt: float) -> void:
	if _fade_t >= 0.0:
		_fade_t += UiTween.unscaled(dt)
		var k := clampf(_fade_t / _fade_len, 0.0, 1.0)
		renderer_color = _fade_from.lerp(_fade_to, k)
		if k >= 1.0:
			_fade_t = -1.0
	if _is_3d:
		_push_3d()
	elif _fade_t < 0.0:
		set_process(false)
