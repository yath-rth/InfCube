class_name UnityPhysics
extends RefCounted
## The slice of PhysX the game relies on, working in Unity space:
##  - trigger enter events between trigger boxes and tiles (box against box, once per overlap)
##  - Physics.Raycast straight down
##  - tiles that turn from kinematic to dynamic: gravity, damping, and contacts with neighbouring tiles
##
## Why not Godot's physics: tiles overlap their neighbours by about 0.2 units, so the moment one becomes dynamic
## PhysX shoves it out and it tumbles away sideways. That fling is what the player sees behind the cube, and Jolt
## and Godot Physics resolve overlaps differently (and neither supports scaled bodies, which the shrink tween needs).
## The solver follows PhysX 4.1's PGS contact solver with Unity's project settings.
## Poses are only read at the start of simulate(), like Unity with Auto Sync Transforms off.

const GRAVITY := -9.81
const POSITION_ITERATIONS := 6
const VELOCITY_ITERATIONS := 1
## PhysX solves friction in the last three position iterations and in the velocity iterations
const FRICTION_ITERATIONS := 3
const ANGULAR_DAMPING := 0.05
const MAX_DEPENETRATION_VELOCITY := 10.0
const BIAS_COEFFICIENT := 0.8
const FRICTION := 0.6
## Default Contact Offset 0.01 on both shapes
const CONTACT_DISTANCE := 0.02
## DynamicsManager.asset layer collision matrix; every layer not listed collides with everything
const LAYER_MASK := {
	6: 0x87FF, 7: 0x87FF, 8: 0x87FF, 9: 0x87FF, 10: 0x8FFF, 11: 0xFC3F, 12: 0xF83F, 13: 0xF83F, 14: 0xF83F,
}

var _bodies: Array[Body] = []
var _triggers: Array[TriggerBox] = []
## trigger -> { body: true } for pairs that overlapped in the last step
var _overlaps := {}


class Body:
	var node: Node3D
	var layer := 0
	var size := Vector3.ONE
	var kinematic := true
	var use_gravity := false
	var velocity := Vector3.ZERO
	var angular := Vector3.ZERO
	# pose as PhysX knows it (Unity space)
	var pos := Vector3.ZERO
	var rot := Quaternion.IDENTITY
	var axes := Basis.IDENTITY
	var half := Vector3.ONE
	var order := 0
	var inv_inertia := Vector3.ZERO

	func read_pose() -> void:
		pos = Unity.flip(node.global_position)
		var q := node.quaternion
		rot = Quaternion(-q.x, -q.y, q.z, q.w)
		axes = Basis(rot)
		half = size * node.scale.abs() * 0.5

	func inv_mass() -> float:
		return 0.0 if kinematic else 1.0

	## world inverse inertia times v, for a solid box of mass 1
	func apply_inv_inertia(v: Vector3) -> Vector3:
		if kinematic:
			return Vector3.ZERO
		return axes * (inv_inertia * (v * axes))

	func update_inertia() -> void:
		var d := half * half * (4.0 / 12.0)
		inv_inertia = Vector3(1.0 / (d.y + d.z), 1.0 / (d.x + d.z), 1.0 / (d.x + d.y))


var _order := 0


## The object was activated: its collider exists from now on, at the pose it has right now.
func add_body(b: Body) -> void:
	if not _bodies.has(b):
		_bodies.append(b)
	b.read_pose()


func remove_body(b: Body) -> void:
	_bodies.erase(b)
	for pairs: Dictionary in _overlaps.values():
		pairs.erase(b)


func set_kinematic(b: Body, kinematic: bool) -> void:
	if b.kinematic == kinematic:
		return
	b.kinematic = kinematic
	b.velocity = Vector3.ZERO
	b.angular = Vector3.ZERO
	_order += 1
	b.order = _order
	# PhysX re-filters the shape's pairs, so Unity sends OnTriggerEnter again on the next step for every
	# trigger that still overlaps. Tile.pass_by therefore runs twice per tile in the original.
	for pairs: Dictionary in _overlaps.values():
		pairs.erase(b)


func add_trigger(t: TriggerBox) -> void:
	_triggers.append(t)


func remove_trigger(t: TriggerBox) -> void:
	_triggers.erase(t)
	_overlaps.erase(t)


static func layers_collide(a: int, b: int) -> bool:
	return (int(LAYER_MASK.get(a, 0xFFFF)) >> b) & 1 == 1


