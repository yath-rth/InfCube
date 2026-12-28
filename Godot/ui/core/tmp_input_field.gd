class_name TmpInputField
extends UguiSelectable
## TMP_InputField, single line, content type Standard, or Password with `password` on.

signal value_changed(text: String)
signal submitted(text: String)

const ZWSP := "\u200B"
const SEPARATORS := " .,\t\r\n"
const MASK := "*"
const DOUBLE_CLICK_DELAY := 0.5
const SCROLL_INTERVAL := 0.05

@export var text_viewport := NodePath()
@export var text_component := NodePath()
@export var placeholder := NodePath()
@export var caret_blink_rate := 0.85
@export var caret_width := 1.0
@export var custom_caret_color := false
@export var caret_color := Color(0.19607843, 0.19607843, 0.19607843)
@export var selection_color := Color(0.65882355, 0.80784315, 1, 0.7529412)
@export var on_focus_select_all := true
@export var restore_on_escape := true

## Shows asterisks and keeps the text out of the clipboard.
@export var password := false:
	set(v):
		password = v
		_update_label()

var text := "":
	set(v):
		if v == text:
			return
		text = v
		caret = mini(caret, v.length())
		anchor = mini(anchor, v.length())
		_update_label()
		value_changed.emit(v)
## Moving end of the selection (stringSelectPosition) and its fixed end (stringPosition).
var caret := 0
var anchor := 0
var focused := false:
	set(v):
		focused = v
		if v:
			_focused_field = self
		elif _focused_field == self:
			_focused_field = null

static var _focused_field: TmpInputField

var _original := ""
var _caret_node: Caret
var _blink_start := 0.0
var _last_caret_x := INF
var _removed := false
var _click_time := -10.0
var _dragging := false
var _drag_pos := Vector2.ZERO
var _drag_timer := 0.0


class Caret:
	extends UguiRect
	var field: TmpInputField

	func _draw() -> void:
		super()
		field.draw_caret(self)


func label() -> TmpText:
	return get_node(text_component) as TmpText


func view() -> UguiRect:
	return get_node(text_viewport) as UguiRect


func _awake() -> void:
	_caret_node = Caret.new()
	_caret_node.name = "Caret"
	_caret_node.field = self
	view().add_child(_caret_node)
	view().move_child(_caret_node, 0)
	_sync_caret_rect()
	_update_label()


func _on_disable() -> void:
	deactivate()
	super()


## True while any text field has the keyboard.
static func is_typing() -> bool:
	return is_instance_valid(_focused_field)


func has_selection() -> bool:
	return caret != anchor


# --- Focus ---------------------------------------------------------------------------------------

func activate() -> void:
	if focused or not _on or not interactable:
		return
	if UguiEventSystem.instance.selected != rect:
		do_select()
		if focused:
			return
	focused = true
	_original = text
	_blink_start = UguiEventSystem.now()
	if on_focus_select_all:
		select_all()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_show(text, Rect2(),
				DisplayServer.KEYBOARD_TYPE_PASSWORD if password else DisplayServer.KEYBOARD_TYPE_DEFAULT)
	_update_label()


func deactivate(canceled := false) -> void:
	if not focused:
		return
	focused = false
	_dragging = false
	if canceled and restore_on_escape:
		text = _original
	anchor = 0
	caret = 0
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()
	_update_label()


func select(ev: Variant) -> void:
	super(ev)
	activate()


func deselect(ev: Variant) -> void:
	deactivate()
	super(ev)


func submit(_ev: Variant) -> void:
	submitted.emit(text)
	if focused:
		deactivate()
	else:
		activate.call_deferred()


func move(dir: Vector2i) -> void:
	if not focused:
		super(dir)


# --- Pointer -------------------------------------------------------------------------------------

func pointer_down(ev: Variant) -> void:
	var had_focus := focused
	super(ev)
	activate()
	var t := UguiEventSystem.now()
	var double := _click_time + DOUBLE_CLICK_DELAY > t
	_click_time = t
	if not had_focus and on_focus_select_all:
		return
	var i := index_at(ev.press_position)
	caret = i
	if not ev.shift:
		anchor = i
	if double:
		_select_word(i)
	_blink_start = t
	_caret_changed()


