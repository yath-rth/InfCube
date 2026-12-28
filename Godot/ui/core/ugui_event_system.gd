class_name UguiEventSystem
extends Node
## EventSystem + InputSystemUIInputModule + GraphicRaycaster for the overlay canvases.
## Reads raw events in _input and never marks them handled, because in Unity the game's own input actions see
## every key as well (even while a text field has the focus).
##
## Components opt in by implementing: pointer_enter/exit/down/up/click(ev), initialize_drag/begin_drag/drag/
## end_drag(ev), scroll(ev), select/deselect/submit/cancel/move(dir), key_event(event) -> bool.

const DRAG_THRESHOLD := 10.0
const MOVE_REPEAT_DELAY := 0.5
const MOVE_REPEAT_RATE := 0.1
const SCROLL_DELTA_PER_TICK := 6.0

static var instance: UguiEventSystem

class Pointer:
	var position := Vector2.ZERO
	var press_position := Vector2.ZERO
	var delta := Vector2.ZERO
	var scroll := Vector2.ZERO
	var over: UguiRect
	var entered: Array[UguiRect] = []
	var press: UguiRect
	var click_handler: UguiRect
	var drag: UguiRect
	var dragging := false
	var use_threshold := true
	var down := false
	var shift := false

var pointer := Pointer.new()
var selected: UguiRect
var _move_dir := Vector2i.ZERO
var _move_count := 0
var _move_time := 0.0
var _keys := {}


func _enter_tree() -> void:
	instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	if instance == self:
		instance = null


static func now() -> float:
	return Time.get_ticks_usec() / 1e6


# --- Raycasting ----------------------------------------------------------------------------------

func canvases() -> Array[UguiCanvas]:
	var out: Array[UguiCanvas] = []
	for c: UguiCanvas in get_tree().get_nodes_in_group(&"ugui_canvas"):
		if c.visible and c.get_viewport() == get_viewport():
			out.append(c)
	out.sort_custom(func(a: UguiCanvas, b: UguiCanvas) -> bool: return a.layer < b.layer)
	return out


## Topmost raycast target under the screen point.
func raycast(p: Vector2) -> UguiRect:
	var cs := canvases()
	cs.reverse()
	for c in cs:
		if c.dirty:
			c.solve_now()
		var hit := _hit(c, p)
		if hit:
			return hit
	return null


func _hit(n: Node, p: Vector2) -> UguiRect:
	if n is UguiRect:
		if not n.visible:
			return null
		for c in n.components():
			if c is UguiMask and c.component_enabled and not n.contains_screen_point(p):
				return null
	for i in range(n.get_child_count() - 1, -1, -1):
		var c := n.get_child(i)
		if c is UguiRect:
			var h := _hit(c, p)
			if h:
				return h
	if n is UguiGraphic and n.graphic_enabled and n.raycast_target and n.contains_screen_point(p):
		return n
	return null


# --- ExecuteEvents -------------------------------------------------------------------------------

static func handles(r: UguiRect, method: StringName) -> bool:
	if r == null:
		return false
	for c in r.components():
		if c.is_on() and c.has_method(method):
			return true
	return false


static func execute(r: UguiRect, method: StringName, arg: Variant = null) -> bool:
	if not is_instance_valid(r):
		return false
	var used := false
	for c in r.components().duplicate():
		if is_instance_valid(c) and c.is_on() and c.has_method(method):
			c.call(method, arg)
			used = true
	return used


static func handler_of(r: UguiRect, method: StringName) -> UguiRect:
	var n: Node = r
	while n is UguiRect:
		if handles(n, method):
			return n
		n = n.get_parent()
	return null


func set_selected(r: UguiRect) -> void:
	if r == selected:
		return
	var old := selected
	selected = r
	if is_instance_valid(old):
		execute(old, &"deselect", null)
	if selected:
		execute(selected, &"select", null)


# --- Input ---------------------------------------------------------------------------------------

func _input(e: InputEvent) -> void:
	if e is InputEventMouse:
		pointer.shift = e.shift_pressed
	if e is InputEventMouseMotion:
		_moved(e.position)
	elif e is InputEventMouseButton:
		_moved(e.position)
		match e.button_index:
			MOUSE_BUTTON_LEFT:
				if e.pressed:
					_press()
				else:
					_release()
			MOUSE_BUTTON_WHEEL_UP: _scroll(e, Vector2(0, 1))
			MOUSE_BUTTON_WHEEL_DOWN: _scroll(e, Vector2(0, -1))
			MOUSE_BUTTON_WHEEL_LEFT: _scroll(e, Vector2(-1, 0))
			MOUSE_BUTTON_WHEEL_RIGHT: _scroll(e, Vector2(1, 0))
	elif e is InputEventKey:
		_key(e)


