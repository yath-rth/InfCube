class_name UguiButton
extends UguiSelectable
## Button. `clicked` is onClick. The persistent calls of the Unity scene are kept in `persistent_calls` as
## [target, component, method, argument] for reference; the ones that act inside the UI are wired in `_awake`.

signal clicked

@export var persistent_calls: Array[PackedStringArray] = []


func _awake() -> void:
	for c in persistent_calls:
		if c[2] == "Select":
			clicked.connect(do_select)
		elif c[1] == "button" and c[2] == "OnClick":
			for n in rect.components():
				if n is PunchButton:
					clicked.connect(n.on_click)


func pointer_click(_ev: Variant) -> void:
	_do_press()


func submit(_ev: Variant) -> void:
	_do_press()
	if interactable:
		var g := graphic()
		if g:
			g.cross_fade_color(pressed_color, fade_duration)
			await get_tree().create_timer(fade_duration, true, false, true).timeout
			if _on:
				_transition(false)


func _do_press() -> void:
	if _on and interactable:
		clicked.emit()
