extends Node3D
## Rendering demo: rebuilds a captured Unity frame from demo/states/<name>.json and can save it as a PNG.
## godot --path Godot --resolution 540x960 res://rendering/demo/demo.tscn -- --state=game_turn8_540x960 --out=C:/x.png
## Options: --color=0..5 (sky pair, default 5), --sky-only, --no-post, --no-ssao, --frames=N

const EULER := EULER_ORDER_YXZ # Unity applies Z, then X, then Y

var _args := {"state": "game_turn8_540x960", "out": "", "color": "5", "frames": "8"}


func _ready() -> void:
	# The game takes these from project.godot; set here so that the demo does not depend on it.
	get_viewport().msaa_3d = Viewport.MSAA_4X
	RenderingServer.directional_shadow_atlas_set_size(4096, false)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	($Environment/GameColorManager as GameColorManager).set_color(int(_args.color))
	var state: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://rendering/demo/states/%s.json" % _args.state))
	var rig: CameraRig = $CameraRig
	rig.set_process(false)
	var cam := rig.camera
	cam.position = _v(state.camera.position)
	var q: Array = state.camera.rotation
	cam.quaternion = Unity.quat(q[0], q[1], q[2], q[3])
	cam.size = float(state.camera.size) * 2.0
	if not _args.has("sky-only"):
		_build(state)
	var effects := ($Environment/WorldEnvironment as WorldEnvironment).compositor.compositor_effects
	effects[0].enabled = not _args.has("no-ssao")
	effects[1].enabled = not _args.has("no-post")
	if _args.out != "":
		for i in 3:
			await get_tree().process_frame # Windows scales the initial window by the DPI
		get_window().size = Vector2i(state.screen[0], state.screen[1])
		for i in int(_args.frames):
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_args.out)
		get_tree().quit()


func _build(state: Dictionary) -> void:
	var tile: Mesh = preload("res://rendering/meshes/rounded_cube.tres")
	var ghost: Mesh = preload("res://rendering/meshes/ghost_cube.tres")
	for o: Dictionary in state.objects:
		var node := MeshInstance3D.new()
		match o.materials[0]:
			"Player":
				node.mesh = tile
				node.set_surface_override_material(0, preload("res://rendering/materials/player.tres"))
			"Tile":
				node.mesh = tile
			"GhostTile":
				node.mesh = ghost
			"PlayerGhost":
				node.mesh = ghost
				node.material_override = preload("res://rendering/materials/player_ghost.tres")
			_:
				continue
		node.transform = Transform3D(_basis(o.euler).scaled_local(_scale(o.scale)), _v(o.position))
		add_child(node)
	for s: Dictionary in state.particles:
		var billboard: bool = not s.world
		for p: Dictionary in s.list:
			if p.size <= 0.0:
				continue
			var node := MeshInstance3D.new()
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.set_instance_shader_parameter(&"receive_shadows", 0.0)
			if billboard:
				var quad := QuadMesh.new()
				quad.material = preload("res://rendering/materials/background_particles.tres")
				node.mesh = quad
				var world := Transform3D(_basis(s.euler), _v(s.position)) * _v(p.pos)
				node.transform = Transform3D($CameraRig.camera.basis * Basis(Vector3.BACK, -deg_to_rad(p.rot[2])), world)
			else:
				node.mesh = preload("res://rendering/meshes/unity_cube.tres")
				node.material_override = preload("res://rendering/materials/player.tres")
				node.transform = Transform3D(_basis(s.euler), _v(p.pos)) # render alignment Local
			node.scale = Vector3.ONE * p.size
			add_child(node)


func _v(a: Array) -> Vector3:
	return Unity.vec(a[0], a[1], a[2])


func _scale(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _basis(e: Array) -> Basis:
	return Basis.from_euler(Vector3(-deg_to_rad(e[0]), -deg_to_rad(e[1]), deg_to_rad(e[2])), EULER)
