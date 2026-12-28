class_name GameRoot
extends Node3D
## Everything of the scene that is not UI, camera, light or sky: managers, player, pooled tiles, the hidden cube and
## the inactive start tiles. Assign `ui` (GameUI) and `camera_rig` (CameraRig) on the instance in main.tscn; both
## may stay empty.

@export var ui: Node
@export var camera_rig: Node3D


func _enter_tree() -> void:
	%SceneManager.camera_rig = camera_rig
	%GameManager.ui = ui
	ShopManager.points_manager = %PointsManager
	ShopManager.save_manager = %SaveManager
	ColorItemFunction.set_player_color = GameColors.set_player_color


func _ready() -> void:
	if camera_rig != null:
		%Player.set_camera(camera_rig.get("game_view"))
	%Player.bg_particles = SceneSlot.resolve(%RandomParticles)
	if ui != null:
		_connect_auth_ui()


## The canvas resolves its node references in its own _ready, so this cannot run earlier. It must stay before
## GameRoot in the tree.
func _connect_auth_ui() -> void:
	%Auth.auth_ui = ui.get("auth_ui")
	if %Auth.is_authenticated:
		UnityRuntime.set_active(%Auth.auth_ui, false)
	%Auth.username_input = ui.get("username_input")
	%Auth.password_input = ui.get("password_input")
	# Log in and register are the only buttons of the original scene that call game code
	if ui.has_signal("login_pressed"):
		ui.connect("login_pressed", %Auth.on_login_button)
		ui.connect("register_pressed", %Auth.on_register_button)
