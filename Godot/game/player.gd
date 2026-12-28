class_name Player
extends Node3D
## player.cs. All state is in Unity space; `unity_position` converts.

signal player_died

static var instance: Player

## the "Game View" virtual camera, moved in world space
@export var cam: Node3D
## "Random Particles"
@export var bg_particles: Node3D
@export var move_particles: Node3D
@export var tile_faller: Node3D
@export var scorer: Node3D
@export_range(0, 100) var gravity := 11.0
@export_range(0, 100) var rotation_speed := 35.0
@export var side := 0
@export var temp_side := 0
## The cube follows the path by itself. On in the Unity scene, where it left the player nothing to do.
@export var auto_turn := false
@export var tile_layer := 128

var unity_position: Vector3:
	get: return Unity.flip(global_position)
	set(v): global_position = Unity.flip(v)

var is_grounded := true
var velocity := Vector3.ZERO
var _speed := 0.0
var _camera_offset := Vector3.ZERO
var _last_sent_side := -2147483648

const SAVE_ID := "Player"


func _enter_tree() -> void:
	if instance != null and instance != self:
		instance.queue_free()
	instance = self


func _ready() -> void:
	UnityRuntime.set_active(tile_faller, false)
	UnityRuntime.set_active(scorer, false)
	UnityRuntime.set_active(move_particles, false)
	set_camera(cam)


func set_camera(node: Node3D) -> void:
	cam = node
	if cam != null:
		_camera_offset = cam.global_position - global_position


func _exit_tree() -> void:
	if instance == self:
		instance = null


# ── ISaveFuncs ──

func load_data(_data: Dictionary) -> void:
	print("Save Opened")


func save_data() -> Dictionary:
	var p := unity_position
	return {"posx": p.x, "posz": p.z, "speed": _speed}


# ── Movement ──

func _auto_turn_raycast() -> void:
	const CHECK_DISTANCE := 1.5
	const RAY_LENGTH := 2.0
	var physics := UnityRuntime.instance.physics
	var p := unity_position
	var tile_right := physics.raycast_down(p + Vector3(CHECK_DISTANCE, 1, CHECK_DISTANCE), RAY_LENGTH, tile_layer)
	var tile_left := physics.raycast_down(p + Vector3(-CHECK_DISTANCE, 1, CHECK_DISTANCE), RAY_LENGTH, tile_layer)

	var new_side := side
	if tile_right and side != 1:
		new_side = 1
	elif tile_left and side != -1:
		new_side = -1

	if new_side != side:
		side = new_side
		temp_side = new_side
		if side != _last_sent_side:
			_last_sent_side = side
			if ConnectionManager.instance != null:
				ConnectionManager.instance.send_move_input(0 if side == -1 else 1)


func set_speed(speed: float) -> void:
	_speed = speed


func _physics_process(_delta: float) -> void:
	if SceneManager.game_state != 1 or Engine.time_scale == 0.0:
		return
	if GameManager.instance.is_game_over:
		return
	const DT := UnityRuntime.FIXED_DELTA
	_check_grounded()
	if not is_grounded:
		velocity.y -= gravity * DT
	else:
		velocity.y = 0.0
	var p := unity_position
	p += Vector3(side, 0, 1).normalized() * DT * _speed
	p += Vector3(0, velocity.y, 0) * DT
	unity_position = p


func _process(_delta: float) -> void:
	if SceneManager.game_state == 0:
		UnityRuntime.set_active(tile_faller, false)
		UnityRuntime.set_active(scorer, false)
		return
	if SceneManager.game_state == 1:
		if GameManager.instance.is_game_over:
			return
		if auto_turn:
			_auto_turn_raycast()
		UnityRuntime.set_active(tile_faller, true)
		UnityRuntime.set_active(scorer, true)
		UnityRuntime.set_active(move_particles, true)
		quaternion = UnityRuntime.quat_lerp(quaternion, Unity.yaw(side * 45.0), UnityRuntime.delta_time * rotation_speed)
		if cam != null:
			cam.global_position = global_position + _camera_offset
		if bg_particles != null:
			var p := unity_position
			bg_particles.global_position = Vector3(p.x, bg_particles.global_position.y, -(p.z + 20.0))


func _check_grounded() -> void:
	is_grounded = UnityRuntime.instance.physics.raycast_down(unity_position, 0.5, tile_layer)


func get_speed() -> float:
	return _speed


## Returns the speed, as in the original
func get_gravity() -> float:
	return _speed


func turn() -> void:
	if SceneManager.game_state == 1:
		temp_side *= -1
		side = temp_side
		# 0/1 like auto turn. The original sent -1/1, and the opponent read both as "1".
		_last_sent_side = side
		ConnectionManager.instance.send_move_input(0 if side == -1 else 1)


func change_dir(p_side: int) -> void:
	if p_side == 0:
		temp_side = -1
	elif p_side == 1:
		temp_side = 1
