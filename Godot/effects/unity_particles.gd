class_name UnityParticles extends Node3D
## CPU re-implementation of the Unity ParticleSystem modules used by InfCube.
## Every rule here was checked against numbers dumped from the real Unity player (see effects/tests).
##
## Showing/hiding this node (or a parent) is SetActive: hiding drops all particles, showing restarts Play On Awake.
## Everything is simulated in Godot space (Unity's Z is mirrored where shapes and curves are sampled).
## The simulation step runs late in the frame, like Unity's after LateUpdate, so it sees this frame's emitter and camera.

enum Shape { SPHERE = 0, CONE = 4, EDGE = 12, RECTANGLE = 18 }
enum Render { BILLBOARD, MESH_VIEW, MESH_LOCAL }

const GRAVITY := 9.81
const MAX_STEP := 0.03  ## Time.maximumParticleDeltaTime
const MAX_FRAME := 0.33333334  ## Time.maximumDeltaTime
const LUT := 512

@export_group("Main")
@export var duration := 5.0
@export var looping := true
@export var play_on_awake := true
@export var world_space := false
@export var max_particles := 1000
@export var start_lifetime := 5.0
@export var start_speed: UnityMinMaxCurve
@export var start_size: UnityMinMaxCurve
@export var start_rotation: UnityMinMaxCurve
@export var gravity_modifier := 0.0
## "Random Color" from a Fixed gradient: key end times and colours. Empty = white and no per-instance colour.
@export var random_color_times := PackedFloat32Array()
@export var random_colors := PackedColorArray()
@export_group("Emission")
@export var rate_over_time := 10.0
@export var burst_count := 0  ## at time 0
@export_group("Shape")
@export var shape := Shape.SPHERE
@export var shape_radius := 1.0
@export var shape_angle := 25.0
@export var shape_rotation := Quaternion.IDENTITY  ## Unity space
@export var shape_scale := Vector3.ONE
@export_group("Over lifetime")
@export var size_over_lifetime: UnityMinMaxCurve
@export var rotation_over_lifetime: UnityMinMaxCurve  ## radians per second
@export var velocity_x: UnityMinMaxCurve
@export var velocity_y: UnityMinMaxCurve
@export var velocity_z: UnityMinMaxCurve
@export_group("Trails")
@export var trails := false
@export var trail_lifetime := 0.22  ## fraction of the particle lifetime
@export var trail_min_distance := 0.2
@export var trail_width: UnityMinMaxCurve
@export var trail_alpha_times := PackedFloat32Array()
@export var trail_alphas := PackedFloat32Array()
@export var trail_material: Material
@export_group("Renderer")
@export var render := Render.BILLBOARD
@export var material: Material
@export_group("")
## 0 = random, like Auto Random Seed.
@export var random_seed := 0

var _playing := false
var _active := false
var _time := 0.0  # since play(), not wrapped
var _next_emission := 1
var _next_burst := 0
var _last_origin := Vector3.ZERO
var _rng := RandomNumberGenerator.new()

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _age := PackedFloat32Array()
var _size := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _col := PackedColorArray()
var _trail: Array[PackedVector4Array] = []  # xyz + particle age when the point was dropped, oldest first

var _moves := false
var _size_lut := PackedFloat32Array()
var _view: MultiMeshInstance3D
var _mm: MultiMesh
var _buffer := PackedFloat32Array()
var _trail_mesh: ImmediateMesh


func _init() -> void:
	process_priority = 1000


func _ready() -> void:
	_setup()


func _notification(what: int) -> void:
	if what == NOTIFICATION_POST_ENTER_TREE or what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_EXIT_TREE:
		_set_active(what != NOTIFICATION_EXIT_TREE and is_inside_tree() and is_visible_in_tree())


func _process(delta: float) -> void:
	simulate(delta)


## ParticleSystem.Play(): no effect while already emitting.
func play() -> void:
	if _playing:
		return
	if random_seed != 0:
		_rng.seed = random_seed
	else:
		_rng.randomize()
	_playing = true
	_time = 0.0
	_next_emission = 1
	_next_burst = 0
	_last_origin = global_position if is_inside_tree() else position
	set_process(_active)


## ParticleSystem.Stop(): stops emitting, live particles finish.
func stop() -> void:
	_playing = false


