extends Node3D
## Renders one effect at fixed times with a fixed seed and saves PNGs, then quits.
## godot --path Godot --resolution 540x960 res://effects/demo/random_particles.tscn -- --out=C:/some/dir
## Without --out it just plays in real time.

@export var effect: PackedScene
@export var times := PackedFloat32Array([0.1, 0.5, 1.0, 3.0])
@export var emitter_velocity := Vector3.ZERO
@export var attach_to_camera := false
@export var pin_to_origin := true

const STEP := 1.0 / 60.0

var _systems: Array[UnityParticles] = []
var _node: Node3D


func _ready() -> void:
	_node = effect.instantiate()
	for n: Node in [_node] + _node.get_children():
		if n is UnityParticles:
			n.random_seed = 12345
			_systems.append(n)
	if attach_to_camera:
		$Camera3D.add_child(_node)
	else:
		if pin_to_origin:
			_node.position = Vector3.ZERO
		add_child(_node)
	_node.show()
	for ps in _systems:
		ps.play()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_capture.call_deferred(arg.trim_prefix("--out="))


func _process(delta: float) -> void:
	_node.position += emitter_velocity * delta


func _capture(dir: String) -> void:
	set_process(false)
	DirAccess.make_dir_recursive_absolute(dir)
	for ps in _systems:
		ps.set_process(false)
	var t := 0.0
	for stop in times:
		while t < stop - STEP * 0.5:
			_node.position += emitter_velocity * STEP
			for ps in _systems:
				ps.simulate(STEP)
			t += STEP
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var file := "%s/%s_%.2f.png" % [dir, name.to_snake_case(), stop]
		get_viewport().get_texture().get_image().save_png(file)
		print(file, " ", _systems.map(func(p: UnityParticles) -> int: return p.particle_count()))
	get_tree().quit()
