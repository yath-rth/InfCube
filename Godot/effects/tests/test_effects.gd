extends SceneTree
## godot --headless --path Godot -s res://effects/tests/test_effects.gd
## Compares the port with unity_reference.json, dumped from the real Unity 6000.3.6f1 player: particle counts per frame at
## 47, 60 and 165 fps, spawn distributions (two-sample Kolmogorov-Smirnov), size curves and baked geometry.

const NAMES := ["random_particles", "wind", "movement_particles", "ghost_movement_particles", "death_particles",
	"coin_particles", "highscore_particles"]
const FIELDS := ["x", "y", "z", "vx", "vy", "vz", "size", "rotation", "spin", "green"]
const SPEED := 8.0

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://effects/tests/unity_reference.json"))
	for name: String in NAMES:
		_counts(name, ref[name].counts)
		_spawn(name, ref[name].spawn)
		_size_curve(name, ref[name].size)
		if ref[name].has("mesh"):
			_mesh(name, ref[name].mesh)
	_trail(ref.wind.trail)
	_steady_state()
	_lifecycle()
	_same_as_player()
	_cost()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)


func _check(ok: bool, text: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL ", text)


## Detached copy at the origin with its local scale kept, stepped by hand.
func _make(name: String, rng_seed := 7) -> UnityParticles:
	var node: Node3D = load("res://effects/%s.tscn" % name).instantiate()
	var ps := node as UnityParticles
	if ps == null:
		ps = node.get_node("HighScore Left")
		ps.owner = null
		node.remove_child(ps)
		node.free()
	ps.random_seed = rng_seed
	ps.transform = Transform3D(Basis.from_scale(ps.scale), Vector3.ZERO)
	ps.visible = true
	root.add_child(ps)
	ps.play()
	ps.set_process(false)
	return ps


func _is_mover(name: String) -> bool:
	return name.contains("movement")


func _counts(name: String, by_fps: Dictionary) -> void:
	for fps: String in by_fps:
		var ps := _make(name)
		var misses: Array[int] = []
		var frame := -1
		for sample: Array in by_fps[fps]:
			while frame < int(sample[0]):
				frame += 1
				ps.simulate(1.0 / float(fps))
			misses.append(absi(ps.particle_count() - int(sample[1])))
		# Births and deaths that fall exactly on a frame boundary may land one frame apart (float rounding), so allow
		# one frame of births plus one death; a whole burst dies on one boundary, which may be wrong for one frame.
		var slack := ceili(ps.rate_over_time / float(fps)) + 1
		_check(misses.filter(func(m: int) -> bool: return m > slack).size() <= (1 if ps.burst_count > 0 else 0),
			"%s count at %s fps off by up to %d" % [name, fps, misses.max()])
		ps.free()


## State of each newborn at its birth, in Unity space, relative to the emitter position at that time.
func _spawn(name: String, reference: Array) -> void:
	var rows: Array[PackedFloat64Array] = []
	var rng_seed := 1
	var dt := 1.0 / 60.0
	while rows.size() < 3000:
		var ps := _make(name, rng_seed)
		rng_seed += 1
		var was := 0.0
		for frame in 1500:
			var move := _is_mover(name)
			if move:
				ps.position.z = -frame * SPEED * dt
				if name.begins_with("ghost"):
					ps.quaternion = Unity.yaw(45.0)
				if frame == 0:
					ps._last_origin = ps.position
			ps.simulate(dt)
			for i in ps.particle_count():
				var age := ps._age[i]
				if age >= dt - 1e-6 and not (frame == 0 and ps.burst_count > 0) or age < 0.0:
					continue
				var v := ps._vel[i]
				var at := ps._pos[i] - v * age
				if ps.velocity_x:
					at = Vector3(ps._trail[i][0].x, ps._trail[i][0].y, ps._trail[i][0].z)
				v -= ps._gravity() * age
				if move:
					at -= ps.position + Vector3(0.0, 0.0, SPEED * age)
				rows.append(PackedFloat64Array([at.x, at.y, -at.z, v.x, v.y, -v.z, ps._size[i],
					rad_to_deg(ps._rot[i] - ps._spin[i] * age), rad_to_deg(ps._spin[i]) if name != "wind" else 0.0,
					ps._col[i].g]))
			was += dt
			if not ps.is_playing() and ps.burst_count > 0:
				break
		ps.free()
	for f in FIELDS.size():
		if name == "wind" and f < 3 and f != 1:
			continue  # zero up to float noise; the velocity curve already moved Unity's first sample
		var a: Array = rows.map(func(r: PackedFloat64Array) -> float: return snappedf(r[f], 0.002))
		var b: Array = reference.map(func(r: Array) -> float: return snappedf(r[f], 0.002))
		var d := _ks(a, b)
		var limit := 1.95 * sqrt(float(a.size() + b.size()) / (a.size() * b.size()))  # p = 0.001
		_check(d < limit, "%s spawn %s: KS %.3f > %.3f" % [name, FIELDS[f], d, limit])


func _ks(a: Array, b: Array) -> float:
	a.sort()
	b.sort()
	var i := 0
	var j := 0
	var d := 0.0
	while i < a.size() and j < b.size():
		var x: float = minf(a[i], b[j])
		while i < a.size() and a[i] <= x + 1e-9:
			i += 1
		while j < b.size() and b[j] <= x + 1e-9:
			j += 1
		d = maxf(d, absf(float(i) / a.size() - float(j) / b.size()))
	return d


func _put(ps: UnityParticles, p: Array) -> void:
	ps._pos.append(Unity.vec(p[0], p[1], p[2]))
	ps._vel.append(Vector3.ZERO)
	ps._size.append(p[3])
	ps._rot.append(deg_to_rad(p[4]))
	ps._age.append(p[5])
	ps._spin.append(0.0)
	ps._col.append(Color.WHITE)


func _size_curve(name: String, samples: Array) -> void:
	var ps := _make(name)
	var worst := 0.0
	for s: Array in samples:
		ps.clear()
		_put(ps, [0, 0, 0, 1, 0, minf(s[0], ps.start_lifetime)])
		worst = maxf(worst, absf(ps.current_size(0) - float(s[1])))
	_check(worst < 0.002, "%s size curve off by %f" % [name, worst])
	ps.free()


## The camera Unity baked the reference geometry with.
func _camera() -> Camera3D:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.transform = Transform3D(Basis(Unity.yaw(20.0)) * Basis(Vector3.RIGHT, deg_to_rad(-40.0)), Vector3(3, 12, 9))
	cam.make_current()
	return cam


func _mesh(name: String, reference: Dictionary) -> void:
	var cam := _camera()
	var ps := _make(name)
	var e: Array = reference.emitter
	var s := ps.scale
	ps.position = Unity.vec(e[0], e[1], e[2])
	if reference.has("quat"):
		var q: Array = reference.quat
		ps.quaternion = Unity.quat(q[0], q[1], q[2], q[3])
	elif e[4] != 0.0:
		ps.quaternion = Unity.yaw(e[4])
	ps.scale = s
	for p: Dictionary in reference.particles:
		_put(ps, p.p)
	ps._draw_particles()
	var corners: PackedVector3Array = ps._mm.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var worst := 0.0
	for i in reference.particles.size():
		var b := ps._buffer.slice(i * (ps._buffer.size() / ps._mm.instance_count))
		var t := Transform3D(Vector3(b[0], b[4], b[8]), Vector3(b[1], b[5], b[9]), Vector3(b[2], b[6], b[10]), Vector3(b[3], b[7], b[11]))
		for v: Array in reference.particles[i].v:
			var target := Unity.vec(v[0], v[1], v[2])
			var best := INF
			for c in corners:
				best = minf(best, (t * c).distance_to(target))
			worst = maxf(worst, best)
	_check(worst < 0.002, "%s geometry off by %f" % [name, worst])
	ps.free()
	cam.free()


func _trail(reference: Dictionary) -> void:
	var cam := _camera()
	var ps := _make("wind")
	var e: Array = reference.emitter
	ps.position = Unity.vec(e[0], e[1], e[2])
	for i in 651:
		ps.simulate(1.0 / 60.0)
	_check(ps.particle_count() == reference.particles.size(), "wind particle count")
	# The four ribbons differ only by age and by the random spawn height, so match by age and compare in x, y - y0 and z.
	var points: Array = reference.v
	for p: Dictionary in reference.particles:
		var mine := -1
		for i in ps.particle_count():
			if absf(ps._age[i] - float(p.p[5])) < 0.002:
				mine = i
		_check(mine >= 0, "wind particle of age %f" % p.p[5])
		if mine < 0:
			continue
		var line := ps.trail_points(mine)
		var head := Unity.vec(p.p[0], p.p[1], p.p[2])
		var lift := head.y - ps._pos[mine].y
		var origin := ps.position
		var worst := 0.0
		var first := -1
		for k in range(0, points.size(), 2):
			var mid := (Unity.vec(points[k][0], points[k][1], points[k][2]) + Unity.vec(points[k + 1][0], points[k + 1][1], points[k + 1][2])) / 2.0 - origin
			if first < 0 and mid.distance_to(head) < 0.001:
				first = k
			if first < 0 or (k > first + 2 and points[k][3] == 0.0):
				if first >= 0:
					break
				continue
			var best := INF
			for j in range(1, line.size()):
				best = minf(best, mid.distance_to(Geometry3D.get_closest_point_to_segment(mid, line[j - 1] + Vector3.UP * lift, line[j] + Vector3.UP * lift)))
			worst = maxf(worst, best)
		_check(first >= 0 and worst < 0.02, "wind ribbon off by %f" % worst)
		_check(absf(ps._trail_alpha(ps._age[mine] / 5.0) - float(points[maxi(first, 0)][4])) < 0.005, "wind ribbon alpha")
	ps.free()
	cam.free()


## Mean current size measured in untouched runs of the real game (menu and match, about 165 fps).
func _steady_state() -> void:
	for row: Array in [["random_particles", 100, 0.09596], ["movement_particles", 15, 0.0940]]:
		var ps := _make(row[0])
		var total := 0.0
		for i in 2000:
			ps.simulate(1.0 / 165.0)
			if i >= 1000:
				var sum := 0.0
				for k in ps.particle_count():
					sum += ps.current_size(k)
				total += sum / ps.particle_count() / 1000.0
		_check(absi(ps.particle_count() - int(row[1])) <= 1, "%s alive in game" % row[0])
		_check(absf(total - row[2]) < 0.002, "%s mean size %f, game %f" % [row[0], total, row[2]])
		ps.free()


func _lifecycle() -> void:
	var ps := _make("coin_particles")
	ps.simulate(0.02)
	_check(ps.particle_count() == 50, "burst on play")
	ps.visible = false
	_check(ps.particle_count() == 0 and not ps.is_playing(), "hiding clears")
	ps.visible = true
	ps.simulate(0.02)
	_check(ps.particle_count() == 50, "showing restarts")
	var parent := Node3D.new()
	root.add_child(parent)
	ps.reparent(parent)
	parent.visible = false
	_check(ps.particle_count() == 0, "hiding the parent clears")
	parent.free()
	var group: Node3D = load("res://effects/highscore_particles.tscn").instantiate()
	root.add_child(group)
	var left: UnityParticles = group.get_node("HighScore Left")
	left.simulate(0.02)
	_check(left.particle_count() == 0, "highscore waits for play()")
	group.play()
	left.simulate(0.02)
	_check(left.particle_count() == 150, "highscore burst")
	group.free()


func _same_as_player() -> void:
	var a: UnityParticles = load("res://effects/movement_particles.tscn").instantiate()
	var b: UnityParticles = load("res://effects/network_movement_particles.tscn").instantiate()
	for p in a.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.usage & PROPERTY_USAGE_STORAGE and not a.get(p.name) is Resource:
			_check(a.get(p.name) == b.get(p.name), "network movement %s differs" % p.name)
	a.free()
	b.free()


func _cost() -> void:
	for name: String in NAMES.slice(0, 5):
		var ps := _make(name)
		for i in 900:
			ps.simulate(1.0 / 165.0)
		var t := Time.get_ticks_usec()
		for i in 1000:
			ps.simulate(1.0 / 165.0)
		print("%s: %d particles, %.3f ms per frame" % [name, ps.particle_count(), (Time.get_ticks_usec() - t) / 1e6])
		ps.free()
