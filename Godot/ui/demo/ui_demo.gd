extends Node
## Shows every UI screen and saves PNGs at 540x960 and 1280x720.
##   godot --path Godot res://ui/demo/ui_demo.tscn -- [--out=dir] [--only=screen,...] [--size=540x960] [--bg=dir]
## --bg: folder with <size>/<screen or menu_world_only>.png pictures to put behind the UI (for comparisons).
## The UI renders into a linear (HDR 2D) SubViewport, because the Unity project blends its UI in linear space.

const SCREENS := ["menu_auth", "menu_loggedin", "shop", "leaderboard_empty", "leaderboard_sample_rows", "game", "end_screen", "pause_menu", "transition_open", "transition_close"]
const SIZES := [Vector2i(540, 960), Vector2i(1280, 720)]

class SampleService:
	extends LeaderboardService
	func is_ready() -> bool:
		return true
	func get_scores(_id: String, _o: int, limit: int) -> Dictionary:
		var rows := []
		for i in 5:
			rows.append({player_name = "SampleName#%d" % (1000 + i), rank = i, score = 250.0 - 10.0 * i})
		return {ok = true, error = "", results = rows, total = 5, limit = limit}

var _args := {}
var _world: SubViewport
var _output: SubViewport
var _bg: TextureRect
var ui: GameUI


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else ""
	_world = SubViewport.new()
	_world.use_hdr_2d = true
	_world.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_world)
	var back := CanvasLayer.new()
	back.layer = -10
	_world.add_child(back)
	_bg = TextureRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.add_child(_bg)
	_output = SubViewport.new()
	_output.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_output)
	var conv := TextureRect.new()
	conv.texture = _world.get_texture()
	conv.material = ShaderMaterial.new()
	conv.material.shader = load("res://ui/demo/linear_to_srgb.gdshader")
	_output.add_child(conv)
	var show_rect := TextureRect.new()
	show_rect.texture = _output.get_texture()
	show_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	show_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	show_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(show_rect)
	var out: String = _args.get("out", "user://ui_demo")
	for s: Vector2i in SIZES:
		var tag := "%dx%d" % [s.x, s.y]
		if _args.has("size") and _args.size != tag:
			continue
		_world.size = s
		_output.size = s
		DirAccess.make_dir_recursive_absolute(out + "/" + tag)
		for screen: String in SCREENS:
			if _args.has("only") and not screen in _args.only.split(","):
				continue
			await _show(screen, tag)
			await RenderingServer.frame_post_draw
			var path := "%s/%s/%s.png" % [out, tag, screen]
			_output.get_texture().get_image().save_png(path)
			print("saved ", ProjectSettings.globalize_path(path))
	get_tree().quit()


func _background(tag: String, screen: String) -> Texture2D:
	if _args.has("bg"):
		for n: String in [screen + "_bg", "menu_world_only"]:
			var p := "%s/%s/%s.png" % [_args.bg, tag, n]
			if FileAccess.file_exists(p):
				return ImageTexture.create_from_image(Image.load_from_file(p))
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.colors = [Color(0.72, 0.68, 0.22), Color(0.62, 0.42, 0.2)]
	g.fill_to = Vector2(0, 1)
	return g


func _show(screen: String, tag: String) -> void:
	if ui:
		ui.free()
	_bg.texture = _background(tag, screen)
	ui = load("res://ui/canvas.tscn").instantiate()
	_world.add_child(ui)
	var wait := 0.3
	match screen:
		"menu_auth":
			wait = 2.4
		"menu_loggedin":
			ui.auth_ui.visible = false
			wait = 2.4
		"shop":
			ui.auth_ui.visible = false
			ui.main_menu_obj.visible = false
			ui.shop_menu_obj.visible = true
		"leaderboard_empty", "leaderboard_sample_rows":
			ui.auth_ui.visible = false
			ui.main_menu_obj.visible = false
			if screen != "leaderboard_empty":
				(ui.leaderboard_obj.get_node("_LeaderboardManager") as LeaderboardManager).service = SampleService.new()
			ui.leaderboard_obj.visible = true
		"game":
			ui.auth_ui.visible = false
			ui.main_menu_obj.visible = false
			ui.other_ui_obj.visible = true
			ui.score_text.text = "012"
			wait = 0.8
		"end_screen":
			ui.auth_ui.visible = false
			ui.main_menu_obj.visible = false
			ui.end_screen_obj.visible = true
		"pause_menu":
			ui.auth_ui.visible = false
			ui.main_menu_obj.visible = false
			ui.pause_menu_obj.visible = true
			wait = 1.6
		"transition_open":
			ui.play_open_transition()
		"transition_close":
			ui.play_close_transition()
	await get_tree().create_timer(wait).timeout
	await get_tree().process_frame
	await get_tree().process_frame
