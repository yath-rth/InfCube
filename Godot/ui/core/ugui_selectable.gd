class_name UguiSelectable
extends UguiComponent
## Selectable with the ColorTint transition and automatic navigation.

enum State { NORMAL, HIGHLIGHTED, PRESSED, SELECTED, DISABLED }

@export var target_graphic := NodePath()
@export var normal_color := Color.WHITE
@export var highlighted_color := Color(0.9607843, 0.9607843, 0.9607843)
@export var pressed_color := Color(0.78431374, 0.78431374, 0.78431374)
@export var selected_color := Color(0.9607843, 0.9607843, 0.9607843)
@export var disabled_color := Color(0.78431374, 0.78431374, 0.78431374, 0.5019608)
@export var fade_duration := 0.1
@export var interactable := true:
	set(v):
		interactable = v
		if _on:
			_transition(false)

static var all: Array[UguiSelectable] = []
var _inside := false
var _pressed := false
var _selected := false


func _on_enable() -> void:
	all.append(self)
	_pressed = false
	_selected = UguiEventSystem.instance != null and UguiEventSystem.instance.selected == rect
	_transition(true)


func _on_disable() -> void:
	all.erase(self)
	_inside = false
	_pressed = false
	_selected = false
	var g := graphic()
	if g:
		g.cross_fade_color(Color.WHITE, 0.0)


func graphic() -> UguiGraphic:
	return get_node_or_null(target_graphic) as UguiGraphic if not target_graphic.is_empty() else null


func state() -> State:
	if not interactable:
		return State.DISABLED
	if _pressed:
		return State.PRESSED
	if _selected:
		return State.SELECTED
	if _inside:
		return State.HIGHLIGHTED
	return State.NORMAL


func _transition(instant: bool) -> void:
	var g := graphic()
	if g == null:
		return
	var c: Color = [normal_color, highlighted_color, pressed_color, selected_color, disabled_color][state()]
	g.cross_fade_color(c, 0.0 if instant else fade_duration)


## Selectable.Select()
func do_select() -> void:
	UguiEventSystem.instance.set_selected(rect)


func pointer_enter(_ev: Variant) -> void:
	_inside = true
	_transition(false)


func pointer_exit(_ev: Variant) -> void:
	_inside = false
	_transition(false)


func pointer_down(_ev: Variant) -> void:
	if interactable:
		do_select()
	_pressed = true
	_transition(false)


func pointer_up(_ev: Variant) -> void:
	_pressed = false
	_transition(false)


func select(_ev: Variant) -> void:
	_selected = true
	_transition(false)


func deselect(_ev: Variant) -> void:
	_selected = false
	_transition(false)


func move(dir: Vector2i) -> void:
	var s := find_selectable(Vector2(dir))
	if s:
		s.do_select()


## Selectable.FindSelectable with Navigation.Mode.Automatic; dir has y up.
func find_selectable(dir: Vector2) -> UguiSelectable:
	var sx := rect.screen_xform()
	var local := (sx.affine_inverse().basis_xform(Vector2(dir.x, -dir.y))).normalized()
	var pos := sx * _point_on_edge(rect, local)
	var best: UguiSelectable = null
	var best_score := -INF
	for s in all:
		if s == self or not s.interactable:
			continue
		var v := s.rect.screen_xform() * (s.rect.rect_size * 0.5) - pos
		var dot := Vector2(dir.x, -dir.y).dot(v)
		if dot <= 0.0:
			continue
		var score := dot / v.length_squared()
		if score > best_score:
			best_score = score
			best = s
	return best


static func _point_on_edge(r: UguiRect, d: Vector2) -> Vector2:
	if d != Vector2.ZERO:
		d /= maxf(absf(d.x), absf(d.y))
	return r.rect_size * 0.5 + r.rect_size * d * 0.5
