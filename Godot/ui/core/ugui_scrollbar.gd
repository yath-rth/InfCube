class_name UguiScrollbar
extends UguiSelectable
## Scrollbar. direction: 0 left-right, 1 right-left, 2 bottom-top, 3 top-bottom.

signal value_changed(value: float)

@export var handle := NodePath()
@export var direction := 0
@export var bar_size := 0.2
@export var value := 0.0

var _offset := Vector2.ZERO
var _holding := false
var _hold_pos := Vector2.ZERO


func handle_rect() -> UguiRect:
	return get_node(handle) as UguiRect


func container() -> UguiRect:
	return handle_rect().get_parent() as UguiRect


func axis() -> int:
	return 0 if direction < 2 else 1


func reversed() -> bool:
	return direction == 1 or direction == 3


func _on_enable() -> void:
	super()
	update_visuals()


func set_size(v: float) -> void:
	bar_size = clampf(v, 0.0, 1.0)
	update_visuals()


func set_value(v: float, notify := true) -> void:
	if v == value:
		return
	value = v
	update_visuals()
	if notify:
		value_changed.emit(v)


func update_visuals() -> void:
	var a := axis()
	var mn := Vector2.ZERO
	var mx := Vector2.ONE
	var m := clampf(value, 0.0, 1.0) * (1.0 - bar_size)
	mn[a] = 1.0 - m - bar_size if reversed() else m
	mx[a] = 1.0 - m if reversed() else m + bar_size
	handle_rect().anchor_min_u = mn
	handle_rect().anchor_max_u = mx


func initialize_drag(ev: UguiEventSystem.Pointer) -> void:
	ev.use_threshold = false


func pointer_down(ev: Variant) -> void:
	if not interactable:
		return
	super(ev)
	_holding = true
	_hold_pos = ev.press_position


func pointer_up(ev: Variant) -> void:
	super(ev)
	_holding = false


func begin_drag(ev: UguiEventSystem.Pointer) -> void:
	_holding = false
	_offset = Vector2.ZERO
	var h := handle_rect()
	if h.contains_screen_point(ev.press_position):
		_offset = h.screen_to_local_u(ev.press_position) - h.rect_size * (Vector2(0.5, 0.5) - h.pivot)


func drag(ev: UguiEventSystem.Pointer) -> void:
	if interactable:
		_update_drag(ev.position)


func _update_drag(p: Vector2) -> void:
	var c := container()
	var h := handle_rect()
	var from_corner := c.screen_to_local_u(p) - _offset + c.rect_size * c.pivot
	var corner := from_corner - (h.rect_size - h.size_delta) * 0.5
	var a := axis()
	var remaining := c.rect_size[a] * (1.0 - bar_size)
	if remaining <= 0.0:
		return
	var v := corner[a] / remaining
	set_value(clampf(1.0 - v if reversed() else v, 0.0, 1.0))


func _process(_dt: float) -> void:
	if _holding and not handle_rect().contains_screen_point(_hold_pos):
		_offset = Vector2.ZERO
		_update_drag(_hold_pos)


func move(dir: Vector2i) -> void:
	var a := axis()
	if dir[a] == 0:
		super(dir)
		return
	var step := 0.1 * dir[a]
	set_value(clampf(value + (-step if reversed() else step), 0.0, 1.0))
