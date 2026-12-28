extends Node
## UI checks. godot --headless --path Godot res://ui/tests/test_ui.tscn   (exit code = number of failures)

const SIZES := [Vector2i(540, 960), Vector2i(1280, 720)]
var vp: SubViewport
var ui: GameUI
var checks := 0
var failures := 0

class Coins:
	var all_coins := 250
	func remove_coins(n: int) -> void:
		all_coins -= n

class Saves:
	var saved := 0
	var data: Variant = null
	func register_object(_o: Object) -> void:
		pass
	func load_data_for_object(o: Object) -> void:
		if data != null:
			o.load_data(data)
	func save_data() -> void:
		saved += 1

class Rows:
	extends LeaderboardService
	func is_ready() -> bool:
		return true
	func get_scores(_id: String, _o: int, limit: int) -> Dictionary:
		var rows := []
		for i in 5:
			rows.append({player_name = "SampleName#%d" % (1000 + i), rank = i, score = 250.0 - 10.0 * i})
		return {ok = true, error = "", results = rows, total = 5, limit = limit}


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", what)


func near(a: float, b: float, tol: float, what: String) -> void:
	check(absf(a - b) <= tol, "%s: %f, expected %f" % [what, a, b])


func frames(n := 2) -> void:
	for i in n:
		await get_tree().process_frame


func wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func fresh(s: Vector2i) -> void:
	if ui:
		ui.free()
	vp.size = s
	ui = load("res://ui/canvas.tscn").instantiate()
	vp.add_child(ui)
	await frames()


func _ready() -> void:
	vp = SubViewport.new()
	add_child(vp)
	# `-- dumps0`, `-- dumps1`, `-- rest` run one part each, so that the parts can run at the same time
	var parts := OS.get_cmdline_user_args()
	for i in SIZES.size():
		if parts.is_empty() or parts.has("dumps%d" % i):
			await _test_dumps(SIZES[i])
	if parts.is_empty() or parts.has("rest"):
		await _test_rect_maths()
		await _test_transition()
		await _test_menu_opening()
		await _test_buttons()
		await _test_input_fields()
		await _test_shop()
		await _test_leaderboard()
		_test_curves()
		_test_names()
	print("%d checks, %d failures" % [checks, failures])
	get_tree().quit(mini(failures, 100))


## Every UI object in the Unity player's state dumps: pivot position, size, scale, fitted font size.
func _test_dumps(size: Vector2i) -> void:
	var ref: Dictionary = (load("res://ui/tests/unity_rects.json") as JSON).data
	var n := 0
	var worst := 0.0
	for s: Vector2i in [size]:
		for state: String in ["menu_auth", "menu_loggedin", "shop", "leaderboard"]:
			await fresh(s)
			ui.auth_ui.visible = state == "menu_auth"
			ui.main_menu_obj.visible = state.begins_with("menu")
			ui.shop_menu_obj.visible = state == "shop"
			ui.leaderboard_obj.visible = state == "leaderboard"
			var expected: Dictionary = ref["%dx%d" % [s.x, s.y]][state]
			if state == "leaderboard" and expected.keys().any(func(k: String) -> bool: return k.contains("Leaderboard Item")):
				(ui.leaderboard_obj.get_node("_LeaderboardManager") as LeaderboardManager).service = Rows.new()
			await wait(2.2 if state.begins_with("menu") else 0.1)
			for path: String in expected:
				if path in ["Canvas", "Shop UI", "Leaderboard UI"]:
					continue
				var found := _find(path)
				var tag := "%s %s %s" % [s, state, path]
				if path == "Canvas/Transition":
					continue  # checked in _test_transition
				check(found.size() == expected[path].size(), "%s: %d objects, expected %d" % [tag, found.size(), expected[path].size()])
				# The dump lists clones in arbitrary order (the captures confirm red tile / rank 0 first).
				expected[path].sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
					return a.r[1] > b.r[1] + 0.1 or (absf(a.r[1] - b.r[1]) <= 0.1 and a.r[0] < b.r[0]))
				for i in mini(found.size(), expected[path].size()):
					var r := found[i]
					var e: Array = expected[path][i].r
					var x := r.screen_xform()
					var p := x * r.pivot_offset_px()
					n += 1
					for v: Array in [[p.x, e[0], 0.02], [s.y - p.y, e[1], 0.02], [r.rect_size.x, e[2], 0.02], [r.rect_size.y, e[3], 0.02]]:
						worst = maxf(worst, absf(v[0] - v[1]))
						near(v[0], v[1], v[2], tag)
					near(x.x.length(), e[4], 0.001, tag + " scale")
					if r is TmpText and expected[path][i].get("fs") != null:
						r.build()
						near(r.fitted_size, expected[path][i].fs, 0.001, tag + " font size")
	print("dump comparison: %d objects, worst deviation %.4f" % [n, worst])


