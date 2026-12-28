class_name SceneManager
extends Node
## sceneManager.cs. game_state is static and survives a scene reload, like the original's static field.

enum State { MENU, PLAYING, SHOP, LEADERBOARD }
## CameraRig.View
const VIEW_GAME := 0
const VIEW_MAIN_MENU := 1
const VIEW_SHOP := 2

static var instance: SceneManager
static var game_state := 0

@export var cube: Node3D
@export var start_tiles: Node3D
@export var tiles: Array[Tile] = []
@export var camera_rig: Node


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func game() -> void:
	# In the original a match found in the first second after loading, or with the shop or the leaderboard open,
	# never started
	if UnityRuntime.time_since_level_load <= 1.0:
		await UnityRuntime.instance.wait_until(self, func() -> bool: return UnityRuntime.time_since_level_load > 1.0)
	if game_state == State.SHOP or game_state == State.LEADERBOARD:
		GameManager.instance.close()
	if game_state == 0:
		if cube != null:
			UnityRuntime.instance.do_scale(cube, Vector3.ONE * 10.0, 0.25, _on_cube_grown)


func _on_cube_grown() -> void:
	UnityRuntime.set_active(cube, false)
	UnityRuntime.set_active(start_tiles, false)
	for t in tiles:
		t.setfaller_layer(9)
	Engine.time_scale = 1.0
	game_state = 1
	_set_priority(VIEW_GAME, 10)
	_set_priority(VIEW_MAIN_MENU, 0)
	GameManager.instance.game_start()


## SceneManager.LoadScene(0) takes effect at the end of the frame; the rest of the method still runs.
func main_menu() -> void:
	if is_inside_tree():
		get_tree().reload_current_scene.call_deferred()
	Engine.time_scale = 1.0
	game_state = 0
	_set_priority(VIEW_MAIN_MENU, 10)
	_set_priority(VIEW_GAME, 0)
	_set_priority(VIEW_SHOP, 0)


func shop_view() -> void:
	_set_priority(VIEW_GAME, 0)
	_set_priority(VIEW_SHOP, 10)


## Back from the shop. The original switched to the game camera here, which left the menu in the wrong view.
func menu_view() -> void:
	_set_priority(VIEW_MAIN_MENU, 10)
	_set_priority(VIEW_GAME, 0)
	_set_priority(VIEW_SHOP, 0)


func _set_priority(view: int, priority: int) -> void:
	if camera_rig != null:
		camera_rig.call("set_priority", view, priority)
