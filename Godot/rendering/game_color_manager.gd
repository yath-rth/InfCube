class_name GameColorManager
extends Node
## Port of GameColorManager.cs. The component is disabled in the scene, but Awake still runs, so every start picks a
## random colour pair for the sky. Its `player` material is not assigned there, so the player keeps its own colour.

## Unity's Material reference; null in the scene.
@export var player: ShaderMaterial
@export_range(-1.0, 1.0) var player_tint := -0.33
## Fixed pair for tests and screenshots; -1 is the game's behaviour.
@export var forced_index := -1

## [color1 (sky), color2 (horizon)]
const COLORS: Array[Array] = [
	[Color(0.45882356, 0.8588236, 0.72156864, 0.0), Color(0.9294118, 0.34117648, 0.50980395, 0.0)],
	[Color(0.45882356, 0.7568628, 0.8588236, 0.0), Color(0.83921576, 0.27058825, 0.2901961, 0.0)],
	[Color(0.45882356, 0.56078434, 0.8588236, 0.0), Color(0.2627451, 0.5372549, 0.2392157, 0.0)],
	[Color(0.94117653, 0.35686275, 0.76470596, 0.0), Color(0.29803923, 0.8000001, 0.25882354, 0.0)],
	[Color(0.38431376, 0.76470596, 0.18823531, 0.0), Color(0.25882354, 0.39607847, 0.8000001, 0.0)],
	[Color(0.7647059, 0.76124066, 0.18823528, 0.0), Color(0.8, 0.2824634, 0.2588236, 0.0)],
]


func _enter_tree() -> void:
	set_color(forced_index if forced_index >= 0 else randi_range(0, COLORS.size() - 1))


func set_color(index: int) -> void:
	var sky: Color = COLORS[index][0]
	var horizon: Color = COLORS[index][1]
	if player != null:
		var c := sky.lerp(horizon, 0.5)
		player.set_shader_parameter(&"base_color", Color(c.r - player_tint, c.g - player_tint, c.b - player_tint, c.a))
	GameColors.set_sky_colors(sky, horizon)
