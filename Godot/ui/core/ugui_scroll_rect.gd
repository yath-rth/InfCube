class_name UguiScrollRect
extends UguiLayout
## ScrollRect with elastic movement and an optional horizontal scrollbar in "Auto Hide And Expand Viewport" mode.
## (No scroll view of the game uses a vertical scrollbar.)

@export var content := NodePath()
@export var viewport := NodePath()
@export var horizontal := true
@export var vertical := true
@export var elasticity := 0.1
@export var inertia := true
@export var deceleration_rate := 0.135
@export var scroll_sensitivity := 1.0
@export var horizontal_scrollbar := NodePath()
@export var horizontal_scrollbar_spacing := 0.0

var velocity := Vector2.ZERO
var _dragging := false
var _scrolling := false
var _pointer_start := Vector2.ZERO
var _content_start := Vector2.ZERO
var _prev_position := Vector2.ZERO
var _prev := []
var _view := Rect2()
var _cont := Rect2()


func order() -> int:
	return 2


func content_rect() -> UguiRect:
	return get_node(content) as UguiRect


func view_rect() -> UguiRect:
	return get_node(viewport) as UguiRect


func scrollbar() -> UguiScrollbar:
	if horizontal_scrollbar.is_empty():
		return null
	return (get_node(horizontal_scrollbar) as UguiRect).component(UguiScrollbar) as UguiScrollbar


func _on_enable() -> void:
	var b := scrollbar()
	if b and not b.value_changed.is_connected(_on_bar):
		b.value_changed.connect(_on_bar)
	_prev = []


func _on_disable() -> void:
	velocity = Vector2.ZERO
	_dragging = false
	_scrolling = false


func _on_bar(v: float) -> void:
	set_normalized(v, 0)


## Content bounds in view space (origin at the view's pivot, y up) before padding to the view size.
func _raw_bounds() -> void:
	var v := view_rect()
	var c := content_rect()
	_view = Rect2(-v.rect_size * v.pivot, v.rect_size)
	var piv := v.rect_size * (c.anchor_min_u + (c.anchor_max_u - c.anchor_min_u) * c.pivot) + c.anchored_position - v.rect_size * v.pivot
	_cont = Rect2(piv - c.rect_size * c.pivot, c.rect_size)


func _update_bounds() -> void:
	_raw_bounds()
	var c := content_rect()
	for a in 2:
		var excess := _view.size[a] - _cont.size[a]
		if excess > 0.0:
			# AdjustBounds: pad the content to the view size around its pivot.
			_cont.position[a] -= excess * c.pivot[a]
			_cont.size[a] = _view.size[a]


func _h_needed() -> bool:
	return _cont.size.x > _view.size.x + 0.01


func set_layout(axis: int) -> bool:
	if axis == 1 or horizontal_scrollbar.is_empty():
		return false
	var v := view_rect()
	v.anchor_min_u = Vector2.ZERO
	v.anchor_max_u = Vector2.ONE
	v.anchored_position = Vector2.ZERO
	# Full size first to see whether the content fits, then make room for the bar.
	var sd := v.size_delta
	v.size_delta = Vector2.ZERO
	v.solve(rect.rect_size)
	_raw_bounds()
	if _h_needed():
		v.size_delta = Vector2(0, -((get_node(horizontal_scrollbar) as UguiRect).rect_size.y + horizontal_scrollbar_spacing))
	if v.size_delta != sd:
		v.solve(rect.rect_size)
	return false


func _offset(delta := Vector2.ZERO) -> Vector2:
	var o := Vector2.ZERO
	if horizontal:
		var mx := _view.end.x - (_cont.end.x + delta.x)
		var mn := _view.position.x - (_cont.position.x + delta.x)
		if mn < -0.001:
			o.x = mn
		elif mx > 0.001:
			o.x = mx
	if vertical:
		var mx := _view.end.y - (_cont.end.y + delta.y)
		var mn := _view.position.y - (_cont.position.y + delta.y)
		if mx > 0.001:
			o.y = mx
		elif mn < -0.001:
			o.y = mn
	return o


func _set_position(p: Vector2) -> void:
	var c := content_rect()
	if not horizontal:
		p.x = c.anchored_position.x
	if not vertical:
		p.y = c.anchored_position.y
	if p != c.anchored_position:
		c.anchored_position = p
		_update_bounds()


