class_name PathSpawner
extends Node
## pathSpawner.cs: lays the own path at the start tile's height and the opponent's path, mirrored in x, at y = -1.
## Positions are in Unity space.

const SAVE_ID := "PathSpawner"

static var instance: PathSpawner
## `static event Action<List<PathSpawnData>> pathInfoEvent`
static var path_info_listeners: Array[Callable] = []

@export var player: Player
@export_range(0, 2) var tile_size := 1.25
@export_range(0, 10) var tiles_ahead := 1.3
@export var start_tile: Node3D

var count := 0
var side := -1
var start_count := 10
var start_mirror_count := 10
var tile_count := 0
var mirror_count := 0
var mirror_side := -1
var spawned_tiles: Array[Node3D] = []
var spawned_mirror_tiles: Array[Node3D] = []
var current_path: Array[PathSpawnData] = []
var previous_path: Array[PathSpawnData] = []
var remote_player: Node3D
var path: Array[PathInfo] = []
var mirrored_path: Array[PathInfo] = []
var spawn_pos := Vector3.ZERO
var mirror_pos := Vector3.ZERO
# read positions, so that the long queues need no pop_front
var _path_read := 0
var _mirror_read := 0
var _sent := false
var _coin_chance := 0.0


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	if player == null:
		player = Player.instance
	spawn_pos = Unity.flip(start_tile.global_position) if start_tile != null else Vector3.ZERO
	mirror_pos = spawn_pos
	current_path.append(PathSpawnData.new(-1, start_count))
	if SaveManager.instance != null:
		SaveManager.instance.register_object(self)
		SaveManager.instance.load_data_for_object(self)
		for listener: Callable in path_info_listeners.duplicate():
			listener.call(previous_path)


func _exit_tree() -> void:
	if instance == self:
		instance = null


func initialize(p_path: Array[PathInfo], remote: Node3D) -> void:
	_spawn_start_tile()
	_spawn_mirror_start_tile()

	remote_player = remote
	path = p_path.duplicate()
	mirrored_path = p_path.duplicate()
	_path_read = 0
	_mirror_read = 0

	var info := _dequeue()
	side = info.side
	count = info.count
	info = _dequeue_mirror()
	mirror_side = info.side
	mirror_count = info.count
	current_path.append(PathSpawnData.new(side, count))

	if player != null:
		player.change_dir(side)


func update_path(extension: Array[PathInfo]) -> void:
	_sent = false
	path.append_array(extension)
	mirrored_path.append_array(extension)


## Queue.Count of the own path
func path_left() -> int:
	return path.size() - _path_read


func _dequeue() -> PathInfo:
	if _path_read >= path.size():
		return null
	_path_read += 1
	return path[_path_read - 1]


func _dequeue_mirror() -> PathInfo:
	if _mirror_read >= mirrored_path.size():
		return null
	_mirror_read += 1
	return mirrored_path[_mirror_read - 1]


func _process(_delta: float) -> void:
	if SceneManager.game_state != 1:
		return
	if ObjectPooler.instance == null or GameManager.instance.is_game_over:
		return
	if spawned_tiles.is_empty():
		return  # the original throws here every frame until a welcome message arrived

	if path_left() <= 50 and not _sent:
		ConnectionManager.instance.send_map_over()
		_sent = true

	if count <= 0:
		var info := _dequeue()
		if info == null:
			# Queue.Dequeue throws in the original, which skips the rest of Update: no more tiles for either player.
			# Reached when the opponent left and the server no longer answers map_over.
			return
		side = info.side
		count = info.count
		current_path.append(PathSpawnData.new(side, count))

	if mirror_count <= 0:
		var info := _dequeue_mirror()
		if info == null:
			return
		mirror_side = info.side
		mirror_count = info.count

	var step := tile_size / 1.41
	var dist := player.global_position.distance_to(spawned_tiles[-1].global_position)
	if dist < tiles_ahead * tile_size:
		if start_count > 0:
			_spawn_start_tile()
		else:
			spawn_pos.z += step
			if side == 0:
				spawn_pos.x += step
			elif side == 1:
				spawn_pos.x -= step
			_spawn_tile(0)
			count -= 1
			if _coin_chance < 0.0:  # never true: coins are switched off in the original
				var coin := ObjectPooler.instance.get_object(1)
				var p := spawned_tiles[-1].global_position
				coin.global_position = Vector3(p.x, 0.5, p.z)
				UnityRuntime.set_active(coin, true)

	if remote_player == null:
		return

	var remote_dist := remote_player.global_position.distance_to(spawned_mirror_tiles[-1].global_position)
	if remote_dist < tiles_ahead * tile_size:
		if start_mirror_count > 0:
			_spawn_mirror_start_tile()
		else:
			mirror_pos.z += step
			if mirror_side == 0:
				mirror_pos.x -= step
			elif mirror_side == 1:
				mirror_pos.x += step
			_spawn_mirror_tile(0)
			mirror_count -= 1


func get_current_tile() -> int:
	return tile_count


# ── Tile helpers ──

func _place(pool_index: int, pos: Vector3, rotated: bool) -> Node3D:
	var tile := ObjectPooler.instance.get_object(pool_index)
	tile.global_position = Unity.flip(pos)
	tile.scale = Vector3(tile_size, 0.2, tile_size)
	if rotated:
		tile.quaternion = Unity.yaw(-45.0)
	return tile


func _spawn_start_tile() -> void:
	spawn_pos.z += tile_size
	spawned_tiles.append(_place(0, spawn_pos, false))
	start_count -= 1
	tile_count += 1


func _spawn_mirror_start_tile() -> void:
	mirror_pos.z += tile_size
	mirror_pos.y = -1.0
	spawned_mirror_tiles.append(_place(0, mirror_pos, false))
	start_mirror_count -= 1


func _spawn_tile(pool_index: int) -> void:
	spawn_pos.y = start_tile.global_position.y
	spawned_tiles.append(_place(pool_index, spawn_pos, true))
	tile_count += 1


func _spawn_mirror_tile(pool_index: int) -> void:
	mirror_pos.y = -1.0
	spawned_mirror_tiles.append(_place(pool_index, mirror_pos, true))


# ── ISaveFuncs ──

func load_data(data: Dictionary) -> void:
	previous_path.clear()
	for e: Dictionary in data.get("_path", []):
		previous_path.append(PathSpawnData.new(int(e.get("side", 0)), int(e.get("count", 0))))


func save_data() -> Dictionary:
	var list := []
	for e in current_path:
		list.append({"side": e.side, "count": e.count})
	return {"_path": list}
