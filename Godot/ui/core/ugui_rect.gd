@tool
class_name UguiRect
extends Control
## A uGUI RectTransform. Positions are solved with Unity's rect maths (origin lower-left, y up, signed
## sizes) and then written to the Control, because Control anchors clamp negative sizes.
## "active" in Unity is `visible` here.

@export var anchor_min_u := Vector2(0.5, 0.5):
	set(v):
		if v != anchor_min_u:
			anchor_min_u = v
			_mark()
@export var anchor_max_u := Vector2(0.5, 0.5):
	set(v):
		if v != anchor_max_u:
			anchor_max_u = v
			_mark()
@export var anchored_position := Vector2.ZERO:
	set(v):
		if v != anchored_position:
			anchored_position = v
			_mark()
@export var size_delta := Vector2.ZERO:
	set(v):
		if v != size_delta:
			size_delta = v
			_mark()
@export var pivot := Vector2(0.5, 0.5):
	set(v):
		if v != pivot:
			pivot = v
			_mark()
## Unity localScale (z only matters for nodes rotated around x/y).
@export var local_scale := Vector3.ONE:
	set(v):
		if v != local_scale:
			local_scale = v
			_apply_transform()
			var p := get_parent()
			if p is UguiRect and p.has_layout_group():
				_mark()
## Unity localRotation.
@export var local_rotation := Quaternion.IDENTITY:
	set(v):
		if v != local_rotation:
			local_rotation = v
			_is_3d = absf(v.x) > 1e-6 or absf(v.y) > 1e-6
			_apply_transform()

## Solved signed size (RectTransform.rect.size).
@export_storage var rect_size := Vector2(100, 100)

var canvas: UguiCanvas
var _is_3d := false
var _layout: Array = []  # UguiLayout components on this object
var _components: Array = []


func _enter_tree() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	_is_3d = absf(local_rotation.x) > 1e-6 or absf(local_rotation.y) > 1e-6
	var n := get_parent()
	while n != null and not (n is UguiCanvas):
		n = n.get_parent()
	canvas = n as UguiCanvas
	if not Engine.is_editor_hint():
		if not visibility_changed.is_connected(_on_visibility):
			visibility_changed.connect(_on_visibility)
		_mark()


func _exit_tree() -> void:
	_mark()
	canvas = null


func _on_visibility() -> void:
	_mark()


func register_component(c: UguiComponent) -> void:
	_components.append(c)
	if c is UguiLayout:
		_layout.append(c)
		_layout.sort_custom(func(a: UguiLayout, b: UguiLayout) -> bool: return a.order() < b.order())


func unregister_component(c: UguiComponent) -> void:
	_components.erase(c)
	_layout.erase(c)


func components() -> Array:
	return _components


## GetComponent<T>() for scripts attached as child nodes.
func component(script: Script) -> UguiComponent:
	for c in get_children():
		if is_instance_of(c, script):
			return c
	return null


func child_rects() -> Array[UguiRect]:
	var out: Array[UguiRect] = []
	for c in get_children():
		if c is UguiRect and not c.is_queued_for_deletion():
			out.append(c)
	return out


func has_layout_group() -> bool:
	for c in _layout:
		if c is UguiLayoutGroup and c.component_enabled:
			return true
	return false


func parent_size() -> Vector2:
	var p := get_parent()
	if p is UguiRect:
		return p.rect_size
	return canvas.canvas_size if canvas else size


# --- RectTransform API ---------------------------------------------------------------------------

var offset_min: Vector2:
	get: return anchored_position - size_delta * pivot
	set(v):
		var o := v - (anchored_position - size_delta * pivot)
		size_delta -= o
		anchored_position += o * (Vector2.ONE - pivot)

var offset_max: Vector2:
	get: return anchored_position + size_delta * (Vector2.ONE - pivot)
	set(v):
		var o := v - (anchored_position + size_delta * (Vector2.ONE - pivot))
		size_delta += o
		anchored_position += o * pivot


## RectTransform.localPosition: the pivot relative to the parent's pivot, y up.
func local_position_u() -> Vector2:
	var p := get_parent()
	var pp: Vector2 = p.pivot if p is UguiRect else Vector2(0.5, 0.5)
	return _pivot_from_corner(parent_size()) - parent_size() * pp


