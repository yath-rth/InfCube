class_name NetworkPlayer
extends Node3D
## NetworkPlayer.cs: the opponent, mirrored in x and one unit lower, on the mirrored path at y = -1.
## The original's vertical velocity is computed but never applied, so its height never changes.

@export var bg_particles: Node3D
@export var move_particles: Node3D
@export_range(0, 100) var gravity := 11.0
@export_range(0, 100) var rotation_speed := 35.0
@export var side := 0

var unity_position: Vector3:
	get: return Unity.flip(global_position)
	set(v): global_position = Unity.flip(v)

var _speed := 0.0


func set_initial_side(network_side: int) -> void:
	side = -1 if network_side == 0 else 1


func handle_turn(turn: InputPayload) -> void:
	side = 1 if turn.side == 0 else -1
	unity_position = Vector3(-turn.pos_x, unity_position.y, turn.pos_z)


func set_speed(speed: float) -> void:
	_speed = speed


func _physics_process(_delta: float) -> void:
	if SceneManager.game_state != 1 or Engine.time_scale == 0.0:
		return
	if GameManager.instance.is_game_over:
		return
	unity_position += Vector3(side, 0, 1).normalized() * UnityRuntime.FIXED_DELTA * _speed


func _process(_delta: float) -> void:
	if SceneManager.game_state != 1:
		return
	if GameManager.instance.is_game_over:
		UnityRuntime.set_active(move_particles, false)
		return
	ConnectionManager.instance.process_turn(self)
	UnityRuntime.set_active(move_particles, true)
	quaternion = UnityRuntime.quat_lerp(quaternion, Unity.yaw(side * 45.0), UnityRuntime.delta_time * rotation_speed)
	if bg_particles != null:
		var p := unity_position
		bg_particles.global_position = Vector3(p.x, bg_particles.global_position.y, -(p.z + 20.0))
