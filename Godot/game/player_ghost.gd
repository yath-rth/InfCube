class_name PlayerGhost
extends Node3D
## PlayerGhost.cs: replays the path of the previous run. Its object is inactive in the scene and nothing activates it,
## so none of this runs in the shipped game.

@export var tile_faller: Node3D
@export var scorer: Node3D
@export var is_grounded := false

var _side := 0
var _count := 0
var _path_index := 0
var _velocity_y := 0.0
var _path: Array[PathSpawnData] = []
var _distance_travelled := 0.0
var _tile_distance := 0.0


func _ready() -> void:
	visibility_changed.connect(_on_visibility_changed)
	_on_visibility_changed()


func _on_visibility_changed() -> void:
	var on := is_visible_in_tree()
	if on and not PathSpawner.path_info_listeners.has(get_path_data):
		UnityRuntime.set_active(tile_faller, false)
		UnityRuntime.set_active(scorer, false)
		PathSpawner.path_info_listeners.append(get_path_data)
	elif not on:
		PathSpawner.path_info_listeners.erase(get_path_data)


func _exit_tree() -> void:
	PathSpawner.path_info_listeners.erase(get_path_data)


func _process(_delta: float) -> void:
	if not is_visible_in_tree() or Player.instance == null or SceneManager.game_state != 1:
		return
	var dt := UnityRuntime.delta_time
	UnityRuntime.set_active(tile_faller, true)
	UnityRuntime.set_active(scorer, true)  # `moveParticles` is child 1, the score counter, in the original
	if not is_grounded:
		_velocity_y -= Player.instance.get_gravity() * dt
	else:
		_velocity_y = 0.0
	quaternion = UnityRuntime.quat_lerp(quaternion, Unity.yaw(_side * 45.0), dt * 0.2)
	var displacement := Vector3(_side, _velocity_y, 1).normalized() * dt * Player.instance.get_speed()
	global_position += Unity.flip(displacement)
	_distance_travelled += Vector3(displacement.x, 0, displacement.z).length()
	if _distance_travelled >= _tile_distance:
		_distance_travelled -= _tile_distance
		_count -= 1
		if _count <= 0 and _path_index < _path.size() - 1:
			_path_index += 1
			_side = _get_side(_path[_path_index].side)
			_count = _path[_path_index].count


func get_path_data(data: Array[PathSpawnData]) -> void:
	_path = data
	if data.is_empty():
		push_error("ArgumentOutOfRangeException: no previous path")
		return
	_path_index = 0
	_side = _get_side(_path[0].side)
	_count = _path[0].count + 3
	_tile_distance = PathSpawner.instance.tile_size
	_distance_travelled = 0.0


func _get_side(s: int) -> int:
	match s:
		0: return 1
		1: return -1
	return 0
