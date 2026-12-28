extends Node
## A real game client driven by a script, for the multiplayer tests in tests/run_tests.py. It loads main.tscn
## (game_root.tscn while that does not exist) as the current scene, lives beside it (so it survives the scene reload after a match) and prints one JSON object
## per event, prefixed with "@@ ".
##   godot --headless --path Godot res://tests/net/client.tscn -- --server=127.0.0.1:8090 --save=NAME --script="register u p;search;..."
##
## Commands: register|login U P, logout, search, cancel, timeout S, token T, refresh, drop (the connection), close (as the window's button does), wait S, waitfile PATH, waitstate N S,
## waitover S, waitmenu S, waitz Z S, autoturn on|off, tap (turn by Player.turn() at each corner), trimpath N,
## track S (sample interval), mark TEXT, quit; in main.tscn also: click username|password|NODE, type TEXT; with a window: size W H, color N, key NAME, shot PATH


class Driver extends Node:
	var commands: PackedStringArray = []
	var track_interval := 0.0
	var next_sample := 0.0
	var tapping := false
	var remote_side := 99
	var own_side := 99
	var was_over := false
	var last_state := 0
	var updates := 0
	var connected_to: Node

	func log_event(event: String, data := {}) -> void:
		data["ev"] = event
		data["t"] = Time.get_unix_time_from_system()
		print("@@ " + JSON.stringify(data, "", false, true))

	func _ready() -> void:
		process_priority = 3000
		log_event("start")
		while connected_to == null:
			await get_tree().process_frame
		run()

	func hook() -> void:
		var c := ConnectionManager.instance
		if c == null or c == connected_to:
			return
		connected_to = c
		c.message_received.connect(_message)
		Auth.instance.authenticated.connect(func(_t: String, _r: String, u: String) -> void: log_event("auth", {ok = true, user = u}))
		Auth.instance.auth_failed.connect(func(m: String) -> void: log_event("auth", {ok = false, error = m}))
		log_event("loaded", {authenticated = Auth.instance.is_authenticated, last_score = PointsManager.instance.last_score, high_score = PointsManager.instance.high_score})

	func _message(m: ServerMessage) -> void:
		match m.type:
			"update":
				updates += 1
				var players := []
				for p: Dictionary in m.payload.get("players", []):
					players.append([p.get("playerId"), p.get("position")])
				log_event("update", {speed = m.payload.speed, ts = m.timestamp, room = m.room_id, players = players if updates % 20 == 0 else []})
			"welcome":
				var path := ""
				for s in PathInfo.list_from(m.payload.path):
					path += "%d%d" % [s.side, s.count]
				log_event("welcome", {me = m.payload.playerId, other = m.payload.otherId, room = m.room_id, segments = path.length() / 2, path = path.sha256_text(), speed = m.payload.startSpeed})
			"map_update":
				var path := ""
				for s in PathInfo.list_from(m.payload.extension):
					path += "%d%d" % [s.side, s.count]
				log_event("map_update", {segments = path.length() / 2, path = path.sha256_text(), left = PathSpawner.instance.path_left()})
			_:
				log_event(m.type, {payload = m.payload})

	func _process(_delta: float) -> void:
		hook()
		var p := Player.instance
		if p == null or GameManager.instance == null:
			return
		if SceneManager.game_state != last_state:
			last_state = SceneManager.game_state
			log_event("state", {state = last_state})
		if GameManager.instance.is_game_over != was_over:
			was_over = not was_over
			log_event("over", {over = was_over, y = p.unity_position.y, score = PointsManager.instance.score})
		if p.side != own_side:
			own_side = p.side
			log_event("side", {side = own_side, x = p.unity_position.x, z = p.unity_position.z})
		var remotes := ConnectionManager.instance.remote_players
		if not remotes.is_empty() and remotes[0].side != remote_side:
			remote_side = remotes[0].side
			log_event("remote_side", {side = remote_side, x = remotes[0].unity_position.x, z = remotes[0].unity_position.z})
		if tapping and last_state == 1 and not was_over:
			_tap(p)
		if track_interval > 0.0 and last_state == 1 and Time.get_ticks_msec() * 0.001 >= next_sample:
			next_sample = Time.get_ticks_msec() * 0.001 + track_interval
			var a := p.unity_position
			var d := {x = a.x, y = a.y, z = a.z, side = p.side, speed = p.get_speed(), score = PointsManager.instance.score, left = PathSpawner.instance.path_left(), tiles = PathSpawner.instance.spawned_tiles.size()}
			if not remotes.is_empty():
				var b := remotes[0].unity_position
				d.merge({rx = b.x, ry = b.y, rz = b.z, rside = remotes[0].side})
			log_event("track", d)

	## taps where auto turn would turn
	func _tap(p: Player) -> void:
		var physics := UnityRuntime.instance.physics
		var a := p.unity_position
		var right := physics.raycast_down(a + Vector3(1.5, 1, 1.5), 2.0, p.tile_layer)
		var left := physics.raycast_down(a + Vector3(-1.5, 1, 1.5), 2.0, p.tile_layer)
		if (right and p.side != 1) or (left and not right and p.side != -1):
			p.turn()

	func until(condition: Callable, seconds: float) -> bool:
		var end := Time.get_ticks_msec() + int(seconds * 1000)
		while not condition.call():
			if Time.get_ticks_msec() > end:
				log_event("timeout")
				return false
			await get_tree().process_frame
		return true

	func _click(at: Vector2) -> void:
		var move := InputEventMouseMotion.new()
		move.position = at
		move.global_position = at
		get_viewport().push_input(move, true)
		for pressed: bool in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.position = at
			e.global_position = at
			e.pressed = pressed
			get_viewport().push_input(e, true)

	func _color_manager(node: Node) -> GameColorManager:
		if node is GameColorManager:
			return node
		for child in node.get_children():
			var found := _color_manager(child)
			if found != null:
				return found
		return null

	func run() -> void:
		for line in commands:
			var a := line.strip_edges().split(" ", false)
			if a.is_empty():
				continue
			log_event("cmd", {cmd = a[0]})
			match a[0]:
				"register":
					await Auth.instance.register(a[1], a[2])
				"login":
					await Auth.instance.login(a[1], a[2])
				"logout":
					await Auth.instance.logout()
				"search":
					MatchMaking.instance.start_search()
				"cancel":
					MatchMaking.instance.cancel_search()
				"timeout":
					MatchMaking.instance.timeout = float(a[1])
				"refresh":
					var old := Auth.instance.token
					await Auth.instance.refresh()
					log_event("refreshed", {kept = Auth.instance.is_authenticated, changed = Auth.instance.token != old})
				"close":  # the window's close button
					log_event("end")
					get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
					return
				"drop":  # as when the network or the server goes away
					ConnectionManager.instance._ws.close(1000)
				"token":
					Auth.instance.token = a[1]
				"wait":
					var end := Time.get_ticks_msec() + int(float(a[1]) * 1000)
					await until(func() -> bool: return Time.get_ticks_msec() >= end, 1e6)
				"waitfile":
					await until(func() -> bool: return FileAccess.file_exists(a[1]), 100)
				"waitstate":
					await until(func() -> bool: return SceneManager.game_state == int(a[1]), float(a[2]))
				"waitover":
					await until(func() -> bool: return GameManager.instance != null and GameManager.instance.is_game_over, float(a[1]))
				"waitmenu":
					await until(func() -> bool: return SceneManager.game_state == 0 and GameManager.instance != null and not GameManager.instance.is_game_over and Player.instance != null, float(a[1]))
				"waitz":
					await until(func() -> bool: return Player.instance.unity_position.z >= float(a[1]), float(a[2]))
				"autoturn":
					Player.instance.auto_turn = a[1] == "on"
				"tap":
					Player.instance.auto_turn = false
					tapping = true
				"trimpath":
					var s := PathSpawner.instance
					s.path = s.path.slice(0, int(a[1]))
					s.mirrored_path = s.mirrored_path.slice(0, int(a[1]))
				"track":
					track_interval = float(a[1])
				"size":
					get_window().size = Vector2i(int(a[1]), int(a[2]))
				"color":
					_color_manager(get_tree().current_scene).set_color(int(a[1]))
				"key":
					for pressed: bool in [true, false]:
						var e := InputEventKey.new()
						e.keycode = OS.find_keycode_from_string(a[1])
						e.physical_keycode = e.keycode
						e.pressed = pressed
						Input.parse_input_event(e)
				"click":
					var ui: GameUI = get_tree().current_scene.get_node("Canvas")
					var target: UguiRect = ui.get_node({username = "Auth/Username", password = "Auth/Password"}.get(a[1], " ".join(a.slice(1))))
					_click(target.screen_xform() * (target.rect_size * 0.5))
				"type":
					for ch in a[1]:
						for pressed: bool in [true, false]:
							var e := InputEventKey.new()
							e.keycode = OS.find_keycode_from_string(ch.to_upper())
							e.unicode = ch.unicode_at(0)
							e.pressed = pressed
							get_viewport().push_input(e, true)
				"shot":
					await RenderingServer.frame_post_draw
					ViewportCapture.grab(get_viewport()).save_png(a[1])
				"mark":
					log_event("mark", {text = a[1], searching = MatchMaking.instance.is_searching, connected = ConnectionManager.instance.is_connected_to_server, state = SceneManager.game_state, authenticated = Auth.instance.is_authenticated, auth_panel = Auth.instance.auth_ui.visible, menu = GameManager.instance.ui.main_menu_obj.visible, score_ui = GameManager.instance.ui.other_ui_obj.visible})
				"quit":
					break
				_:
					log_event("bad command")
		log_event("end")
		get_tree().quit()


func _ready() -> void:
	var driver := Driver.new()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--save="):
			SaveManager.path = "user://%s.json" % arg.trim_prefix("--save=")
		elif arg.begins_with("--script="):
			driver.commands = arg.trim_prefix("--script=").split(";", false)
	get_tree().root.add_child.call_deferred(driver)
	var main := "res://main.tscn"
	get_tree().change_scene_to_file.call_deferred(main if ResourceLoader.exists(main) else "res://game/game_root.tscn")
