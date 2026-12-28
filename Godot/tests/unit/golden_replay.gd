extends Node
## Replays a run recorded inside the real Unity build (tests/golden, made by tests/tools/unity_oracle.cs) through
## game_root.tscn and compares player, opponent, score and tiles frame by frame.
## Run with the frame rate of the recording:
##   godot --headless --fixed-fps 50 --path Godot res://tests/unit/golden_replay.tscn -- g50 50 4 auto

var dt := 0.02
var speed := 4.0
var mode := "auto"
var file := "g50"
var rows: Array[PackedStringArray] = []
## "mirror,index" -> Array of [row index, values]
var tile_rows := {}
var root: GameRoot
var frame := -1
var last_side := 0
var remote: NetworkPlayer
var worst := {}
var late: Node
var checks_failed := 0


class Late extends Node:
	var f: Callable
	func _process(_d: float) -> void:
		f.call()


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() >= 4:
		file = args[0]
		dt = 1.0 / float(args[1])
		speed = float(args[2])
		mode = args[3]
	SaveManager.path = "user://golden_%s.json" % file
	var text := FileAccess.get_file_as_bytes("res://tests/golden/%s.csv.gz" % file).decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	for line in text.split("\n", false):
		var c := line.split(",")
		if c[0] == "P":
			rows.append(c)
		elif c[0] == "T":
			var key := c[1] + "," + c[2]
			if not tile_rows.has(key):
				tile_rows[key] = []
			tile_rows[key].append([rows.size() - 1, c])
	root = load("res://game/game_root.tscn").instantiate()
	add_child(root)
	late = Late.new()
	late.process_priority = 2000
	(late as Late).f = _late
	add_child(late)


static func path() -> Array[PathInfo]:
	var s := [12345]
	var rnd := func() -> int:
		s[0] = (s[0] * 1103515245 + 12345) & 0x7fffffff
		return s[0] >> 16
	var out: Array[PathInfo] = []
	var side: int = rnd.call() % 2
	for i in 1000:
		var count: int = rnd.call() % 3 + 1
		side ^= 1
		out.append(PathInfo.new(side, count))
	return out


func _late() -> void:
	if frame < 0:
		if UnityRuntime.time_since_level_load < 1.5:
			return
		Player.instance.auto_turn = mode == "auto"
		var w := WelcomePayload.new()
		w.player_id = "player-test"
		w.path = path()
		w.start_speed = speed
		ConnectionManager.instance.handle_welcome(w)
		remote = ConnectionManager.instance.remote_players[0]
		SceneManager.instance.game()
		frame = 0
		return
	frame += 1
	var i := frame + 1  # the recording has two rows for frame 0
	if i >= rows.size():
		_finish()
		return
	var p := Player.instance
	var a := p.unity_position
	if SceneManager.game_state == 1:
		speed = NetJson.f32(minf(12.0, speed + NetJson.f32(NetJson.f32(0.01) * dt)))
		p.set_speed(speed)
		remote.set_speed(speed)
	if p.side != last_side:
		last_side = p.side
		ConnectionManager.instance.pending_turns.append(InputPayload.new(0 if p.side == -1 else 1, 0, a))
	var r := rows[i]
	var b := remote.unity_position
	_cmp("state", SceneManager.game_state, float(r[3]))
	_cmp("player x", a.x, float(r[4]))
	_cmp("player y", a.y, float(r[5]))
	_cmp("player z", a.z, float(r[6]))
	_cmp("player yaw", 0.0, absf(angle_difference(-p.rotation.y, deg_to_rad(float(r[7])))))
	_cmp("side", p.side, float(r[8]))
	_cmp("opponent x", b.x, float(r[9]))
	_cmp("opponent y", b.y, float(r[10]))
	_cmp("opponent z", b.z, float(r[11]))
	_cmp("opponent side", remote.side, float(r[13]))
	_cmp("score", PointsManager.instance.score, float(r[14]))
	if p.side != 99 and r[3] == "0":
		_cmp("cube scale", root.get_node("Cube").scale.x, float(r[15]))
	_tiles(PathSpawner.instance.spawned_tiles, 0, i)
	_tiles(PathSpawner.instance.spawned_mirror_tiles, 1, i)


