class_name MainMenu
extends Node
## mainMenu.cs: not placed in the shipped scene. CapsLock starts the game directly.

@export var scene_manager: SceneManager


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == KEY_CAPSLOCK:
		scene_manager.game()
