class_name GameUI
extends UguiCanvas
## The "Canvas" object of GameView 2.unity plus the Shop UI and Leaderboard UI canvases.
## Text formats used by GameManager: coins D2, score D3, high/last score D4.
##
## The Unity menu buttons do not call the game directly. They are On-Screen Buttons that press a virtual key
## (S, L, W, Space); the OnScreenButton components inject those keys as InputEventKey and InputManager listens for
## them. The *_pressed signals fire on the same press for callers that prefer signals. Use one of the two, not both.

signal shop_pressed
signal leaderboard_pressed
signal settings_pressed
## Unity has no close button; Escape does it. Emitted never, kept for the API.
@warning_ignore("unused_signal")
signal close_pressed
signal pause_pressed
signal tap_to_start_pressed
signal login_pressed
signal register_pressed
signal turn_pressed

const OPEN_START := 620.0
const OPEN_END := -1620.0
const CLOSE_START := 1620.0
const CLOSE_END := -620.0
const TRANSITION_TIME := 1.0

static var instance: GameUI

@onready var main_menu_obj: UguiRect = $"Main Menu UI"
@onready var other_ui_obj: UguiRect = $"Other UI"
@onready var end_screen_obj: UguiRect = $"End Screen"
@onready var pause_menu_obj: UguiRect = $"Pause Menu"
@onready var shop_menu_obj: UguiCanvas = $"Shop UI"
@onready var leaderboard_obj: UguiCanvas = $"Leaderboard UI"
@onready var transition: UguiImage = $Transition
@onready var auth_ui: UguiImage = $Auth
@onready var score_text: TmpText = $"Other UI/Score Counter/Counter/Counter Text"
@onready var score_text_obj: UguiRect = $"Other UI/Score Counter/Counter"
@onready var coins_text: TmpText = $"Other UI/Coin Counter/Counter/Counter Text"
## GameManager.endScreenScoreText points at the main menu's "last score" counter.
@onready var end_screen_score_text: TmpText = $"Main Menu UI/Last Scrore/Counter/Counter Text"
@onready var high_score_text: TmpText = $"Main Menu UI/HighScroe Counter/Counter/Counter Text"
@onready var pause_screen_score_text: TmpText = $"Pause Menu/Counter/Counter/Counter Text"
@onready var username_input: TmpInputField = $Auth/Username/_TmpInputField
@onready var password_input: TmpInputField = $Auth/Password/_TmpInputField

var _original_offset := Vector2.INF
var _tween_opening := true
var _tween_t := -1.0


func _enter_tree() -> void:
	super()
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	super()
	password_input.password = true  # content type Standard in the scene, which showed it
	# Settings sent Escape, which quits from the menu. There is no settings screen, so it only emits its signal.
	(get_node("Main Menu UI/SETTING/_OnScreenButton") as OnScreenButton).key = ""
	# The tap area was switched off in the scene. It goes below the buttons, so it never takes their clicks.
	var tap_area: UguiRect = $"Main Menu UI/Image"
	main_menu_obj.move_child(tap_area, $"Main Menu UI/SHOP".get_index())
	tap_area.visible = true
	_on_screen("Main Menu UI/SHOP").connect(shop_pressed.emit)
	_on_screen("Main Menu UI/LEADERBOARD").connect(leaderboard_pressed.emit)
	_on_screen("Main Menu UI/SETTING").connect(settings_pressed.emit)
	_on_screen("Main Menu UI/Image").connect(tap_to_start_pressed.emit)
	_on_screen("Other UI/Button").connect(turn_pressed.emit)
	_clicked("Other UI/Pause/Pause Button").connect(pause_pressed.emit)
	_clicked("Auth/Login").connect(login_pressed.emit)
	_clicked("Auth/Register").connect(register_pressed.emit)


func _on_screen(path: String) -> Signal:
	return (get_node(path + "/_OnScreenButton") as OnScreenButton).pressed


func _clicked(path: String) -> Signal:
	return (get_node(path + "/_UguiButton") as UguiButton).clicked


## GameManager.Start: the black panel leaves upwards in 1 s (OutQuad, scaled time).
func play_open_transition() -> void:
	transition.visible = true
	_original_offset = transition.offset_max
	transition.offset_max = Vector2(_original_offset.x, OPEN_START)
	transition.offset_min = Vector2(-722, -620)
	_tween_opening = true
	_tween_t = 0.0


## GameManager.GameOver: the panel comes down again. Unity reloads the scene 1 s later.
func play_close_transition() -> void:
	if _original_offset == Vector2.INF:
		_original_offset = transition.offset_max
	transition.visible = true
	transition.offset_min = Vector2(transition.offset_min.x, CLOSE_START)
	transition.offset_max = _original_offset
	_tween_opening = false
	_tween_t = 0.0


func _process(dt: float) -> void:
	if _tween_t >= 0.0:
		_tween_t += dt
		var k := UiTween.out_quad(clampf(_tween_t / TRANSITION_TIME, 0.0, 1.0))
		if _tween_opening:
			transition.offset_max = Vector2(transition.offset_max.x, lerpf(OPEN_START, OPEN_END, k))
		else:
			transition.offset_min = Vector2(transition.offset_min.x, lerpf(CLOSE_START, CLOSE_END, k))
		if _tween_t >= TRANSITION_TIME:
			_tween_t = -1.0
	super(dt)