func _find(path: String) -> Array[UguiRect]:
	var parts := path.split("/")
	var level: Array[Node] = [ui if parts[0] == "Canvas" else ui.get_node(parts[0])]
	for i in range(1, parts.size()):
		var next: Array[Node] = []
		for p in level:
			for c in p.get_children():
				if c is UguiRect and (not c.scene_file_path.is_empty() if parts[i].ends_with("(Clone)") else c.name == parts[i]):
					next.append(c)
		level = next
	var out: Array[UguiRect] = []
	for l in level:
		out.append(l)
	return out


## All controls, inactive ones included, against world corners computed with Unity's transform chain.
func _test_rect_maths() -> void:
	for s: Vector2i in SIZES:
		await fresh(s)
		for screen: UguiRect in [ui.end_screen_obj, ui.pause_menu_obj, ui.other_ui_obj, ui.transition]:
			screen.visible = true
		await wait(1.8)
		var count := 0
		for c: UguiCanvas in [ui, ui.shop_menu_obj, ui.leaderboard_obj]:
			c.solve_now()
			var size := Vector2(s) * 1080.0 / s.y
			near(c.canvas_size.x, size.x, 0.001, "canvas width")
			near(c.canvas_size.y, 1080.0, 0.001, "canvas height")
			var k := s.y / 1080.0
			# Canvas pivot is the screen centre.
			var m := Transform3D(Basis.from_scale(Vector3(k, k, k)), Vector3(s.x / 2.0, s.y / 2.0, 0))
			for r in c.get_children():
				if r is UguiRect:
					count += _corners(r, m, size, Vector2(0.5, 0.5), s)
		print("rect maths %s: %d controls" % [s, count])


func _corners(r: UguiRect, parent: Transform3D, ps: Vector2, pp: Vector2, s: Vector2i) -> int:
	var size := ps * (r.anchor_max_u - r.anchor_min_u) + r.size_delta
	var anchor := ps * (r.anchor_min_u.lerp(r.anchor_max_u, 0.0) + (r.anchor_max_u - r.anchor_min_u) * r.pivot) - ps * pp
	var local := Transform3D(Basis(r.local_rotation) * Basis.from_scale(r.local_scale), Vector3(anchor.x + r.anchored_position.x, anchor.y + r.anchored_position.y, 0))
	var m := parent * local
	var x := r.screen_xform()
	var ok := true
	for u: Vector2 in [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]:
		var lp := size * (u - r.pivot)
		var w := m * Vector3(lp.x, lp.y, 0)
		var got := x * Vector2(u.x * r.rect_size.x, (1.0 - u.y) * r.rect_size.y)
		if got.distance_to(Vector2(w.x, s.y - w.y)) > 0.01:
			ok = false
	check(ok and r.rect_size.distance_to(size) < 0.001, "%s %s corners" % [s, r.get_path()])
	var n := 1
	for c in r.get_children():
		if c is UguiRect:
			n += _corners(c, m, size, r.pivot, s)
	return n


func _test_transition() -> void:
	await fresh(SIZES[0])
	near(ui.transition.offset_max.x, 722.82, 0.01, "transition offsetMax.x")
	ui.play_open_transition()
	ui.set_process(false)
	near(ui.transition.offset_max.y, 620, 0.01, "open start")
	near(ui.transition.offset_min.y, -620, 0.01, "open offsetMin")
	ui._process(0.5)
	near(ui.transition.offset_max.y, 620.0 - 2240.0 * 0.75, 0.01, "open at 0.5 s")
	ui._process(0.6)
	near(ui.transition.offset_max.y, -1620, 0.01, "open end")
	near(ui.transition.rect_size.x, 607.5 + 1444.82, 0.02, "transition width")
	ui.play_close_transition()
	near(ui.transition.offset_max.y, 620, 0.01, "close offsetMax")
	ui._process(0.25)
	near(ui.transition.offset_min.y, 1620.0 - 2240.0 * 0.4375, 0.01, "close at 0.25 s")
	ui._process(1.0)
	near(ui.transition.offset_min.y, -620, 0.01, "close end")


