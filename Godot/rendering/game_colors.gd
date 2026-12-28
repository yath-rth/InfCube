class_name GameColors
## Colours that are changed at runtime through shared materials, like Unity's Material assets.
## All colours are sRGB, as serialized in the Unity project.

const PLAYER: ShaderMaterial = preload("res://rendering/materials/player.tres")
const SKYBOX: ShaderMaterial = preload("res://rendering/materials/skybox.tres")


## player.SetColor("_BaseColor", color): recolours every player, network player and their particles.
static func set_player_color(color: Color) -> void:
	PLAYER.set_shader_parameter(&"base_color", color)


static func get_player_color() -> Color:
	return PLAYER.get_shader_parameter(&"base_color")


static func set_sky_colors(sky: Color, horizon: Color) -> void:
	SKYBOX.set_shader_parameter(&"sky_color", sky)
	SKYBOX.set_shader_parameter(&"horizon_color", horizon)
