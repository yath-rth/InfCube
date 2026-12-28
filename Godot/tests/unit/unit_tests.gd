extends Node
## Unit tests. Golden files in tests/golden come from the real Unity build (tests/tools/unity_oracle.cs).
##   godot --headless --fixed-fps 50 --path Godot res://tests/unit/unit_tests.tscn

var failed := 0
var passed := 0
var root: GameRoot


func _ready() -> void:
	SaveManager.path = "user://unit_save.json"
	for m in get_method_list():
		if str(m.name).begins_with("test_"):
			var before := failed
			await call(m.name)
			print("%s %s" % ["ok  " if failed == before else "FAIL", m.name])
	print("unit tests: %d checks, %d failed" % [passed + failed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func check(what: String, ok: bool, detail: Variant = "") -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("  FAIL %s %s" % [what, detail])


func near(what: String, got: float, want: float, tolerance := 1e-4) -> void:
	check(what, absf(got - want) <= tolerance, "got %s, want %s" % [got, want])


## A fresh game scene; `save` is the text of the save file, or "" for none
func game(save := "") -> void:
	if is_instance_valid(root):
		root.free()
	DirAccess.remove_absolute(SaveManager.path)
	if save != "":
		var f := FileAccess.open(SaveManager.path, FileAccess.WRITE)
		f.store_string(save)
		f.close()
	SceneManager.game_state = 0
	Engine.time_scale = 1.0
	root = load("res://game/game_root.tscn").instantiate()
	add_child(root)
	await get_tree().process_frame


func welcome(path: Array[PathInfo], speed := 4.0) -> void:
	var w := WelcomePayload.new()
	w.player_id = "player-me"
	w.path = path
	w.start_speed = speed
	ConnectionManager.instance.handle_welcome(w)


func some_path(n: int) -> Array[PathInfo]:
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 5
	var out: Array[PathInfo] = []
	for i in n:
		out.append(PathInfo.new(i % 2, rnd.randi_range(1, 3)))
	return out


func seconds(s: float) -> void:
	for i in roundi(s * 50.0):
		await get_tree().process_frame


func press(key: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = key
		e.pressed = down
		(root.get_node("%InputManager") as InputManager)._input(e)


# ── Wire format and random numbers ──

func test_json_matches_newtonsoft_byte_for_byte() -> void:
	var messages: Array[String] = []
	var bytes := PackedByteArray([0, 0, 0, 0])
	var wrong := 0
	var count := 0
	for line in FileAccess.get_file_as_string("res://tests/golden/unity_json.tsv").split("\n", false):
		var c := line.split("\t")
		if c[0] == "F":
			bytes.encode_s32(0, int(c[1]))
			count += 1
			if NetJson.number(bytes.decode_float(0)) != c[2]:
				wrong += 1
				if wrong < 6:
					print("  float ", c[2], " written as ", NetJson.number(bytes.decode_float(0)))
		elif c[0] == "M":
			messages.append(c[1])
	check("floats", wrong == 0 and count > 2000, "%d of %d differ" % [wrong, count])
	var mine := [
		ClientMessage.new("join", "testing", ""),
		ClientMessage.new("input", "testing", "player-ab12", InputPayload.new(-1, 17, Vector3(-3.5461, 0.2979, 12))),
		ClientMessage.new("position", "testing", "player-ab12", PositionPayload.new(Vector3(-0.0041, -1.0125, 1e-5))),
		ClientMessage.new("map_over", "testing", "player-ab12"),
	]
	for i in mine.size():
		check("message", mine[i].to_json() == messages[i], mine[i].to_json())


func test_seeded_random_matches_mono() -> void:
	for line in FileAccess.get_file_as_string("res://tests/golden/unity_json.tsv").split("\n", false):
		var c := line.split("\t")
		if c[0] != "R":
			continue
		var r := SeededRandom.new(int(c[1]))
		var same := true
		for i in 60:
			same = same and r.next() == int(c[2 + i])
		check("next, seed " + c[1], same)
		check("next_max", r.next_max(100) == int(c[62]))
		check("next_range", r.next_range(-5, 1000) == int(c[63]))
		near("next_float", r.next_float(-1, 1), float(c[64]), 1e-6)


func test_server_messages_parse() -> void:
	var m := ServerMessage.parse('{"type":"welcome","roomId":null,"timestamp":1722400000000,"payload":{"playerId":"a","otherId":"b","spawnPosition":{"x":1,"y":2,"z":3},"path":[{"side":1,"count":2}],"startSpeed":4.0}}')
	var w := WelcomePayload.from_dict(m.payload)
	check("welcome", w.player_id == "a" and w.other_id == "b" and w.path.size() == 1 and w.path[0].count == 2 and w.start_speed == 4.0)
	check("timestamp", m.timestamp == 1722400000000)
	check("not JSON", ServerMessage.parse("[1]") == null)
	var u := UpdatePayload.from_dict(JSON.parse_string('{"players":[{"sessionId":"s","playerId":"p","position":{"x":1.5,"y":0,"z":2}}],"speed":4.5}'))
	check("update", u.players[0].position == Vector3(1.5, 0, 2) and u.speed == 4.5)


# ── Saves ──

func test_save_file_round_trip() -> void:
	var original := FileAccess.get_file_as_string("res://tests/golden/unity_savefile.json").replace("\r\n", "\n")
	await game(original)
	check("last score", PointsManager.instance.last_score == 105, PointsManager.instance.last_score)
	check("high score", PointsManager.instance.high_score == 105)
	check("previous path", PathSpawner.instance.previous_path.size() == 48, PathSpawner.instance.previous_path.size())
	var player: Dictionary = JSON.parse_string(JSON.parse_string(original).entries[0].jsonData)
	var y := Player.instance.unity_position.y
	Player.instance.unity_position = Vector3(player.posx, y, player.posz)
	Player.instance.set_speed(player.speed)
	PointsManager.instance.score = 105
	PathSpawner.instance.current_path = PathSpawner.instance.previous_path
	SaveManager.instance.save_data()
	var written := FileAccess.get_file_as_string(SaveManager.path)
	# Unity prints some doubles one unit off in the 17th digit (…873 for …872); both read back as the same number
	var number := RegEx.create_from_string("-?\\d+\\.\\d+")
	check("same text as Unity's file", number.sub(written, "#", true) == number.sub(original, "#", true), written.left(400))
	var a := number.search_all(written)
	var b := number.search_all(original)
	for i in b.size():
		check("same number", a[i].get_string().to_float() == b[i].get_string().to_float(), [a[i].get_string(), b[i].get_string()])


func test_save_encryption() -> void:
	var text := "{\"a\": \"é and some more text\"}"
	var code := SaveManager.encrypt(text)
	check("encrypted", not code.contains("more") and SaveManager.encrypt(text) != code)
	check("decrypts", SaveManager.decrypt(code) == text, SaveManager.decrypt(code))


# ── Pool ──

func test_object_pooler() -> void:
	await game()
	var pool := ObjectPooler.instance
	check("sizes", pool.pools[0].size() == 200 and pool.pools[1].size() == 10)
	var first: Node3D = pool.pools[0][0]
	check("inactive in the pool", not first.visible)
	check("first in, first out", pool.get_object(0) == first and first.visible)
	pool.return_object(first, 1)  # 1-based here, 0-based above
	check("returned to the end", pool.pools[0].back() == first and not first.visible)
	for i in 200:
		pool.get_object(0)
	check("dry", pool.pools[0].is_empty())
	var extra := pool.get_object(0)
	check("an object made on demand is queued while in use", pool.pools[0].size() == 1 and extra.visible)
	check("so the next caller gets the same one", pool.get_object(0) == extra)


# ── Path ──

func test_path_placement_and_mirroring() -> void:
	await game()
	Player.instance.auto_turn = true  # stay on the path
	await seconds(1.2)
	var path := some_path(200)
	var start := Unity.flip(PathSpawner.instance.start_tile.global_position)
	welcome(path)
	check("the first tile is laid at once", PathSpawner.instance.spawned_tiles.size() == 1)
	SceneManager.instance.game()
	var last_side := 0
	for i in 600:
		await get_tree().process_frame
		if Player.instance.side != last_side:  # the opponent takes the same turns
			last_side = Player.instance.side
			ConnectionManager.instance.pending_turns.append(InputPayload.new(0 if last_side == -1 else 1, 0, Player.instance.unity_position))
	check("playing", SceneManager.game_state == 1)
	# expected positions, computed from the path alone
	var step := 1.25 / 1.41
	var want: Array[Vector3] = []
	var p := start
	for i in 10:
		p.z += 1.25
		want.append(p)
	for s in path:
		for i in s.count:
			p += Vector3(step if s.side == 0 else -step, 0, step)
			want.append(p)
	var own := PathSpawner.instance.spawned_tiles
	var mirror := PathSpawner.instance.spawned_mirror_tiles
	check("enough tiles", own.size() > 35 and mirror.size() > 35, "%d %d" % [own.size(), mirror.size()])
	var off := 0.0
	for list: Array[Node3D] in [own, mirror]:
		for i in range(list.size() - 3, list.size()):  # older ones have fallen
			var q := Unity.flip(list[i].global_position)
			var w := want[i] if list == own else Vector3(2 * start.x - want[i].x, -1.0, want[i].z)
			off = maxf(off, q.distance_to(w))
	check("positions", off < 1e-3, off)
	check("rotated 45 degrees", absf(own.back().quaternion.angle_to(Unity.yaw(-45))) < 1e-3)
	check("the path walked is recorded for the save", PathSpawner.instance.current_path[0].count == 10 and PathSpawner.instance.current_path[1].side == path[0].side)


func test_spawner_timing_and_map_over() -> void:
	await game()
	Player.instance.auto_turn = true  # stay on the path
	await seconds(1.2)
	welcome(some_path(60))
	var frames := 0
	SceneManager.instance.game()
	while SceneManager.game_state == 0 and frames < 100:
		await get_tree().process_frame
		frames += 1
	check("0.25 s from match to play", frames >= 12 and frames <= 15, frames)
	var spawner := PathSpawner.instance
	var last := spawner.spawned_tiles.size()
	var most := 0
	var gap := 0.0
	for i in 300:
		await get_tree().process_frame
		var n := spawner.spawned_tiles.size()
		most = maxi(most, n - last)
		last = n
		if i > 100:
			gap = maxf(gap, Player.instance.global_position.distance_to(spawner.spawned_tiles[-1].global_position))
	check("at most one tile per frame", most == 1, most)
	check("a tile appears within 1.3 tiles", gap > 1.5 and gap < 1.3 * 1.25 + 1.25, gap)
	Player.instance.set_speed(12)
	ConnectionManager.instance.remote_players[0].set_speed(12)
	while spawner.path_left() > 50 and frames < 2000:
		await get_tree().process_frame
		frames += 1
	check("not asked above 50", not spawner._sent)
	await seconds(0.1)
	check("asks at 50 or fewer", spawner._sent)
	var left := spawner.path_left()
	spawner.update_path(some_path(20))
	check("extended, and will ask again", spawner.path_left() == left + 20 and not spawner._sent, spawner.path_left())


func test_path_running_out() -> void:
	await game()
	await seconds(1.2)
	welcome(some_path(3), 10.0)
	SceneManager.instance.game()
	await seconds(4)
	check("the player falls and nobody ends the match", SceneManager.game_state == 1 and Player.instance.unity_position.y < -1.0, Player.instance.unity_position)


# ── Players ──

func test_opponent_turns() -> void:
	await game()
	welcome(some_path(10))
	var remote := ConnectionManager.instance.remote_players[0]
	near("one unit below", remote.unity_position.y, Player.instance.unity_position.y - 1.0)
	near("one unit ahead", remote.unity_position.z, Player.instance.unity_position.z + 1.0)
	for c: Array in [[0, 1], [1, -1], [-1, -1]]:  # -1 only comes from Player.turn() in the Unity build
		remote.handle_turn(InputPayload.new(c[0], 0, Vector3(2, 0, 5)))
		check("wire side %d" % c[0], remote.side == c[1] and remote.unity_position.x == -2.0 and remote.unity_position.z == 5.0)
	SceneManager.game_state = 1
	Player.instance.change_dir(1)
	Player.instance.turn()
	check("manual turn flips", Player.instance.side == -1)


func test_points() -> void:
	await game()
	PointsManager.instance.high_score = 2
	var seen: Array[int] = []
	PointsManager.instance.score_added.connect(seen.append)
	for i in 3:
		PointsManager.instance.add_score(1)
	check("scores", seen == [1, 2, 3] and PointsManager.instance.high_score == 3)
	PointsManager.instance.add_coin()
	PointsManager.instance.remove_coins(1)
	check("coins", PointsManager.instance.all_coins == 0)


# ── Input ──

const KEYS := {"d": KEY_D, "a": KEY_A, "w": KEY_W, "rightArrow": KEY_RIGHT, "leftArrow": KEY_LEFT, "upArrow": KEY_UP,
	"escape": KEY_ESCAPE, "capsLock": KEY_CAPSLOCK, "slash": KEY_SLASH, "period": KEY_PERIOD, "comma": KEY_COMMA}


## What the on-screen menu buttons send; missing in controls.inputactions
const ADDED_KEYS := {"space": [KEY_SPACE], "shop": [KEY_S], "leaderboard": [KEY_L]}


func test_bindings_match_inputactions() -> void:
	var file := ProjectSettings.globalize_path("res://").path_join("../Assets/Scripts/Player/controls.inputactions")
	if not FileAccess.file_exists(file):
		print("  skipped: Unity project not next to the Godot project")
		return
	var want := {}
	for map: Dictionary in JSON.parse_string(FileAccess.get_file_as_string(file)).maps:
		for b: Dictionary in map.bindings:
			if b.isComposite or b.path == "":
				continue
			check("keyboard, no modifiers: " + b.path, str(b.path).begins_with("<Keyboard>/") and b.interactions == "" and b.processors == "")
			var keys: Array = want.get_or_add(b.action, [])
			keys.append(KEYS.get(str(b.path).trim_prefix("<Keyboard>/"), -1))
	check("same actions", want.size() == InputManager.BINDINGS.size(), want.keys())
	for action: String in want:
		var a: Array = want[action].duplicate()
		var b: Array = InputManager.BINDINGS.get(action, []).duplicate()
		a.append_array(ADDED_KEYS.get(action, []))
		a.sort()
		b.sort()
		check(action, a == b, "%s %s" % [a, b])


func test_keys() -> void:
	await game()
	press(KEY_PERIOD)
	check("shop", SceneManager.game_state == 2)
	press(KEY_COMMA)
	check("no leaderboard from the shop", SceneManager.game_state == 2)
	press(KEY_ESCAPE)
	check("closed", SceneManager.game_state == 0)
	press(KEY_COMMA)
	check("leaderboard", SceneManager.game_state == 3)
	press(KEY_ESCAPE)
	press(KEY_S)
	check("S opens the shop", SceneManager.game_state == 2)
	press(KEY_ESCAPE)
	press(KEY_L)
	check("L opens the leaderboard", SceneManager.game_state == 3)
	press(KEY_ESCAPE)
	press(KEY_SPACE)
	check("no search without signing in", not MatchMaking.instance.is_searching)
	SceneManager.game_state = 1
	Player.instance.change_dir(0)
	press(KEY_W)
	check("W turns", Player.instance.side == 1)
	press(KEY_UP)
	check("Up turns", Player.instance.side == -1)
	press(KEY_SPACE)
	check("space does nothing in a match", Player.instance.side == -1)


# ── With the real UI and camera ──

func test_match_found_early() -> void:
	for key: Key in [KEY_NONE, KEY_S, KEY_L]:
		await game()
		press(key)
		welcome(some_path(50))
		SceneManager.instance.game()
		check("not in the first second", SceneManager.game_state != 1)
		await seconds(1.5)
		check("starts afterwards, from any screen", SceneManager.game_state == 1, SceneManager.game_state)


func test_with_ui_and_camera() -> void:
	await game()
	root.free()
	var stage := Node3D.new()
	add_child(stage)
	var ui: GameUI = load("res://ui/canvas.tscn").instantiate()
	stage.add_child(ui)
	var rig: CameraRig = load("res://rendering/camera_rig.tscn").instantiate()
	stage.add_child(rig)
	root = load("res://game/game_root.tscn").instantiate()
	root.ui = ui
	root.camera_rig = rig
	DirAccess.remove_absolute(SaveManager.path)
	stage.add_child(root)
	await seconds(1.2)
	check("menu texts", ui.high_score_text.text == "0000" and ui.coins_text.text == "00", ui.high_score_text.text)
	ui.username_input.activate()
	for k: Key in [KEY_PERIOD, KEY_COMMA, KEY_CAPSLOCK, KEY_ESCAPE]:
		press(k)
	check("typing in a field is not game input", SceneManager.game_state == 0 and not MatchMaking.instance.is_searching)
	ui.username_input.deactivate()
	press(KEY_PERIOD)
	await seconds(0.1)
	check("shop opens", ui.shop_menu_obj.visible and not ui.main_menu_obj.visible)
	check("shop is registered for saving", SaveManager.instance.objects_to_save.any(func(o: Node) -> bool: return o is ShopManager))
	press(KEY_ESCAPE)
	check("shop closes", not ui.shop_menu_obj.visible and ui.main_menu_obj.visible)
	check("back to the menu camera", rig.get_priority(SceneManager.VIEW_MAIN_MENU) > maxi(rig.get_priority(SceneManager.VIEW_GAME), rig.get_priority(SceneManager.VIEW_SHOP)))
	var cam_start := rig.game_view.global_position
	var player_start := Player.instance.global_position
	check("the player steers", not Player.instance.auto_turn)
	Player.instance.auto_turn = true
	welcome(some_path(50))
	SceneManager.instance.game()
	await seconds(4)
	check("score shown", PointsManager.instance.score > 5 and ui.score_text.text == "%03d" % PointsManager.instance.score, ui.score_text.text)
	check("score counter shown instead of the menu", ui.other_ui_obj.visible and not ui.main_menu_obj.visible)
	check("the game camera keeps its offset", (rig.game_view.global_position - cam_start).distance_to(Player.instance.global_position - player_start) < 0.12,
		[rig.game_view.global_position - cam_start, Player.instance.global_position - player_start])
	SaveManager.instance.save_data()
	var entries: Array = JSON.parse_string(FileAccess.get_file_as_string(SaveManager.path)).entries
	var shop: Dictionary = entries.back()
	check("shop entry in the save", shop.id == "Shop Colors" and str(shop.type).begins_with("ShopData") and str(shop.jsonData).begins_with('{"shopItems":[{"itemPrice":'), str(shop.jsonData).left(80))
	stage.free()
	root = null


# ── Unused parts of the original ──

class Effect extends Resource:
	var log: Array[String] = []
	func apply_effect(_o: Variant) -> void:
		log.append("apply")
	func remove_effect(_o: Variant) -> void:
		log.append("remove")


func test_power_ups_and_stats() -> void:
	await game()
	var m := PowerUpManager.new()
	root.add_child(m)
	var effect := Effect.new()
	var p := PowerUp.new()
	p.duration = 0.2
	p.effects = [effect]
	m.activate_power_up(p)
	m.activate_power_up(PowerUp.new())
	check("one at a time", m.active_power_up == p)
	await seconds(0.3)
	check("expires", m.active_power_up == null and effect.log == ["apply", "remove"], effect.log)
	var s := Stats.new()
	s.default_stats = [StatValue.make(Stats.StatTypes.SPEED, 5)]
	var up := StatValue.make(Stats.StatTypes.SPEED, 2)
	s.unlock_upgrade(up)
	s.unlock_upgrade(up)
	check("stats", s.get_stat(Stats.StatTypes.SPEED) == 7)
