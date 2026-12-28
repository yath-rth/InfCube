class_name UnityRuntime
extends Node
## The parts of Unity's player loop the scripts depend on and Godot does not have:
## Time, WaitForSeconds/WaitUntil coroutines, DOTween's scale tween, SetActive, and the PhysX stand-in.
##
## Frame order, as in Unity: every _physics_process (FixedUpdate), then UnityPhysics.simulate() with its trigger
## callbacks, then DOTween, every _process (Update), then resumed coroutines.
## One of these lives in game_root.tscn, so a scene reload drops all coroutines and tweens, as LoadScene does.

const FIXED_DELTA := 0.02
## Time.maximumDeltaTime (Maximum Allowed Timestep)
const MAX_DELTA := 0.33333334
## Unity resumes on the first frame clearly past the due time; its 32-bit clock never lands exactly on it
const EPS := 1e-4

static var instance: UnityRuntime
## Time.time: the fixed time inside a fixed step, the frame time otherwise
static var time := 0.0
static var fixed_time := 0.0
static var delta_time := 0.0
static var time_since_level_load := 0.0

var physics := UnityPhysics.new()
var _frame_time := 0.0
var _waits: Array[Wait] = []
## Started in the fixed step: they count from the time of the frame it belongs to, which Godot tells only later
var _early_waits: Array[Wait] = []
var _tweens: Array[ScaleTween] = []


class Wait:
	signal done
	var owner: Node
	var due := 0.0
	var condition := Callable()


class ScaleTween:
	var target: Node3D
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var duration := 0.0
	var elapsed := 0.0
	var started := false
	var on_complete := Callable()


## Runs before every other _process: advances time and updates tweens.
class EarlyUpdate extends Node:
	var runtime: UnityRuntime

	func _init(r: UnityRuntime) -> void:
		runtime = r
		name = "EarlyUpdate"
		process_priority = -1000

	func _process(delta: float) -> void:
		runtime._begin_frame(delta)


func _enter_tree() -> void:
	instance = self
	time_since_level_load = 0.0
	_frame_time = time
	fixed_time = time
	process_priority = 1000
	process_physics_priority = 1000


func _ready() -> void:
	add_child(EarlyUpdate.new(self), false, Node.INTERNAL_MODE_FRONT)


func _exit_tree() -> void:
	if instance == self:
		instance = null


# ── Loop ──

func _physics_process(_delta: float) -> void:
	if Engine.time_scale == 0.0:
		return  # Unity runs no FixedUpdate at timeScale 0
	fixed_time += FIXED_DELTA
	if absf(fixed_time - _frame_time) > 0.1:
		fixed_time = _frame_time
	time = fixed_time
	physics.simulate(FIXED_DELTA)


func _begin_frame(delta: float) -> void:
	delta_time = minf(delta, MAX_DELTA)
	_frame_time += delta_time
	time = _frame_time
	time_since_level_load += delta_time
	for w in _early_waits:
		w.due += delta_time
	_early_waits.clear()
	for t: ScaleTween in _tweens.duplicate():
		_update_tween(t)


func _process(_delta: float) -> void:
	for w: Wait in _waits.duplicate():
		if not _waits.has(w):
			continue  # stopped by a coroutine resumed earlier in this loop
		if not is_instance_valid(w.owner):
			_waits.erase(w)
		elif (w.condition.call() if w.condition.is_valid() else time - EPS >= w.due):
			_waits.erase(w)
			w.done.emit()


# ── Coroutines: `await UnityRuntime.instance.wait_for_seconds(self, 0.5)` ──

func wait_for_seconds(owner_node: Node, seconds: float) -> Signal:
	var w := _add_wait(owner_node, _frame_time + seconds, Callable())
	if Engine.is_in_physics_frame():
		_early_waits.append(w)
	return w.done


func wait_until(owner_node: Node, condition: Callable) -> Signal:
	return _add_wait(owner_node, 0.0, condition).done


func _add_wait(owner_node: Node, due: float, condition: Callable) -> Wait:
	var w := Wait.new()
	w.owner = owner_node
	w.due = due
	w.condition = condition
	_waits.append(w)
	return w


## StopAllCoroutines, also what SetActive(false) does to an object
func stop_coroutines(owner_node: Node) -> void:
	_waits = _waits.filter(func(w: Wait) -> bool: return w.owner != owner_node)


# ── DOTween ──

## transform.DOScale(to, duration) with the default ease (OutQuad). Like DOTween it keeps running when the
## target is deactivated, and several tweens on one target all write to it, oldest first.
func do_scale(target: Node3D, to: Vector3, duration: float, on_complete := Callable()) -> void:
	var t := ScaleTween.new()
	t.target = target
	t.to = to
	t.duration = duration
	t.on_complete = on_complete
	_tweens.append(t)


func _update_tween(t: ScaleTween) -> void:
	if not is_instance_valid(t.target):
		_tweens.erase(t)
		return
	if not t.started:  # DOTween reads the start value on the first update, not on creation
		t.started = true
		t.from = t.target.scale
	t.elapsed += delta_time
	var k := minf(t.elapsed / t.duration, 1.0)
	set_scale_safe(t.target, t.from.lerp(t.to, ease_out_quad(k)))
	if k >= 1.0:
		_tweens.erase(t)
		if t.on_complete.is_valid():
			t.on_complete.call()


static func ease_out_quad(k: float) -> float:
	return -k * (k - 2.0)


## Godot cannot invert a zero basis; Unity can store one. The difference is invisible.
static func set_scale_safe(node: Node3D, s: Vector3) -> void:
	node.scale = s.max(Vector3.ONE * 1e-5)


# ── GameObject.SetActive ──

static func set_active(node: Node, active: bool) -> void:
	if node == null or node.get("visible") == active:
		return
	node.set("visible", active)
	if not active and instance != null:
		instance.stop_coroutines(node)


## Quaternion.Lerp: normalised linear interpolation along the shorter arc, t clamped to 0..1
static func quat_lerp(a: Quaternion, b: Quaternion, t: float) -> Quaternion:
	t = clampf(t, 0.0, 1.0)
	var s := 1.0 if a.dot(b) >= 0.0 else -1.0
	var u := 1.0 - t
	return Quaternion(a.x * u + b.x * t * s, a.y * u + b.y * t * s, a.z * u + b.z * t * s, a.w * u + b.w * t * s).normalized()