## Physics.Raycast(origin, Vector3.down, distance, mask). A ray that starts inside a box does not hit it.
func raycast_down(origin: Vector3, distance: float, mask: int) -> bool:
	for b in _bodies:
		if (mask >> b.layer) & 1 == 0:
			continue
		var rel := origin - b.pos
		if rel.x * rel.x + rel.z * rel.z > b.half.length_squared():
			continue
		var o := rel * b.axes
		var d := Vector3.DOWN * b.axes
		var t_in := -INF
		var t_out := INF
		for i in 3:
			if absf(d[i]) < 1e-9:
				if absf(o[i]) > b.half[i]:
					t_in = INF
				continue
			var t1 := (-b.half[i] - o[i]) / d[i]
			var t2 := (b.half[i] - o[i]) / d[i]
			t_in = maxf(t_in, minf(t1, t2))
			t_out = minf(t_out, maxf(t1, t2))
		if t_in <= t_out and t_in >= 0.0 and t_in <= distance:
			return true
	return false


## Other active trigger boxes that overlap this one
func triggers_touching(box: TriggerBox) -> Array[TriggerBox]:
	var out: Array[TriggerBox] = []
	var a := _trigger_pose(box)
	for t in _triggers:
		if t == box or not t.is_visible_in_tree() or not layers_collide(t.unity_layer, box.unity_layer):
			continue
		var b := _trigger_pose(t)
		if _boxes_overlap(a[0], a[1], a[2], b[0], b[1], b[2]):
			out.append(t)
	return out


static func _trigger_pose(t: TriggerBox) -> Array:
	var g := t.global_transform
	var q := g.basis.orthonormalized().get_rotation_quaternion()
	return [Unity.flip(g.origin), Basis(Quaternion(-q.x, -q.y, q.z, q.w)), t.size * g.basis.get_scale().abs() * 0.5]


func simulate(dt: float) -> void:
	for b in _bodies:
		b.read_pose()
	var entered := _find_triggers()
	_step_dynamics(dt)
	for e: Array in entered:
		var b: Body = e[0]
		if _bodies.has(b):
			b.node.call("_on_trigger_enter", e[1])


func _find_triggers() -> Array:
	var entered := []
	for t in _triggers:
		if not t.is_visible_in_tree():
			_overlaps.erase(t)
			continue
		var before: Dictionary = _overlaps.get(t, {})
		var now := {}
		var pose := _trigger_pose(t)
		for b in _bodies:
			if not layers_collide(t.unity_layer, b.layer):
				continue
			if not _boxes_overlap(pose[0], pose[1], pose[2], b.pos, b.axes, b.half):
				continue
			now[b] = true
			if not before.has(b):
				entered.append([b, t.unity_layer])
		_overlaps[t] = now
	return entered


static func _boxes_overlap(pa: Vector3, a: Basis, ha: Vector3, pb: Vector3, b: Basis, hb: Vector3) -> bool:
	var d := pb - pa
	if d.length_squared() > (ha.length() + hb.length()) ** 2:
		return false
	for i in 3:
		if absf(d.dot(a[i])) > ha[i] + _radius(b, hb, a[i]):
			return false
		if absf(d.dot(b[i])) > hb[i] + _radius(a, ha, b[i]):
			return false
	for i in 3:
		for j in 3:
			var n := a[i].cross(b[j])
			if n.length_squared() < 1e-6:
				continue
			if absf(d.dot(n)) > _radius(a, ha, n) + _radius(b, hb, n):
				return false
	return true


static func _radius(axes: Basis, half: Vector3, n: Vector3) -> float:
	return absf(axes.x.dot(n)) * half.x + absf(axes.y.dot(n)) * half.y + absf(axes.z.dot(n)) * half.z


# ── Dynamics ──

class Contact:
	var normal: Vector3
	var ra: Vector3
	var rb: Vector3
	var ra_x_n: Vector3
	var rb_x_n: Vector3
	var ang_a: Vector3
	var ang_b: Vector3
	var vel_mult := 0.0
	var biased := 0.0
	var unbiased := 0.0
	var applied := 0.0


class Manifold:
	var a: Body  # always dynamic
	var b: Body
	var points: Array[Contact] = []
	var friction: Array[Contact] = []


func _step_dynamics(dt: float) -> void:
	var dynamic: Array[Body] = []
	for b in _bodies:
		if not b.kinematic:
			dynamic.append(b)
	if dynamic.is_empty():
		return
	dynamic.sort_custom(func(x: Body, y: Body) -> bool: return x.order < y.order)
	for b in dynamic:
		if b.use_gravity:
			b.velocity.y += GRAVITY * dt
		b.angular *= 1.0 - ANGULAR_DAMPING * dt
		b.update_inertia()
	var manifolds: Array[Manifold] = []
	for a in dynamic:
		for b in _bodies:
			if b == a or (not b.kinematic and b.order < a.order):
				continue
			var reach := a.half.length() + b.half.length() + CONTACT_DISTANCE
			if absf(a.pos.y - b.pos.y) > reach or a.pos.distance_squared_to(b.pos) > reach * reach:
				continue
			if not layers_collide(a.layer, b.layer):
				continue
			var m := _collide(a, b, dt)
			if m != null:
				manifolds.append(m)
	if not manifolds.is_empty():
		for i in POSITION_ITERATIONS:
			for m in manifolds:
				_solve(m, true, POSITION_ITERATIONS - i <= FRICTION_ITERATIONS)
	for b in dynamic:
		b.pos += b.velocity * dt
		b.rot = _integrate(b.rot, b.angular, dt)
	for i in VELOCITY_ITERATIONS:
		for m in manifolds:
			_solve(m, false, true)
	for b in dynamic:
		b.node.global_position = Unity.flip(b.pos)
		b.node.quaternion = Unity.quat(b.rot.x, b.rot.y, b.rot.z, b.rot.w)