func normalized(a: int) -> float:
	_update_bounds()
	if _cont.size[a] <= _view.size[a] or is_equal_approx(_cont.size[a], _view.size[a]):
		return 1.0 if _view.position[a] > _cont.position[a] else 0.0
	return (_view.position[a] - _cont.position[a]) / (_cont.size[a] - _view.size[a])


func set_normalized(v: float, a: int) -> void:
	_update_bounds()
	var hidden := _cont.size[a] - _view.size[a]
	var c := content_rect()
	var p := c.anchored_position
	var n := p[a] + _view.position[a] - v * hidden - _cont.position[a]
	if absf(p[a] - n) > 0.01:
		p[a] = n
		c.anchored_position = p
		velocity[a] = 0.0
		_update_bounds()


static func rubber_delta(over: float, view_size: float) -> float:
	return (1.0 - (1.0 / ((absf(over) * 0.55 / view_size) + 1.0))) * view_size * signf(over)


func scroll(ev: UguiEventSystem.Pointer) -> void:
	_update_bounds()
	var d := ev.scroll
	d.y *= -1.0
	if vertical and not horizontal:
		if absf(d.x) > absf(d.y):
			d.y = d.x
		d.x = 0.0
	if horizontal and not vertical:
		if absf(d.y) > absf(d.x):
			d.x = d.y
		d.y = 0.0
	_scrolling = true
	_set_position(content_rect().anchored_position + d * scroll_sensitivity)


func initialize_drag(_ev: Variant) -> void:
	velocity = Vector2.ZERO


func begin_drag(ev: UguiEventSystem.Pointer) -> void:
	_update_bounds()
	_pointer_start = view_rect().screen_to_local_u(ev.position)
	_content_start = content_rect().anchored_position
	_dragging = true


func end_drag(_ev: Variant) -> void:
	_dragging = false


func drag(ev: UguiEventSystem.Pointer) -> void:
	if not _dragging:
		return
	_update_bounds()
	var p := _content_start + view_rect().screen_to_local_u(ev.position) - _pointer_start
	var o := _offset(p - content_rect().anchored_position)
	p += o
	for a in 2:
		if o[a] != 0.0:
			p[a] -= rubber_delta(o[a], _view.size[a])
	_set_position(p)


## Mathf.SmoothDamp with infinite max speed. Returns [value, velocity].
static func smooth_damp(cur: float, target: float, vel: float, time: float, dt: float) -> Array:
	time = maxf(0.0001, time)
	var omega := 2.0 / time
	var x := omega * dt
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := cur - target
	var temp := (vel + omega * change) * dt
	vel = (vel - omega * temp) * e
	var out := target + (change + temp) * e
	if (target - cur > 0.0) == (out > target):
		out = target
		vel = 0.0
	return [out, vel]


func _process(dt: float) -> void:
	if not _on:
		return
	if rect.canvas.dirty:
		rect.canvas.solve_now()
	dt = UiTween.unscaled(dt)
	_update_bounds()
	var c := content_rect()
	var o := _offset()
	if dt > 0.0:
		if not _dragging and (o != Vector2.ZERO or velocity != Vector2.ZERO):
			var p := c.anchored_position
			for a in 2:
				if o[a] != 0.0:
					var r := smooth_damp(p[a], p[a] + o[a], velocity[a], elasticity * (3.0 if _scrolling else 1.0), dt)
					p[a] = r[0]
					velocity[a] = 0.0 if absf(r[1]) < 1.0 else r[1]
				elif inertia:
					velocity[a] *= pow(deceleration_rate, dt)
					if absf(velocity[a]) < 1.0:
						velocity[a] = 0.0
					p[a] += velocity[a] * dt
				else:
					velocity[a] = 0.0
			_set_position(p)
		if _dragging and inertia:
			velocity = velocity.lerp((c.anchored_position - _prev_position) / dt, minf(dt * 10.0, 1.0))
	var state := [_view, _cont, c.anchored_position]
	var b := scrollbar()
	if state != _prev:
		if b:
			b.set_size((_view.size.x - absf(o.x)) / _cont.size.x if _cont.size.x > 0.0 else 1.0)
			b.set_value(normalized(0))
		_prev = [_view, _cont, c.anchored_position]
		_prev_position = c.anchored_position
	if b and b.rect.visible != _h_needed():
		b.rect.visible = _h_needed()
	_scrolling = false
