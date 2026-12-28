class_name CameraRig
extends Node3D
## The three virtual cameras and the CinemachineBrain (Cinemachine 2.10.5): default blend EaseInOut over 1 s,
## applied in LateUpdate. Follows UpdateFrame0 / CameraState.Lerp, including interrupted and reversed blends.

enum View { GAME, MAIN_MENU, SHOP }

const BLEND_TIME := 1.0
const MAX_DELTA := 1.0 / 3.0 # Time.maximumDeltaTime
## Unity uses a near plane of 0; this is the smallest value Camera3D accepts.
const NEAR := 0.001


class VCam:
	var node: Node3D
	var ortho_size: float # Unity's orthographicSize (half the height)
	var priority: int
	var activation: int

	func state() -> Array:
		return [node.global_position, node.global_basis.get_rotation_quaternion(), ortho_size]


## A CinemachineBlend. `a` and `b` are a VCam or another (frozen) Blend.
class Blend:
	var a: RefCounted
	var b: RefCounted
	var duration := 0.0
	var time := 0.0

	func is_complete() -> bool:
		return time >= duration

	func state() -> Array:
		if a == null:
			return b.call(&"state")
		var t := 1.0 if is_complete() else clampf(time / duration, 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t) # AnimationCurve.EaseInOut(0, 0, 1, 1)
		var sa: Array = a.call(&"state")
		var sb: Array = b.call(&"state")
		return [(sa[0] as Vector3).lerp(sb[0], t), (sa[1] as Quaternion).slerp(sb[1], t), lerpf(sa[2], sb[2], t)]


@onready var game_view: Node3D = $GameView
@onready var main_menu_view: Node3D = $MainMenuView
@onready var shop_view: Node3D = $ShopView
@onready var camera: Camera3D = $MainCamera

var _cams: Array[VCam] = []
var _blend := Blend.new()
var _blend_start := 0.0
var _sequence := 0


func _ready() -> void:
	process_priority = 1000 # after every script's Update
	_add(game_view, 8.02, 0)
	_add(main_menu_view, 8.02, 10)
	_add(shop_view, 2.0, 0)
	update_brain(0.0)


func _process(delta: float) -> void:
	update_brain(minf(delta, MAX_DELTA))


## CinemachineVirtualCamera.Priority. A camera whose priority changes also wins ties from then on.
func set_priority(view: View, priority: int) -> void:
	var cam := _cams[view]
	if cam.priority != priority:
		cam.priority = priority
		_sequence += 1
		cam.activation = _sequence


func get_priority(view: View) -> int:
	return _cams[view].priority


func is_blending() -> bool:
	return _blend.a != null


## The camera the brain is on or moving to.
func get_active_view() -> View:
	return _cams.find(_blend.b) as View


func update_brain(delta: float) -> void:
	var active := _top_camera()
	var outgoing := _blend.b
	if active != outgoing:
		if outgoing != null:
			var duration := BLEND_TIME
			var start := 0.0
			if _blend.a == null or _blend.is_complete():
				_blend.a = outgoing
			else:
				# Backing out of a blend: only undo the progress made so far.
				if _blend.a == active or (_blend.a is Blend and (_blend.a as Blend).b == active):
					var progress := _blend_start + (1.0 - _blend_start) * _blend.time / _blend.duration
					duration *= progress
					start = 1.0 - progress
				var frozen := Blend.new()
				frozen.a = _blend.a
				frozen.b = _blend.b
				frozen.duration = _blend.duration
				frozen.time = _blend.time
				_blend.a = frozen
			_blend.duration = duration
			_blend.time = 0.0
			_blend_start = start
		_blend.b = active
	if _blend.a != null:
		_blend.time += delta
		if _blend.is_complete():
			_blend.a = null
			_blend.duration = 0.0
			_blend.time = 0.0
	var state := _blend.state()
	camera.global_transform = Transform3D(Basis(state[1] as Quaternion), state[0])
	camera.size = state[2] * 2.0


func _add(node: Node3D, ortho_size: float, priority: int) -> void:
	var cam := VCam.new()
	cam.node = node
	cam.ortho_size = ortho_size
	cam.priority = priority
	_sequence += 1
	cam.activation = _sequence
	_cams.append(cam)


func _top_camera() -> VCam:
	var top := _cams[0]
	for cam in _cams:
		if cam.priority > top.priority or (cam.priority == top.priority and cam.activation > top.activation):
			top = cam
	return top