func clear() -> void:
	_pos.clear()
	_vel.clear()
	_age.clear()
	_size.clear()
	_rot.clear()
	_spin.clear()
	_col.clear()
	_trail.clear()
	if _view:
		_draw_particles()


func is_playing() -> bool:
	return _playing


func particle_count() -> int:
	return _age.size()


## Advances by one frame. Called every frame while active; tests and demos call it directly.
func simulate(delta: float) -> void:
	delta = minf(delta, MAX_FRAME)
	if delta <= 0.0:
		return
	var origin := global_position
	var steps := ceili(delta / MAX_STEP)
	var dt := delta / steps
	for i in steps:
		_update_particles(dt)
		if _playing:
			_emit(dt, _last_origin.lerp(origin, float(i) / steps), _last_origin.lerp(origin, float(i + 1) / steps))
	_last_origin = origin
	_draw_particles()
	if not _playing and _age.is_empty():
		set_process(false)


func _set_active(value: bool) -> void:
	if value == _active:
		return
	_active = value
	_playing = false
	clear()
	set_process(false)
	if value and play_on_awake:
		play()


func _setup() -> void:
	if _view:
		return
	_moves = gravity_modifier != 0.0 or not start_speed.is_zero() or velocity_x != null
	for i in LUT + 2:
		_size_lut.append(maxf(size_over_lifetime.evaluate(minf(float(i) / LUT, 1.0), 0.0), 0.0))  # Unity never goes negative
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = not random_colors.is_empty()
	if render == Render.BILLBOARD:
		_mm.mesh = QuadMesh.new()
	else:
		_mm.mesh = BoxMesh.new()
	# World-space bounds never need recomputing and never cull: culled looping systems catch up in Unity.
	_mm.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	_view = MultiMeshInstance3D.new()
	_view.multimesh = _mm
	_view.material_override = material
	_add_view(_view)
	if trails:
		_trail_mesh = ImmediateMesh.new()
		var ribbon := MeshInstance3D.new()
		ribbon.mesh = _trail_mesh
		ribbon.material_override = trail_material
		ribbon.custom_aabb = _mm.custom_aabb
		_add_view(ribbon)


func _add_view(view: GeometryInstance3D) -> void:
	view.top_level = true
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Renderer "Receive Shadows" is off on every system; read by the rendering/ shaders, ignored by other materials.
	view.set_instance_shader_parameter(&"receive_shadows", 0.0)
	add_child(view, false, Node.INTERNAL_MODE_BACK)


## Unity's gravity, in simulation space. In local space it is divided by the local scale, so it stays 9.81 in the world.
func _gravity() -> Vector3:
	var g := Vector3(0.0, -GRAVITY * gravity_modifier, 0.0)
	if world_space or gravity_modifier == 0.0:
		return g
	return (_emitter_basis().inverse() * g) / scale


## Scaling Mode is Local everywhere: parent scale only moves the emitter, it never scales particles.
func _emitter_basis() -> Basis:
	return global_basis.orthonormalized()


func _update_particles(dt: float) -> void:
	var g := _gravity() * dt
	var i := 0
	var n := _age.size()
	while i < n:
		var age := _age[i]
		if age + dt >= start_lifetime:
			n -= 1
			_remove(i, n)
			continue
		if _moves:
			_move(i, age, dt, g)
		_rot[i] += _spin[i] * dt
		_age[i] = age + dt
		if trails:
			_grow_trail(i)
		i += 1


func _move(i: int, age: float, dt: float, g: Vector3) -> void:
	var v := _vel[i] + g
	_vel[i] = v
	if velocity_x:
		var t := age / start_lifetime
		v += Vector3(velocity_x.evaluate(t, 0.0), velocity_y.evaluate(t, 0.0), -velocity_z.evaluate(t, 0.0))
	_pos[i] += v * dt


func _remove(i: int, last: int) -> void:
	_pos[i] = _pos[last]
	_vel[i] = _vel[last]
	_age[i] = _age[last]
	_size[i] = _size[last]
	_rot[i] = _rot[last]
	_spin[i] = _spin[last]
	_col[i] = _col[last]
	_pos.resize(last)
	_vel.resize(last)
	_age.resize(last)
	_size.resize(last)
	_rot.resize(last)
	_spin.resize(last)
	_col.resize(last)
	if trails:
		_trail[i] = _trail[last]
		_trail.resize(last)