var tile_seen := {}
var fling: Array[float] = []


func _tiles(list: Array[Node3D], m: int, row: int) -> void:
	# the pool holds 200 tiles, 100 per path; after that the recording files reused ones under their first index
	for k in range(maxi(0, list.size() - 40), mini(100, list.size())):
		var key := "%d,%d" % [m, k]
		if not tile_rows.has(key):
			_cmp("missing tile", 1, 0)
			continue
		var recs: Array = tile_rows[key]
		var at: int = tile_seen.get(key, 0)
		while at + 1 < recs.size() and recs[at + 1][0] <= row:
			at += 1
		tile_seen[key] = at
		var c: PackedStringArray = recs[at][1]
		var tile := list[k] as Tile
		var q := Unity.flip(tile.global_position)
		var gp := Vector3(float(c[3]), float(c[4]), float(c[5]))
		var kinematic := c[13] == "1"
		_cmp("tile kinematic", 1 if tile.body.kinematic else 0, float(c[13]))
		_cmp("tile active", 1 if tile.visible else 0, float(c[14]))
		if tile.body.kinematic and kinematic and tile.visible:
			_cmp("tile position", 0, q.distance_to(gp))
		if not kinematic and not tile.body.kinematic:
			_cmp("falling tile drop", q.y, gp.y)
			_cmp("falling tile sideways", 0, Vector2(q.x - gp.x, q.z - gp.z).length())
			_cmp("falling tile scale", tile.scale.x, float(c[10]))


func _cmp(what: String, got: float, want: float) -> void:
	var e := absf(got - want)
	if not worst.has(what):
		worst[what] = [0.0, 0, 0.0, 0, 0, 0, 0]  # worst, its frame, sum, samples, over the limit, run, longest run
	var w: Array = worst[what]
	w[2] += e
	w[3] += 1
	if e > LIMITS.get(what, 0.0):
		w[4] += 1
	w[5] = w[5] + 1 if e > _loose_limit(what) else 0
	w[6] = maxi(w[6], w[5])
	if e > w[0]:
		w[0] = e
		w[1] = frame


## largest accepted error; exact things are 0
const LIMITS := {
	"player x": 0.02, "player y": 0.02, "player z": 0.002, "player yaw": 0.05, "opponent x": 0.02, "opponent y": 1e-5,
	"opponent z": 0.02, "cube scale": 0.01, "tile position": 0.02,
}
## A recording that is not at 50 fps interleaves frames and fixed steps with its own phase, so everything may happen
## one fixed step earlier or later. Then a value may be off by 1.5 steps of travel, and by more only for MAX_RUN
## seconds around an event; tiles (many per frame) may be off in a small share of the samples.
const TILE_SHARE := 0.02
const MAX_RUN := 0.05


func _loose_limit(what: String) -> float:
	if what in ["player x", "player z", "opponent x", "opponent z", "cube scale"]:
		return 1.5 * 0.02 * speed
	return 0.2 if what == "player yaw" else float(LIMITS.get(what, 0.0))


func _finish() -> void:
	for what: String in worst:
		var w: Array = worst[what]
		var limit: float = LIMITS.get(what, INF if what.begins_with("falling") else 0.0)
		var ok: bool = w[0] <= limit
		if not ok and dt != 0.02:
			ok = w[4] <= TILE_SHARE * w[3] if what.begins_with("tile") else w[6] * dt <= MAX_RUN + 0.001
		if not ok:
			checks_failed += 1
		print("%s %-22s worst %.5f at frame %d, mean %.6f, off in %d of %d, longest %d" % ["ok  " if ok else "FAIL", what, w[0], w[1], w[2] / w[3], w[4], w[3], w[6]])
	print("golden %s: %d frames, %d failed" % [file, frame, checks_failed])
	get_tree().quit(1 if checks_failed > 0 else 0)
