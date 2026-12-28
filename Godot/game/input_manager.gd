class_name InputManager
extends Node
## InputManager.cs with the bindings of controls.inputactions, plus the keys that the on-screen menu buttons send
## (Space, S and L), which the original did not listen for. Keyboard only, no touch, pointer or gamepad bindings. Keys are physical positions, as in Unity's Input System.
## Keys typed into a text field are not game input. GameRoot comes after the canvas in the tree, so _input runs here
## before the field handles the key: the Escape or Enter that ends editing still counts as typed.

const BINDINGS := {
	"right": [KEY_D, KEY_RIGHT],
	"left": [KEY_A, KEY_LEFT],
	"escape": [KEY_ESCAPE],
	"space": [KEY_CAPSLOCK, KEY_SPACE],
	"mainMenu": [KEY_SLASH],
	"shop": [KEY_PERIOD, KEY_S],
	"leaderboard": [KEY_COMMA, KEY_L],
	"turn_singlePlayer": [KEY_W, KEY_UP],
	"turn_righPlayer": [KEY_UP],
	"turn_leftPlayer": [KEY_W],
}

var _held := {}


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	if key.pressed and TmpInputField.is_typing():
		return
	var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	for action: String in BINDINGS:
		var keys: Array = BINDINGS[action]
		if not keys.has(code):
			continue
		var was_down := keys.any(func(k: Key) -> bool: return _held.has(k))
		if key.pressed and not was_down:
			_performed(action)
	if key.pressed:
		_held[code] = true
	else:
		_held.erase(code)


func _performed(action: String) -> void:
	match action:
		"turn_singlePlayer":
			Player.instance.turn()
		"escape":
			GameManager.instance.close()
		"mainMenu":
			GameManager.instance.main_menu()
		"space":
			GameManager.instance.restart()
			if SceneManager.game_state == 0:
				MatchMaking.instance.start_search()
		"leaderboard":
			GameManager.instance.show_leaderboard()
		"shop":
			GameManager.instance.shop()
