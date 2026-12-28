class_name UguiLinearLayoutGroup
extends UguiLayoutGroup
## HorizontalLayoutGroup / VerticalLayoutGroup.

@export var vertical := false
@export var spacing := 0.0
@export var force_expand := [true, true]
@export var control_size := [true, true]
@export var use_scale := [false, false]
@export var reverse_arrangement := false


func _child_sizes(c: UguiRect, axis: int) -> Vector3:
	var mn: float
	var pref: float
	var flex := 0.0
	if control_size[axis]:
		mn = UguiLayout.min_size(c, axis)
		pref = maxf(mn, UguiLayout.preferred_size(c, axis))
	else:
		mn = c.size_delta[axis]
		pref = mn
	if force_expand[axis]:
		flex = maxf(flex, 1.0)
	return Vector3(mn, pref, flex)


## [min, preferred, flexible] of the group.
func _totals(axis: int) -> Vector3:
	var pad := padding(axis)
	var t := Vector3(pad, pad, 0)
	var other := vertical != (axis == 1)
	var kids := layout_children()
	for c in kids:
		var s := _child_sizes(c, axis)
		if use_scale[axis]:
			s *= c.local_scale[axis]
		if other:
			t.x = maxf(s.x + pad, t.x)
			t.y = maxf(s.y + pad, t.y)
			t.z = maxf(s.z, t.z)
		else:
			t.x += s.x + spacing
			t.y += s.y + spacing
			t.z += s.z
	if not other and not kids.is_empty():
		t.x -= spacing
		t.y -= spacing
	t.y = maxf(t.x, t.y)
	return t


func total_preferred(axis: int) -> float:
	return _totals(axis).y


func total_min(axis: int) -> float:
	return _totals(axis).x


func set_layout(axis: int) -> bool:
	var sz := rect.rect_size[axis]
	var align := alignment_on(axis)
	var kids := layout_children()
	if reverse_arrangement:
		kids.reverse()
	if vertical != (axis == 1):
		var inner := sz - padding(axis)
		for c in kids:
			var s := _child_sizes(c, axis)
			var sc: float = c.local_scale[axis] if use_scale[axis] else 1.0
			var req := clampf(inner, s.x, sz if s.z > 0.0 else s.y)
			var off := start_offset(axis, req * sc)
			if control_size[axis]:
				set_child(c, axis, off, req, sc)
			else:
				set_child(c, axis, off + (req - c.size_delta[axis]) * align, c.size_delta[axis], sc)
		return false
	var t := _totals(axis)
	var pos := pad_start(axis)
	var flex_mult := 0.0
	var surplus := sz - t.y
	if surplus > 0.0:
		if t.z == 0.0:
			pos = start_offset(axis, t.y - padding(axis))
		else:
			flex_mult = surplus / t.z
	var k := 0.0
	if t.x != t.y:
		k = clampf((sz - t.x) / (t.y - t.x), 0.0, 1.0)
	for c in kids:
		var s := _child_sizes(c, axis)
		var sc: float = c.local_scale[axis] if use_scale[axis] else 1.0
		var cs := lerpf(s.x, s.y, k) + s.z * flex_mult
		if control_size[axis]:
			set_child(c, axis, pos, cs, sc)
		else:
			set_child(c, axis, pos + (cs - c.size_delta[axis]) * align, c.size_delta[axis], sc)
		pos += cs * sc + spacing
	return false