func _pivot_from_corner(ps: Vector2) -> Vector2:
	return ps * (anchor_min_u + (anchor_max_u - anchor_min_u) * pivot) + anchored_position


func _mark() -> void:
	if canvas:
		canvas.set(&"dirty", true)  # set(): in the editor the canvas script is only a placeholder


## Evaluates the rect for the given parent size. Does not descend.
func solve_self(ps: Vector2) -> void:
	var s := ps * (anchor_max_u - anchor_min_u) + size_delta
	var pp := _pivot_from_corner(ps)
	var resized := s != rect_size
	rect_size = s
	position = Vector2(pp.x - pivot.x * s.x, ps.y - (pp.y + (1.0 - pivot.y) * s.y))
	size = s.max(Vector2.ZERO)
	pivot_offset = pivot_offset_px()
	_apply_transform()
	if resized:
		_rect_resized()


## Solves this object and everything below, running layout components like LayoutRebuilder.
func solve(ps: Vector2) -> void:
	solve_self(ps)
	if not _layout.is_empty() and is_visible_in_tree():
		for axis in 2:
			for c: UguiLayout in _layout:
				if c.component_enabled and c.set_layout(axis):
					solve_self(ps)
	for c in get_children():
		if c is UguiRect:
			c.solve(rect_size)


func pivot_offset_px() -> Vector2:
	return Vector2(pivot.x * rect_size.x, (1.0 - pivot.y) * rect_size.y)


func _rect_resized() -> void:
	queue_redraw()


# --- Transform -----------------------------------------------------------------------------------

## Top-left 2x2 of rotation*scale seen by the orthographic overlay canvas, with y pointing down.
func linear_part() -> Transform2D:
	var b := Basis(local_rotation).scaled_local(local_scale)
	return Transform2D(Vector2(b.x.x, -b.x.y), Vector2(-b.y.x, b.y.y), Vector2.ZERO)


## Local transform in parent space (parent origin = top-left of its signed rect).
func local_xform() -> Transform2D:
	var po := pivot_offset_px()
	var m := linear_part()
	m.origin = position + po - m.basis_xform(po)
	return m


## Transform from this rect's top-left space to screen pixels.
func screen_xform() -> Transform2D:
	var t := local_xform()
	var p := get_parent()
	while p is UguiRect:
		t = p.local_xform() * t
		p = p.get_parent()
	if p is UguiCanvas:
		t = p.transform * t
	return t


func contains_screen_point(p: Vector2, padding := Vector4.ZERO) -> bool:
	if rect_size.x <= 0.0 or rect_size.y <= 0.0:
		return false
	var x := screen_xform()
	if absf(x.determinant()) < 1e-9:
		return false
	var l := x.affine_inverse() * p
	return l.x >= padding.x and l.y >= padding.w and l.x < rect_size.x - padding.z and l.y < rect_size.y - padding.y


## ScreenPointToLocalPointInRectangle: relative to the pivot, y up.
func screen_to_local_u(p: Vector2) -> Vector2:
	var x := screen_xform()
	if absf(x.determinant()) < 1e-9:
		return Vector2.ZERO
	var l := x.affine_inverse() * p - pivot_offset_px()
	return Vector2(l.x, -l.y)


func _apply_transform() -> void:
	if _is_3d:
		# Control cannot shear; the draw callback replaces the canvas item transform.
		set_process(true)
		_push_3d()
		return
	rotation = -2.0 * atan2(local_rotation.z, local_rotation.w)
	scale = Vector2(local_scale.x, local_scale.y)


func _process(_dt: float) -> void:
	if _is_3d:
		_push_3d()
	else:
		set_process(false)


func _push_3d() -> void:
	if is_inside_tree():
		RenderingServer.canvas_item_set_transform(get_canvas_item(), local_xform())


func _draw() -> void:
	# Drawing may exceed the rect (TMP overflow), so let the server compute the bounds.
	RenderingServer.canvas_item_set_custom_rect(get_canvas_item(), false)
	_apply_clip()
	if _is_3d:
		_push_3d()


func _apply_clip() -> void:
	for c in _components:
		if c is UguiMask:
			var r: Rect2 = c.clip_rect()
			RenderingServer.canvas_item_set_custom_rect(get_canvas_item(), true, r)
			RenderingServer.canvas_item_set_clip(get_canvas_item(), true)