## Unity emits particle k at exactly k / rate and ages it to the end of the step, with the emitter position interpolated.
func _emit(dt: float, from: Vector3, to: Vector3) -> void:
	var start := _time
	_time += dt
	while burst_count > 0 and _next_burst * duration < _time and (looping or _next_burst == 0):
		for i in burst_count:
			_spawn(_next_burst * duration, start, dt, from, to)
		_next_burst += 1
	while rate_over_time > 0.0:
		var at := _next_emission / rate_over_time
		if at > _time + 1e-6 or (not looping and at >= duration - 1e-6):
			break
		_spawn(at, start, dt, from, to)
		_next_emission += 1
	if not looping and _time >= duration:
		_playing = false


func _spawn(at: float, step_start: float, dt: float, from: Vector3, to: Vector3) -> void:
	if _age.size() >= max_particles:
		return
	var p := Vector3.ZERO
	var d := Vector3.FORWARD
	match shape:
		Shape.SPHERE:
			var z := _rng.randf_range(-1.0, 1.0)
			var a := _rng.randf() * TAU
			var ring := sqrt(1.0 - z * z)
			d = Vector3(ring * cos(a), ring * sin(a), z)
			p = d * shape_radius * pow(_rng.randf(), 1.0 / 3.0)
		Shape.CONE:
			var a := _rng.randf() * TAU
			var disc := Vector2(cos(a), sin(a)) * sqrt(_rng.randf())
			p = Vector3(disc.x, disc.y, 0.0) * shape_radius
			disc *= tan(deg_to_rad(shape_angle))
			d = Vector3(disc.x, disc.y, 1.0)
		Shape.EDGE:
			p = Vector3(_rng.randf_range(-shape_radius, shape_radius), 0.0, 0.0)
			d = Vector3.UP
		Shape.RECTANGLE:
			p = Vector3(_rng.randf() - 0.5, _rng.randf() - 0.5, 0.0)
			d = Vector3.BACK
	p = Unity.flip(shape_rotation * (p * shape_scale))
	d = Unity.flip(shape_rotation * (d * shape_scale)).normalized()

	var cycle := fposmod(at, duration) / duration
	var v := d * start_speed.evaluate(cycle, _rng.randf())
	if world_space:
		var b := _emitter_basis()
		p = from.lerp(to, clampf((at - step_start) / dt, 0.0, 1.0)) + b * (p * scale)
		v = b * (v * scale)
	var i := _age.size()
	_pos.append(p)
	_vel.append(v)
	_age.append(0.0)
	_size.append(start_size.evaluate(cycle, _rng.randf()))
	_rot.append(start_rotation.evaluate(cycle, _rng.randf()))
	_spin.append(rotation_over_lifetime.evaluate(0.0, _rng.randf()) if rotation_over_lifetime else 0.0)
	_col.append(_random_color())
	if trails:
		_trail.append(PackedVector4Array([Vector4(p.x, p.y, p.z, 0.0)]))
	var age := maxf(step_start + dt - at, 0.0)
	if age > 0.0:
		if _moves:
			_move(i, 0.0, age, _gravity() * age)
		_rot[i] += _spin[i] * age
		_age[i] = age


func _random_color() -> Color:
	if random_colors.is_empty():
		return Color.WHITE
	var t := _rng.randf()
	for i in random_color_times.size():
		if t <= random_color_times[i]:
			return random_colors[i]
	return random_colors[-1]


func _camera_basis() -> Basis:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return cam.global_basis.orthonormalized() if cam else Basis.IDENTITY


## Size over lifetime times start size, before the transform scale.
func current_size(i: int) -> float:
	var x := _age[i] / start_lifetime * LUT
	var k := int(x)
	return _size[i] * lerpf(_size_lut[k], _size_lut[k + 1], x - k)


