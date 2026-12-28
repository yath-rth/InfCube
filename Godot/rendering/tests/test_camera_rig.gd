extends SceneTree
## godot --headless --path Godot -s res://rendering/tests/test_camera_rig.gd
## Replays the camera positions logged from the Unity build (unity_camera.json) and checks interrupted blends.

const START := Vector3(-0.025, 0.298, 10.842)
const V := CameraRig.View

const CHECKS := 9

var _failed := 0
var _count := 0


func _initialize() -> void:
	await process_frame
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://rendering/tests/unity_camera.json"))
	_replay("menu to shop", data.shop, V.SHOP)
	_replay("menu to moving game view", data.game, V.GAME)
	_interruptions()
	if _count != CHECKS: # a script error skips checks without failing them
		_failed = 1
	print("camera rig: ", "FAILED" if _failed else "ok")
	quit(_failed)


func _rig() -> CameraRig:
	var rig: CameraRig = preload("res://rendering/camera_rig.tscn").instantiate()
	root.add_child(rig)
	rig.set_process(false)
	return rig


func _replay(title: String, samples: Array, view: CameraRig.View) -> void:
	var rig := _rig()
	var game_offset := rig.game_view.position - START
	rig.set_priority(view, 11)
	var time := 0.0
	var worst := 0.0
	for s: Array in samples:
		if s.size() > 4: # the game view is a child of the moving player
			rig.game_view.position = Vector3(s[4], s[5], -s[6]) + game_offset
		if s[0] > time:
			rig.update_brain(s[0] - time)
			time = s[0]
		worst = maxf(worst, rig.camera.position.distance_to(Vector3(s[1], s[2], -s[3])))
	print("%s: %d samples, max error %.5f" % [title, samples.size(), worst])
	_check(title, worst < 0.02)
	rig.free()


func _interruptions() -> void:
	var rig := _rig()
	var menu := rig.camera.position
	rig.set_priority(V.SHOP, 11)
	rig.update_brain(0.25)
	var before := rig.camera.position
	rig.set_priority(V.SHOP, 0) # back out: takes only as long as the progress made
	rig.update_brain(0.0)
	_check("no jump on reversal", rig.camera.position.distance_to(before) < 0.001)
	rig.update_brain(0.24)
	_check("reversal still running", rig.is_blending())
	rig.update_brain(0.02)
	_check("reversal done", not rig.is_blending() and rig.camera.position.is_equal_approx(menu))
	rig.set_priority(V.SHOP, 11)
	rig.update_brain(0.5)
	before = rig.camera.position
	rig.set_priority(V.GAME, 12) # a third camera: full second from the frozen position
	rig.update_brain(0.0)
	_check("no jump on interruption", rig.camera.position.distance_to(before) < 0.001)
	rig.update_brain(0.5)
	_check("interruption halfway", rig.camera.position.distance_to((before + rig.game_view.position) / 2.0) < 0.001)
	rig.update_brain(0.6)
	_check("interruption done", rig.camera.position.is_equal_approx(rig.game_view.position))
	rig.set_priority(V.MAIN_MENU, 12)
	_check("latest priority change wins a tie", rig._top_camera() == rig._cams[V.MAIN_MENU])
	rig.free()


func _check(title: String, ok: bool) -> void:
	_count += 1
	if not ok:
		_failed = 1
		print("FAIL ", title)
