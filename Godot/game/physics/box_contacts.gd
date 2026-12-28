class_name BoxContacts
## Box against box contact points (separating axis test, then face clipping), at most four per pair.


## Returns [] or [normal from b towards a, Vector4(point, separation), ...].
static func generate(pa: Vector3, a: Basis, ha: Vector3, pb: Vector3, b: Basis, hb: Vector3, max_distance: float) -> Array:
	var d := pa - pb
	var best := -INF
	var axis := Vector3.ZERO
	var kind := 0  # 0: face of a, 1: face of b, 2: edges
	for i in 3:
		var s := _separation(d, a[i], a, ha, b, hb)
		if s > max_distance:
			return []
		if s > best + 1e-5:
			best = s
			axis = a[i]
			kind = 0
	for i in 3:
		var s := _separation(d, b[i], a, ha, b, hb)
		if s > max_distance:
			return []
		if s > best + 1e-5:
			best = s
			axis = b[i]
			kind = 1
	for i in 3:
		for j in 3:
			var n := a[i].cross(b[j])
			var l := n.length()
			if l < 1e-3:
				continue
			n /= l
			var s := _separation(d, n, a, ha, b, hb)
			if s > max_distance:
				return []
			if s > best + 0.01:
				best = s
				axis = n
				kind = 2
	if d.dot(axis) < 0.0:
		axis = -axis
	if kind == 2:
		var qa := _support_edge(pa, a, ha, -axis)
		var qb := _support_edge(pb, b, hb, axis)
		var pts := Geometry3D.get_closest_points_between_segments(qa[0], qa[1], qb[0], qb[1])
		var p := pts[1]
		return [axis, Vector4(p.x, p.y, p.z, (pts[0] - pts[1]).dot(axis))]
	# reference face on b (or a), incident face on the other box
	var points: Array[Vector4]
	if kind < 2:
		kind = _reference(kind, axis, a, b)
	if kind == 1:
		points = _clip(pb, b, hb, axis, pa, a, ha, max_distance)
	else:
		points = _clip(pa, a, ha, -axis, pb, b, hb, max_distance)
	if points.is_empty():
		return []
	var out: Array = [axis]
	out.append_array(_reduce(points))
	return out


## When both boxes have a face square to the axis, the other box's face is the reference (closest to PhysX)
static func _reference(kind: int, axis: Vector3, a: Basis, b: Basis) -> int:
	for i in 3:
		if absf((b if kind == 0 else a)[i].dot(axis)) > 0.99999:
			return 1 - kind
	return kind


static func _separation(d: Vector3, n: Vector3, a: Basis, ha: Vector3, b: Basis, hb: Vector3) -> float:
	return absf(d.dot(n)) - UnityPhysics._radius(a, ha, n) - UnityPhysics._radius(b, hb, n)


static func _support_edge(p: Vector3, axes: Basis, h: Vector3, dir: Vector3) -> Array[Vector3]:
	# the edge runs along the axis most perpendicular to dir
	var k := 0
	for i in 3:
		if absf(axes[i].dot(dir)) < absf(axes[k].dot(dir)):
			k = i
	var c := p
	for i in 3:
		if i != k:
			c += axes[i] * (h[i] * signf(axes[i].dot(dir)))
	return [c - axes[k] * h[k], c + axes[k] * h[k]]


static func _clip(rp: Vector3, r: Basis, rh: Vector3, n: Vector3, ip: Vector3, inc: Basis, ih: Vector3, max_distance: float) -> Array[Vector4]:
	var f := 0
	var g := 0
	for i in 3:
		if absf(r[i].dot(n)) > absf(r[f].dot(n)):
			f = i
		if absf(inc[i].dot(n)) > absf(inc[g].dot(n)):
			g = i
	var u := (f + 1) % 3
	var v := (f + 2) % 3
	var gs := -signf(inc[g].dot(n))
	var center := ip + inc[g] * (ih[g] * gs)
	var e0 := inc[(g + 1) % 3] * ih[(g + 1) % 3]
	var e1 := inc[(g + 2) % 3] * ih[(g + 2) % 3]
	# polygon in the reference face's frame: (u, v, distance along n)
	var poly: Array[Vector3] = []
	for c: Vector3 in [center + e0 + e1, center - e0 + e1, center - e0 - e1, center + e0 - e1]:
		var q := c - rp
		poly.append(Vector3(q.dot(r[u]), q.dot(r[v]), q.dot(n) - rh[f]))
	for side: Vector3 in [Vector3(1, 0, rh[u]), Vector3(-1, 0, rh[u]), Vector3(0, 1, rh[v]), Vector3(0, -1, rh[v])]:
		var next: Array[Vector3] = []
		for i in poly.size():
			var p := poly[i]
			var q := poly[(i + 1) % poly.size()]
			var dp := p.x * side.x + p.y * side.y - side.z
			var dq := q.x * side.x + q.y * side.y - side.z
			if dp <= 0.0:
				next.append(p)
			if (dp < 0.0 and dq > 0.0) or (dp > 0.0 and dq < 0.0):
				next.append(p.lerp(q, dp / (dp - dq)))
		poly = next
	var out: Array[Vector4] = []
	for p in poly:
		if p.z <= max_distance:
			var w := rp + r[u] * p.x + r[v] * p.y + n * (rh[f] + p.z)
			out.append(Vector4(w.x, w.y, w.z, p.z))
	return out


## Deepest point, the farthest from it, then the farthest on either side of that line.
static func _reduce(points: Array[Vector4]) -> Array[Vector4]:
	if points.size() <= 4:
		return points
	var p0 := points[0]
	for p in points:
		if p.w < p0.w:
			p0 = p
	var p1 := p0
	var far := -1.0
	for p in points:
		var dd := _xyz(p).distance_squared_to(_xyz(p0))
		if dd > far:
			far = dd
			p1 = p
	var line := (_xyz(p1) - _xyz(p0)).normalized()
	var p2 := p0
	far = -1.0
	for p in points:
		var o := _xyz(p) - _xyz(p0)
		var dd := (o - line * o.dot(line)).length_squared()
		if dd > far:
			far = dd
			p2 = p
	var side2 := _xyz(p2) - _xyz(p0)
	side2 -= line * side2.dot(line)
	var p3 := p2
	var low := 0.0
	for p in points:
		var dd := (_xyz(p) - _xyz(p0)).dot(side2)
		if dd < low:
			low = dd
			p3 = p
	var out: Array[Vector4] = [p0, p1, p2]
	if p3 != p2:
		out.append(p3)
	return out


static func _xyz(p: Vector4) -> Vector3:
	return Vector3(p.x, p.y, p.z)
