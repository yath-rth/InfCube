class_name GameManager
extends Node
## GameManager.cs. UI objects come from the exported `ui` (GameUI in ui/canvas.tscn); a missing one is skipped,
## as the original's null checks do.

static var instance: GameManager

@export var ui: Node

var is_game_over := false
## The instance field `gameState` of GameManager.cs (1 running, 0 paused or over), not SceneManager.game_state
var game_state := 1
var scene_manager: SceneManager


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	scene_manager = SceneManager.instance
	_set_text("coins_text", "%02d" % 0)
	_set_text("score_text", "%03d" % 0)
	_set_text("end_screen_score_text", "%04d" % PointsManager.instance.last_score)
	_set_text("high_score_text", "%04d" % PointsManager.instance.high_score)
	_call_ui("play_open_transition")
	PointsManager.instance.coin_added.connect(update_score_ui)
	PointsManager.instance.score_added.connect(update_score)
	Player.instance.player_died.connect(on_player_died)


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ui(field: String) -> Node:
	return ui.get(field) if ui != null else null


func _call_ui(method: String) -> void:
	if ui != null and ui.has_method(method):
		ui.call(method)


func _set_text(field: String, value: String) -> void:
	var label := _ui(field)
	if label != null:
		label.set("text", value)


func get_scene_manager() -> SceneManager:
	return scene_manager


func get_player_score() -> int:
	return 0


func update_score_ui(coins: int) -> void:
	_set_text("coins_text", "%02d" % coins)


func update_score(score: int) -> void:
	var obj := _ui("score_text_obj")
	if obj != null:
		obj.set("scale", Vector2.ONE)
	_set_text("score_text", "%03d" % score)


func game_over() -> void:
	game_state = 0
	is_game_over = true
	ConnectionManager.instance.disconnect_socket()

	if SaveManager.instance != null:
		SaveManager.instance.save_data()
	# LeaderboardManager.instance.AddPlayerScore(highScore): the object is only awake once the board was opened
	var board := _ui("leaderboard_manager")
	if board != null and board.has_method("add_player_score"):
		board.call("add_player_score", PointsManager.instance.high_score)

	_call_ui("play_close_transition")
	await UnityRuntime.instance.wait_for_seconds(self, 1.0)
	restart()


func on_player_died() -> void:
	game_over()


func game_start() -> void:
	UnityRuntime.set_active(_ui("main_menu_obj"), false)
	UnityRuntime.set_active(_ui("other_ui_obj"), true)


func show_leaderboard() -> void:
	if SceneManager.game_state == 0:
		UnityRuntime.set_active(_ui("leaderboard_obj"), true)
		UnityRuntime.set_active(_ui("main_menu_obj"), false)
		SceneManager.game_state = 3


func main_menu() -> void:
	if game_state == 0:
		scene_manager.main_menu()


func shop() -> void:
	if SceneManager.game_state == 0:
		SceneManager.instance.shop_view()
		UnityRuntime.set_active(_ui("shop_menu_obj"), true)
		UnityRuntime.set_active(_ui("main_menu_obj"), false)
		SceneManager.game_state = 2


func close() -> void:
	match SceneManager.game_state:
		2:
			SceneManager.instance.game_view()
			UnityRuntime.set_active(_ui("main_menu_obj"), true)
			UnityRuntime.set_active(_ui("shop_menu_obj"), false)
			SceneManager.game_state = 0
		3:
			UnityRuntime.set_active(_ui("main_menu_obj"), true)
			UnityRuntime.set_active(_ui("leaderboard_obj"), false)
			SceneManager.game_state = 0
		0:
			get_tree().quit()


func restart() -> void:
	if game_state == 0 and SceneManager.game_state == 1:
		scene_manager.main_menu()


# pause/resume: no button or key calls these in the shipped scene, and pauseScreen_obj is not assigned there
func pause() -> void:
	if game_state == 1:
		_set_text("pause_screen_score_text", "%05d" % PointsManager.instance.score)
		UnityRuntime.set_active(_ui("other_ui_obj"), false)
		UnityRuntime.set_active(_ui("pause_screen_obj"), true)
		Engine.time_scale = 0.0


func resume() -> void:
	if game_state == 0:
		UnityRuntime.set_active(_ui("other_ui_obj"), true)
		UnityRuntime.set_active(_ui("pause_screen_obj"), false)
		Engine.time_scale = 1.0


func pause_resume() -> void:
	if not is_game_over:
		if game_state == 1:
			pause()
			game_state = 0
		else:
			resume()
			game_state = 1
