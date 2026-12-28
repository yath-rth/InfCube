class_name UguiLayoutGroup
extends UguiLayout
## LayoutGroup base: padding, alignment and the child setters.

@export var pad_left := 0
@export var pad_right := 0
@export var pad_top := 0
@export var pad_bottom := 0
## TextAnchor: 0 upper left ... 8 lower right.
@export var child_alignment := 0


func padding(axis: int) -> float:
	return float(pad_left + pad_right) if axis == 0 else float(pad_top + pad_bottom)


func pad_start(axis: int) -> float:
	return float(pad_left) if axis == 0 else float(pad_top)


func alignment_on(axis: int) -> float:
	@warning_ignore("integer_division")
	return (child_alignment % 3) * 0.5 if axis == 0 else (child_alignment / 3) * 0.5


func start_offset(axis: int, required_without_padding: float) -> float:
	var surplus := rect.rect_size[axis] - (required_without_padding + padding(axis))
	return pad_start(axis) + surplus * alignment_on(axis)


func total_preferred(_axis: int) -> float:
	return 0.0


func total_min(_axis: int) -> float:
	return 0.0


func layout_children() -> Array[UguiRect]:
	var out: Array[UguiRect] = []
	for c in rect.child_rects():
		if c.visible and not c.has_meta(&"ignore_layout"):
			out.append(c)
	return out


func set_child(c: UguiRect, axis: int, pos: float, child_size: float, child_scale: float) -> void:
	c.anchor_min_u = Vector2(0, 1)
	c.anchor_max_u = Vector2(0, 1)
	var sd := c.size_delta
	sd[axis] = child_size
	c.size_delta = sd
	var ap := c.anchored_position
	if axis == 0:
		ap.x = pos + child_size * c.pivot.x * child_scale
	else:
		ap.y = -pos - child_size * (1.0 - c.pivot.y) * child_scale
	c.anchored_position = ap