func pointer_click(_ev: Variant) -> void:
	activate()


func initialize_drag(_ev: Variant) -> void:
	pass


func begin_drag(_ev: Variant) -> void:
	_dragging = focused


func drag(ev: UguiEventSystem.Pointer) -> void:
	_drag_pos = ev.position
	if _dragging:
		caret = index_at(ev.position)
		_caret_changed()


func end_drag(_ev: Variant) -> void:
	_dragging = false


## Caret index closest to a screen point.
func index_at(p: Vector2) -> int:
	var l := label()
	l.build()
	var x := l.screen_to_local_u(p).x + l.rect_size.x * l.pivot.x
	for i in text.length():
		if x < (l.char_origin[i] + l.char_advance[i]) * 0.5:
			return i
	return text.length()


func _select_word(i: int) -> void:
	var a := mini(i, maxi(text.length() - 1, 0))
	if text.is_empty():
		return
	if not _is_word(text[a]):
		anchor = a
		caret = a + 1
		return
	var b := a
	while a > 0 and _is_word(text[a - 1]):
		a -= 1
	while b < text.length() and _is_word(text[b]):
		b += 1
	anchor = a
	caret = b


static func _is_word(c: String) -> bool:
	return c == "_" or c.to_upper() != c.to_lower() or c.is_valid_int()


# --- Keyboard ------------------------------------------------------------------------------------

func key_event(e: InputEventKey) -> bool:
	if not focused:
		return false
	if e.has_meta(&"on_screen"):
		return true
	var ctrl := e.ctrl_pressed
	var shift := e.shift_pressed
	var ctrl_only := ctrl and not e.alt_pressed and not shift
	_blink_start = UguiEventSystem.now()
	match e.keycode:
		KEY_BACKSPACE:
			if has_selection():
				_delete_selection()
			elif caret > 0:
				_removed = true
				var from := _prev_word() if ctrl else caret - 1
				_replace(from, caret, "")
		KEY_DELETE:
			if has_selection():
				_delete_selection()
			elif caret < text.length():
				_removed = true
				_replace(caret, _next_word() if ctrl else caret + 1, "")
		KEY_HOME, KEY_UP, KEY_PAGEUP:
			_goto(0, shift)
		KEY_END, KEY_DOWN, KEY_PAGEDOWN:
			_goto(text.length(), shift)
		KEY_LEFT:
			if has_selection() and not shift:
				_goto(mini(caret, anchor), false)
			else:
				_goto(_prev_word() if ctrl else maxi(caret - 1, 0), shift)
		KEY_RIGHT:
			if has_selection() and not shift:
				_goto(maxi(caret, anchor), false)
			else:
				_goto(_next_word() if ctrl else mini(caret + 1, text.length()), shift)
		KEY_ENTER, KEY_KP_ENTER:
			submitted.emit(text)
			deactivate()
		KEY_ESCAPE:
			deactivate(true)
		KEY_TAB:
			pass
		_:
			if ctrl_only and e.keycode == KEY_A:
				select_all()
			elif ctrl_only and password and e.keycode in [KEY_C, KEY_X]:
				pass
			elif ctrl_only and e.keycode == KEY_C:
				DisplayServer.clipboard_set(selected_text())
			elif ctrl_only and e.keycode == KEY_X:
				DisplayServer.clipboard_set(selected_text())
				_delete_selection()
			elif ctrl_only and e.keycode == KEY_V:
				insert(DisplayServer.clipboard_get())
			elif e.unicode >= 32 and e.unicode != 127:
				insert(String.chr(e.unicode))
	return true


func select_all() -> void:
	anchor = text.length()
	caret = 0
	_caret_changed()


func selected_text() -> String:
	return text.substr(mini(caret, anchor), absi(caret - anchor))


func insert(s: String) -> void:
	_replace(mini(caret, anchor), maxi(caret, anchor), s)


func _delete_selection() -> void:
	if has_selection():
		_removed = true
		_replace(mini(caret, anchor), maxi(caret, anchor), "")