static func _integrate(q: Quaternion, w: Vector3, dt: float) -> Quaternion:
	var angle := w.length() * dt
	if angle < 1e-9:
		return q
	return (Quaternion(w.normalized(), angle) * q).normalized()


static func _solve(m: Manifold, position: bool, do_friction: bool) -> void:
	var a := m.a
	var b := m.b
	var ma := 1.0
	var mb := b.inv_mass()
	var total := 0.0
	for c in m.points:
		var vn := a.velocity.dot(c.normal) + a.angular.dot(c.ra_x_n) - b.velocity.dot(c.normal) - b.angular.dot(c.rb_x_n)
		var f := maxf((c.biased if position else c.unbiased) - vn * c.vel_mult, -c.applied)
		c.applied += f
		total += c.applied
		_apply(a, b, c, f, ma, mb)
	if not do_friction:
		return
	var limit := total * FRICTION
	for c in m.friction:
		var vt := a.velocity.dot(c.normal) + a.angular.dot(c.ra_x_n) - b.velocity.dot(c.normal) - b.angular.dot(c.rb_x_n)
		var wanted := clampf(c.applied - vt * c.vel_mult, -limit, limit)
		var f := wanted - c.applied
		c.applied = wanted
		_apply(a, b, c, f, ma, mb)


static func _apply(a: Body, b: Body, c: Contact, f: float, ma: float, mb: float) -> void:
	a.velocity += c.normal * (f * ma)
	a.angular += c.ang_a * f
	if mb > 0.0:
		b.velocity -= c.normal * (f * mb)
		b.angular -= c.ang_b * f


static func _row(a: Body, b: Body, point: Vector3, n: Vector3) -> Contact:
	var c := Contact.new()
	c.normal = n
	c.ra = point - a.pos
	c.rb = point - b.pos
	c.ra_x_n = c.ra.cross(n)
	c.rb_x_n = c.rb.cross(n)
	c.ang_a = a.apply_inv_inertia(c.ra_x_n)
	c.ang_b = b.apply_inv_inertia(c.rb_x_n)
	var response := 1.0 + b.inv_mass() + c.ra_x_n.dot(c.ang_a) + c.rb_x_n.dot(c.ang_b)
	c.vel_mult = 1.0 / response
	return c


func _collide(a: Body, b: Body, dt: float) -> Manifold:
	var hit := BoxContacts.generate(a.pos, a.axes, a.half, b.pos, b.axes, b.half, CONTACT_DISTANCE)
	if hit.is_empty():
		return null
	var n: Vector3 = hit[0]
	var m := Manifold.new()
	m.a = a
	m.b = b
	for p: Vector4 in hit.slice(1):
		var c := _row(a, b, Vector3(p.x, p.y, p.z), n)
		var bias: float
		if p.w > 0.0:
			bias = p.w / dt
		else:
			bias = maxf(-MAX_DEPENETRATION_VELOCITY, p.w * BIAS_COEFFICIENT / dt)
		c.biased = -bias * c.vel_mult
		c.unbiased = -maxf(bias, 0.0) * c.vel_mult
		m.points.append(c)
	_add_friction(m, n)
	return m


static func _add_friction(m: Manifold, n: Vector3) -> void:
	# up to two anchors per patch: the pair of contacts found farthest apart
	var anchors: Array[Vector3] = []
	for c in m.points:
		var p := c.ra + m.a.pos
		if anchors.size() < 2:
			anchors.append(p)
			continue
		var d0 := p.distance_squared_to(anchors[0])
		var d1 := p.distance_squared_to(anchors[1])
		var d := anchors[0].distance_squared_to(anchors[1])
		if d0 > d1:
			if d0 > d:
				anchors[1] = p
		elif d1 > d:
			anchors[0] = p
	var v := m.a.velocity - m.b.velocity
	var t0 := v - n * v.dot(n)
	if t0.length_squared() > 1e-8:
		t0 = t0.normalized()
	elif absf(n.x) < 0.70710678:
		t0 = Vector3(0, -n.z, n.y).normalized()
	else:
		t0 = Vector3(-n.y, n.x, 0).normalized()
	var t1 := n.cross(t0)
	for p in anchors:
		m.friction.append(_row(m.a, m.b, p, t0))
		m.friction.append(_row(m.a, m.b, p, t1))