func _draw_particles() -> void:
	var n := _age.size()
	if _mm.instance_count < n:
		_mm.instance_count = maxi(64, nearest_po2(n))
	_mm.visible_instance_count = n
	if n == 0:
		if _trail_mesh:
			_trail_mesh.clear_surfaces()
		return
	var stride := 16 if _mm.use_colors else 12
	_buffer.resize(_mm.instance_count * stride)
	var to_world := Transform3D.IDENTITY
	if not world_space:
		to_world = Transform3D(_emitter_basis().scaled_local(scale), global_position)
	var axes := _emitter_basis() if render == Render.MESH_LOCAL else _camera_basis()
	var x := axes.x * scale.x
	var y := axes.y * scale.y
	var z := axes.z * scale.z
	var o := 0
	for i in n:
		var s := current_size(i)
		var bx := x
		var by := y
		var bz := z
		var a := _rot[i]
		if a != 0.0:
			var c := cos(a)
			var w := sin(a)
			if render == Render.BILLBOARD:  # clockwise on screen
				bx = x * c - y * w
				by = x * w + y * c
			else:  # Unity spins mesh particles about velocity x forward: screen X for the only spinning one (Death)
				by = y * c + z * w
				bz = z * c - y * w
		var p := to_world * _pos[i]
		_buffer[o] = bx.x * s
		_buffer[o + 1] = by.x * s
		_buffer[o + 2] = bz.x * s
		_buffer[o + 3] = p.x
		_buffer[o + 4] = bx.y * s
		_buffer[o + 5] = by.y * s
		_buffer[o + 6] = bz.y * s
		_buffer[o + 7] = p.y
		_buffer[o + 8] = bx.z * s
		_buffer[o + 9] = by.z * s
		_buffer[o + 10] = bz.z * s
		_buffer[o + 11] = p.z
		if stride == 16:
			var c := _col[i]
			_buffer[o + 12] = c.r
			_buffer[o + 13] = c.g
			_buffer[o + 14] = c.b
			_buffer[o + 15] = c.a
		o += stride
	_mm.buffer = _buffer
	if trails:
		_draw_trails(to_world)


func _grow_trail(i: int) -> void:
	var points := _trail[i]
	var p := _pos[i]
	var last := points[-1]
	if p.distance_to(Vector3(last.x, last.y, last.z)) >= trail_min_distance:
		points.append(Vector4(p.x, p.y, p.z, _age[i]))
	# Keep one point older than the trail so the tail can be cut exactly at the trail lifetime.
	var oldest := _age[i] - trail_lifetime * start_lifetime
	while points.size() > 1 and points[1].w <= oldest:
		points.remove_at(0)
	_trail[i] = points


## The ribbon of particle i from head to tail, in simulation space.
func trail_points(i: int) -> PackedVector3Array:
	var out := PackedVector3Array([_pos[i]])
	var points := _trail[i]
	var oldest := _age[i] - trail_lifetime * start_lifetime
	for k in range(points.size() - 1, -1, -1):
		var q := points[k]
		if q.w < oldest:
			var newer := points[k + 1] if k + 1 < points.size() else Vector4(_pos[i].x, _pos[i].y, _pos[i].z, _age[i])
			q = q.lerp(newer, (oldest - q.w) / (newer.w - q.w))
		var v := Vector3(q.x, q.y, q.z)
		if not v.is_equal_approx(out[-1]):
			out.append(v)
	return out


func _draw_trails(to_world: Transform3D) -> void:
	_trail_mesh.clear_surfaces()
	var forward := _camera_basis().z
	for i in _age.size():
		var points := to_world * trail_points(i)
		if points.size() < 2:
			continue
		var length := 0.0
		for k in range(1, points.size()):
			length += points[k].distance_to(points[k - 1])
		var color := Color(1.0, 1.0, 1.0, _trail_alpha(_age[i] / start_lifetime))
		var width := current_size(i) * scale.x * 0.5
		var along := 0.0
		_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for k in points.size():
			if k > 0:
				along += points[k].distance_to(points[k - 1])
			var u := along / length
			var tangent := points[mini(k + 1, points.size() - 1)] - points[maxi(k - 1, 0)]
			var side := tangent.cross(forward).normalized() * trail_width.evaluate(u, 0.0) * width
			_trail_mesh.surface_set_color(color)
			_trail_mesh.surface_set_uv(Vector2(u, 0.0))
			_trail_mesh.surface_add_vertex(points[k] + side)
			_trail_mesh.surface_set_color(color)
			_trail_mesh.surface_set_uv(Vector2(u, 1.0))
			_trail_mesh.surface_add_vertex(points[k] - side)
		_trail_mesh.surface_end()


func _trail_alpha(t: float) -> float:
	for i in range(1, trail_alpha_times.size()):
		if t <= trail_alpha_times[i]:
			return remap(t, trail_alpha_times[i - 1], trail_alpha_times[i], trail_alphas[i - 1], trail_alphas[i])
	return trail_alphas[-1]