func _replace(from: int, to: int, s: String) -> void:
	var t := text.substr(0, from) + s + text.substr(to)
	# Set the text first: its setter clamps the caret.
	text = t
	caret = from + s.length()
	anchor = caret
	_caret_changed()


func _goto(i: int, extend: bool) -> void:
	caret = i
	if not extend:
		anchor = i
	_caret_changed()


func _prev_word() -> int:
	if caret - 2 < 0:
		return 0
	for i in range(caret - 2, -1, -1):
		if SEPARATORS.contains(text[i]):
			return i + 1
	return 0


func _next_word() -> int:
	for i in range(caret + 1, text.length()):
		if SEPARATORS.contains(text[i]):
			return i + 1
	return text.length()


# --- Display -------------------------------------------------------------------------------------

func _update_label() -> void:
	if not _awake_done:
		return
	label().text = (MASK.repeat(text.length()) if password else text) + ZWSP
	var ph := get_node_or_null(placeholder) as UguiGraphic
	if ph:
		ph.graphic_enabled = text.is_empty()
	_caret_changed()


func _caret_changed() -> void:
	if _caret_node == null:
		return
	_scroll_to_caret()
	_sync_caret_rect()
	_caret_node.queue_redraw()


func _sync_caret_rect() -> void:
	var l := label()
	_caret_node.anchor_min_u = l.anchor_min_u
	_caret_node.anchor_max_u = l.anchor_max_u
	_caret_node.pivot = l.pivot
	_caret_node.size_delta = l.size_delta
	_caret_node.anchored_position = l.anchored_position


func caret_x(i: int) -> float:
	var l := label()
	l.build()
	if l.char_code.is_empty():
		return 0.0
	return l.char_origin[0] if i <= 0 else l.char_advance[mini(i, l.char_advance.size()) - 1]


## AdjustRectTransformRelativeToViewport for a single line whose rect fills the viewport.
func _scroll_to_caret() -> void:
	var l := label()
	var w := view().rect_size.x
	if not focused:
		return
	var x := caret_x(caret) + l.anchored_position.x
	if x == _last_caret_x and not _removed:
		return
	var shift := l.anchored_position.x
	if w - (x + caret_width) < 0.0:
		shift += w - (x + caret_width)
	x = caret_x(caret) + shift
	if x < 0.0:
		shift -= x
	if _removed:
		_removed = false
		var last := l.char_origin[l.char_origin.size() - 1] + shift + caret_width
		if shift < -0.0001 and last < w:
			shift += minf(w - last, -shift)
		elif shift > 0.0001:
			shift = 0.0
	l.anchored_position.x = shift
	_last_caret_x = caret_x(caret) + shift


func _process(dt: float) -> void:
	if not focused:
		return
	if not has_selection():
		_caret_node.queue_redraw()
	if _dragging and not view().contains_screen_point(_drag_pos):
		_drag_timer += UiTween.unscaled(dt)
		if _drag_timer >= SCROLL_INTERVAL:
			_drag_timer = 0.0
			var lx := view().screen_to_local_u(_drag_pos).x + view().rect_size.x * view().pivot.x
			if lx < 0.0:
				_goto(maxi(caret - 1, 0), true)
			elif lx > view().rect_size.x:
				_goto(mini(caret + 1, text.length()), true)


func caret_visible() -> bool:
	var period := 1.0 / caret_blink_rate
	return fposmod(UguiEventSystem.now() - _blink_start, period) < period / 2.0


func draw_caret(c: UguiRect) -> void:
	if not focused:
		return
	var l := label()
	l.build()
	var by := l.baseline_y(0)
	var top := by - l.ascender()
	var h := l.ascender() - l.descender()
	if has_selection():
		var a := caret_x(mini(caret, anchor))
		var b := caret_x(maxi(caret, anchor))
		c.draw_rect(Rect2(a, top, b - a, h), selection_color)
	elif caret_visible():
		var w := maxf(caret_width * l.font().line_height * l.fitted_size / l.font().point_size * 0.05, 1.0)
		c.draw_rect(Rect2(caret_x(caret), top, w, h), caret_color if custom_caret_color else l.color)