func _scroll(e: InputEventMouseButton, d: Vector2) -> void:
	if not e.pressed:
		return
	pointer.scroll = d * (e.factor if e.factor > 0.0 else 1.0) * SCROLL_DELTA_PER_TICK
	var h := handler_of(pointer.over, &"scroll")
	if h:
		execute(h, &"scroll", pointer)


func _moved(p: Vector2) -> void:
	pointer.delta = p - pointer.position
	pointer.position = p
	_hover()
	if pointer.down and is_instance_valid(pointer.drag):
		if not pointer.dragging and (not pointer.use_threshold or (p - pointer.press_position).length_squared() >= DRAG_THRESHOLD * DRAG_THRESHOLD):
			pointer.dragging = true
			execute(pointer.drag, &"begin_drag", pointer)
		if pointer.dragging:
			# A drag that belongs to another object cancels the press.
			if pointer.press != pointer.drag:
				if is_instance_valid(pointer.press):
					execute(pointer.press, &"pointer_up", pointer)
				pointer.press = null
				pointer.click_handler = null
			execute(pointer.drag, &"drag", pointer)


func _hover() -> void:
	var over := raycast(pointer.position)
	pointer.over = over
	var chain: Array[UguiRect] = []
	var n: Node = over
	while n is UguiRect:
		chain.append(n)
		n = n.get_parent()
	for r in pointer.entered:
		if is_instance_valid(r) and not chain.has(r):
			execute(r, &"pointer_exit", pointer)
	for r in chain:
		if not pointer.entered.has(r):
			execute(r, &"pointer_enter", pointer)
	pointer.entered = chain


func _press() -> void:
	pointer.down = true
	pointer.dragging = false
	pointer.use_threshold = true
	pointer.press_position = pointer.position
	var over := pointer.over
	if handler_of(over, &"select") != selected:
		set_selected(null)
	pointer.press = handler_of(over, &"pointer_down")
	pointer.click_handler = handler_of(over, &"pointer_click")
	pointer.drag = handler_of(over, &"drag")
	if pointer.press:
		execute(pointer.press, &"pointer_down", pointer)
	else:
		pointer.press = pointer.click_handler
	if is_instance_valid(pointer.drag):
		execute(pointer.drag, &"initialize_drag", pointer)


func _release() -> void:
	if not pointer.down:
		return
	pointer.down = false
	if is_instance_valid(pointer.press):
		execute(pointer.press, &"pointer_up", pointer)
	if is_instance_valid(pointer.click_handler) and pointer.click_handler == handler_of(pointer.over, &"pointer_click"):
		execute(pointer.click_handler, &"pointer_click", pointer)
	if pointer.dragging and is_instance_valid(pointer.drag):
		execute(pointer.drag, &"end_drag", pointer)
	pointer.press = null
	pointer.click_handler = null
	pointer.drag = null
	pointer.dragging = false


func _key(e: InputEventKey) -> void:
	var code := e.physical_keycode if e.physical_keycode != 0 else e.keycode
	if e.pressed:
		_keys[code] = true
	else:
		_keys.erase(code)
	if not e.pressed or not is_instance_valid(selected):
		return
	for c in selected.components().duplicate():
		if c.is_on() and c.has_method(&"key_event") and c.key_event(e):
			return
	if e.echo:
		return
	if e.keycode == KEY_ESCAPE:
		execute(selected, &"cancel", null)
	elif e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER:
		execute(selected, &"submit", null)


func _process(_dt: float) -> void:
	if selected != null and (not is_instance_valid(selected) or not selected.is_inside_tree()):
		selected = null
	# Navigate: WASD and arrows, with the module's repeat timing.
	var v := Vector2i.ZERO
	v.x = int(_down(KEY_D, KEY_RIGHT)) - int(_down(KEY_A, KEY_LEFT))
	v.y = int(_down(KEY_W, KEY_UP)) - int(_down(KEY_S, KEY_DOWN))
	var dir := Vector2i(v.x, 0) if absi(v.x) > absi(v.y) else Vector2i(0, v.y)
	if dir == Vector2i.ZERO:
		_move_count = 0
		return
	if dir != _move_dir:
		_move_count = 0
	var t := now()
	if _move_count == 0 or t > _move_time + (MOVE_REPEAT_RATE if _move_count > 1 else MOVE_REPEAT_DELAY):
		_move_count += 1
		_move_time = t
		_move_dir = dir
		if selected:
			execute(selected, &"move", dir)


func _down(a: Key, b: Key) -> bool:
	return _keys.has(a) or _keys.has(b)
