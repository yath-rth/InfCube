class_name OnScreenButton
extends UguiComponent
## Input System OnScreenButton: sends a keyboard key while the pointer is down. The key is injected as a real
## Godot input event, so it reaches whatever the game binds, exactly like Unity's virtual keyboard device.

## Key part of the control path, e.g. "w" for <Keyboard>/w.
@export var key := ""

signal pressed

var _is_down := false


func pointer_down(_ev: Variant) -> void:
	pressed.emit()
	_send(true)


func pointer_up(_ev: Variant) -> void:
	_send(false)


func _on_disable() -> void:
	if _is_down:
		_send(false)


func _send(down: bool) -> void:
	_is_down = down
	if key == "":
		return
	var e := InputEventKey.new()
	e.keycode = OS.find_keycode_from_string(key.capitalize())
	e.physical_keycode = e.keycode
	e.pressed = down
	e.set_meta(&"on_screen", true)
	Input.parse_input_event(e)