func _test_menu_opening() -> void:
	await fresh(SIZES[0])
	ui.main_menu_obj.visible = false
	ui.main_menu_obj.visible = true
	var m := ui.main_menu_obj.component(MenuOpener) as MenuOpener
	m.set_process(false)
	var header := ui.get_node("Main Menu UI/Header") as UguiRect
	var tap := ui.get_node("Main Menu UI/Tap to Start") as UguiRect
	# Start from the freshly enabled state.
	m._tweens.clear()
	m._on_enable()
	near(header.local_scale.x, 0, 1e-6, "header starts at 0")
	m._process(0.1)
	near(header.local_scale.x, 7.5625 * 0.01, 1e-4, "OutBounce at 0.1")
	near(tap.local_scale.x, 0, 1e-6, "second object waits")
	m._process(0.1)
	m._process(0.3)
	near(tap.local_scale.x, UiTween.out_bounce(0.3), 1e-4, "second object starts after waitTime")
	for i in 30:
		m._process(0.1)
	near(header.local_scale.x, 1, 1e-6, "header end")
	near((ui.get_node("Main Menu UI/SETTING") as UguiRect).local_scale.x, 1, 1e-6, "last object end")
	# End Screen has a null first entry: Unity throws before touching any scale.
	ui.end_screen_obj.visible = true
	await frames(3)
	near((ui.get_node("End Screen/Counter") as UguiRect).local_scale.x, 1.48126, 1e-4, "End Screen is not animated")


func _mouse(p: Vector2, pressed: Variant = null) -> void:
	var e: InputEventMouse
	if pressed == null:
		e = InputEventMouseMotion.new()
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
	e.position = p
	e.global_position = p
	vp.push_input(e, true)


func _click(p: Vector2) -> void:
	_mouse(p)
	_mouse(p, true)
	_mouse(p, false)


func _center(r: UguiRect) -> Vector2:
	return r.screen_xform() * (r.rect_size * 0.5)


func _key(code: Key, unicode := 0, ctrl := false, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.unicode = unicode
		e.ctrl_pressed = ctrl
		e.shift_pressed = shift
		e.pressed = down
		vp.push_input(e, true)


func _type(s: String) -> void:
	for c in s:
		_key(OS.find_keycode_from_string(c.to_upper()), c.unicode_at(0))


var _keys_seen := []
var _signals := []


func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed:
		_keys_seen.append(e.keycode)


func _test_buttons() -> void:
	await fresh(SIZES[0])
	await wait(2.2)
	for s: String in ["shop_pressed", "leaderboard_pressed", "settings_pressed", "login_pressed", "register_pressed", "turn_pressed"]:
		ui.connect(s, func() -> void: _signals.append(s))
	var shop := ui.get_node("Main Menu UI/SHOP") as UguiRect
	for path: String in ["Main Menu UI/SHOP", "Main Menu UI/LEADERBOARD", "Main Menu UI/SETTING", "Auth/Login", "Auth/Register"]:
		_click(_center(ui.get_node(path)))
	check(_signals == ["shop_pressed", "leaderboard_pressed", "settings_pressed", "login_pressed", "register_pressed"], "button signals %s" % [_signals])
	await frames(1)
	check(_keys_seen == [KEY_S, KEY_L], "on-screen keys (settings sends none) %s" % [_keys_seen])
	var punch := shop.component(PunchButton) as PunchButton
	punch.set_process(false)
	punch.on_click()
	near(shop.local_scale.x, 1, 1e-6, "punch start")
	punch._process(0.1 / 3.0)
	near(shop.local_scale.x, 1.15, 1e-4, "punch peak at 1/30 s")
	punch._process(0.1 / 3.0)
	near(shop.local_scale.x, 1.0 + 0.15 * 0.25, 1e-4, "punch falling")
	punch._process(0.1)
	near(shop.local_scale.x, 1, 1e-6, "punch end")
	# Tint: highlighted, pressed, released outside (no click), selected.
	var login := ui.get_node("Auth/Login") as UguiImage
	UguiEventSystem.instance.set_selected(null)
	_mouse(Vector2(5, 5))
	await wait(0.15)
	near(login.renderer_color.r, 1.0, 1e-4, "normal tint")
	_mouse(_center(login))
	await wait(0.15)
	near(login.renderer_color.r, 0.9607843, 1e-4, "highlighted tint")
	_mouse(_center(login), true)
	await wait(0.15)
	near(login.renderer_color.r, 0.78431374, 1e-4, "pressed tint")
	_signals.clear()
	_mouse(Vector2(5, 5))
	_mouse(Vector2(5, 5), false)
	check(_signals.is_empty(), "release outside does not click")
	await wait(0.15)
	near(login.renderer_color.r, 0.9607843, 1e-4, "selected tint")
	_click(Vector2(5, 5))
	check(UguiEventSystem.instance.selected == null, "background click deselects")
	# The auth panel covers what is behind it, and the tap area sends W once the game runs.
	ui.auth_ui.visible = false
	for size: Vector2i in SIZES:
		vp.size = size
		await frames(3)
		for c: Array in [["Tap to Start", [KEY_SPACE]], ["SHOP", [KEY_S]], ["LEADERBOARD", [KEY_L]], ["SETTING", []]]:
			_keys_seen.clear()
			_click(_center(ui.get_node("Main Menu UI/" + c[0])))
			await frames(1)
			check(_keys_seen == c[1], "%s at %s sends %s" % [c[0], size, _keys_seen])
	vp.size = SIZES[0]
	await frames(3)
	_signals.clear()
	ui.main_menu_obj.visible = false
	ui.other_ui_obj.visible = true
	_keys_seen.clear()
	_click(Vector2(270, 700))
	await frames(1)
	check(_signals == ["turn_pressed"] and _keys_seen == [KEY_W], "tap area %s %s" % [_signals, _keys_seen])
	# Arrow keys move the selection as Unity's automatic navigation does.
	ui.auth_ui.visible = true
	(ui.get_node("Auth/Register/_UguiButton") as UguiButton).do_select()
	var n := (ui.get_node("Auth/Register/_UguiButton") as UguiButton).find_selectable(Vector2(1, 0))
	check(n != null and n.rect.name == "Login", "navigation right")


func _test_input_fields() -> void:
	await fresh(SIZES[0])
	var u := ui.username_input
	var p := ui.password_input
	var ph := ui.get_node("Auth/Username/Text Area/Placeholder") as TmpText
	check(ph.graphic_enabled, "placeholder shown")
	_click(_center(u.rect))
	check(u.focused and UguiEventSystem.instance.selected == u.rect, "focus on click")
	_type("hello world")
	check(u.text == "hello world" and not ph.graphic_enabled, "typing: " + u.text)
	_key(KEY_LEFT, 0, true)
	check(u.caret == 6, "ctrl+left to word start: %d" % u.caret)
	_key(KEY_HOME)
	_key(KEY_RIGHT, 0, false, true)
	_key(KEY_RIGHT, 0, false, true)
	check(u.selected_text() == "he", "shift selection " + u.selected_text())
	_key(KEY_BACKSPACE)
	check(u.text == "llo world", "delete selection")
	_key(KEY_TAB)
	check(u.focused and u.text == "llo world", "tab is ignored")
	_key(KEY_W, 0)
	check(u.focused, "WASD does not navigate away while typing")
	_key(KEY_ESCAPE)
	check(u.text == "" and not u.focused, "escape restores the text")
	_click(_center(u.rect))
	_type("abc")
	_click(_center(p.rect))
	check(p.focused and not u.focused and u.text == "abc", "focus change keeps the text")
	_type("secret")
	check(p.text == "secret" and p.label().text == "******" + TmpInputField.ZWSP, "password is masked")
	p.label().build()
	check(p.label().char_origin.size() == 7 and p.label().char_advance[5] > 10.0, "the font has the asterisk")
	var clipboard := DisplayServer.clipboard_get()
	_key(KEY_A, 0, true)
	_key(KEY_C, 0, true)
	_key(KEY_X, 0, true)
	check(p.selected_text() == "secret" and DisplayServer.clipboard_get() == clipboard, "password cannot be copied or cut")
	check(not u.password and u.label().text == "abc" + TmpInputField.ZWSP, "user name is readable")
	_key(KEY_ENTER)
	check(not p.focused, "enter ends editing")
	_click(_center(u.rect))
	check(u.selected_text() == "abc", "select all on focus")
	_type("x")
	check(u.text == "x", "typing replaces the selection")
	_type("mmmmmmmmmmmmmmmmmmmmmmmmmmmm")
	check(u.label().anchored_position.x < -10.0, "long text scrolls")
	var cx := u.caret_x(u.caret) + u.label().anchored_position.x
	near(cx, u.view().rect_size.x - 1.0, 0.05, "caret at the right edge")
	_key(KEY_HOME)
	near(u.label().anchored_position.x, 0, 0.05, "home scrolls back")


func _test_shop() -> void:
	await fresh(SIZES[0])
	var coins := Coins.new()
	var saves := Saves.new()
	var colors := []
	ShopManager.points_manager = coins
	ShopManager.save_manager = saves
	ColorItemFunction.set_player_color = func(c: Color) -> void: colors.append(c)
	ui.auth_ui.visible = false
	ui.main_menu_obj.visible = false
	ui.shop_menu_obj.visible = true
	await frames(4)
	var shop := ui.get_node("Shop UI/Colors/_ShopManager") as ShopManager
	var content := ui.get_node("Shop UI/Colors/Viewport/Content") as UguiRect
	var scroll := ui.get_node("Shop UI/Colors/_UguiScrollRect") as UguiScrollRect
	var tiles := content.child_rects()
	check(tiles.size() == 12, "12 tiles")
	near(content.rect_size.x, 1200, 0.01, "content width")
	check((ui.get_node("Shop UI/Currency Counter/Counter/Counter Text") as TmpText).text == "0250", "currency D4")
	_click(_center(tiles[0]))
	check(coins.all_coins == 150 and colors.size() == 1 and saves.saved == 1, "purchase")
	check(colors[0].is_equal_approx(Color(0.99607843, 0.23578037, 0.19999996)), "purchase colour")
	_click(_center(tiles[0]))
	check(coins.all_coins == 150 and colors.size() == 2, "owned item applies its colour for free")
	_click(_center(tiles[1]))
	_click(_center(tiles[2]))
	check(coins.all_coins == 50 and colors.size() == 3 and shop.items[2].item_quantity == 1, "a purchase without enough coins changes nothing (%d)" % coins.all_coins)
	check(shop.save_data().shopItems[0] == {itemPrice = 100, itemQuantity = 0, isPurchased = true}, "save data")
	# Dragging scrolls and never clicks; beyond the end it is elastic.
	var before := colors.size()
	var p := _center(tiles[4])
	_mouse(p)
	_mouse(p, true)
	for i in 20:
		_mouse(p - Vector2(10 * i, 0))
		await frames(1)
	near(content.anchored_position.x, -190.0 / ui.scale_factor + 0.0, 10.0 / ui.scale_factor + 0.1, "drag moves the content 1:1")
	_mouse(p - Vector2(190, 0), false)
	check(colors.size() == before, "drag does not click")
	scroll.velocity = Vector2.ZERO
	scroll.set_normalized(1.0, 0)
	await frames(3)
	near(content.anchored_position.x, -(1200.0 - scroll.view_rect().rect_size.x), 0.1, "scroll end")
	near(scroll.scrollbar().value, 1.0, 0.001, "scrollbar value")
	content.anchored_position.x = 60.0
	await wait(1.0)
	near(content.anchored_position.x, 0.0, 0.5, "elastic return")
	saves.data = shop.save_data()
	await fresh(SIZES[0])
	ui.shop_menu_obj.visible = true
	await frames(4)
	check((ui.get_node("Shop UI/Colors/_ShopManager") as ShopManager).items[0].is_purchased, "load data")
	ShopManager.points_manager = null
	ShopManager.save_manager = null
	ColorItemFunction.set_player_color = Callable()


func _test_leaderboard() -> void:
	await fresh(SIZES[0])
	check(LeaderboardManager.instance == null, "manager awakes with its canvas")
	ui.leaderboard_obj.visible = true
	await frames(3)
	var m := LeaderboardManager.instance
	var page := ui.get_node("Leaderboard UI/Page Counter/Counter/Counter Text") as TmpText
	check(m != null and page.text == "00000\n", "signed out keeps the default page text")
	m.add_player_score(10)
	check(page.text == "00000\n", "posting while signed out changes nothing")
	m.service = Rows.new()
	await frames(3)
	var content := ui.get_node("Leaderboard UI/Items/Viewport/Content") as UguiRect
	check(content.child_rects().size() == 5 and page.text == "1/1", "rows with a service")


func _test_curves() -> void:
	near(UiTween.out_bounce(0.0), 0, 1e-6, "bounce 0")
	near(UiTween.out_bounce(1.0), 1, 1e-6, "bounce 1")
	near(UiTween.out_bounce(0.5), 0.765625, 1e-6, "bounce 0.5")
	near(UiTween.out_quad(0.5), 0.75, 1e-6, "quad 0.5")
	var k := UiTween.punch_keys(0.15, 0.1)
	check(k.size() == 2, "punch has two segments")
	near(k[0][0], 0.1 / 3.0, 1e-6, "punch first segment")


func _test_names() -> void:
	var g := NameGenerator.new()
	g.generate_name()
	for i in 50:
		var n := g.name_at(i * 60, i * 1800)
		check(n.length() > 3 and n[0] == n[0].to_upper(), "name " + n)
	g.free()
