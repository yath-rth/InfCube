extends SceneTree
## Compares single tile releases in UnityPhysics with the recorded PhysX motion (tests/golden/g50.csv.gz).
## usage: godot --headless --path Godot -s res://tests/tools/solver_probe.gd -- [tiles to print]


func _initialize() -> void:
	await process_frame
	run()


func run() -> void:
	var show := []
	for a in OS.get_cmdline_user_args():
		show.append(int(a))
	var text := FileAccess.get_file_as_bytes("res://tests/golden/g50.csv.gz").decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var frame := -1
	var frames: Array[Dictionary] = []  # frame -> own tile states that changed
	for line in text.split("\n", false):
		var c := line.split(",")
		if c[0] == "P":
			frame += 1
			frames.append({})
		elif c[0] == "T" and c[1] == "0" and int(c[2]) < 90:
			frames[frame][int(c[2])] = c
	# replay: kinematic tiles are placed as recorded, dynamic ones move by our solver
	var physics := UnityPhysics.new()
	var bodies := {}
	var sum := 0.0
	var vel := 0.0
	var spin := 0.0
	var n := 0
	var age := {}
	for f in frames.size():
		var released := []
		var gone := []
		for k: int in frames[f]:
			var c: PackedStringArray = frames[f][k]
			if not bodies.has(k):
				var t := Node3D.new()
				root.add_child(t)
				t.position = Vector3(float(c[3]), float(c[4]), -float(c[5]))
				t.quaternion = Unity.quat(float(c[6]), float(c[7]), float(c[8]), float(c[9]))
				t.scale = Vector3(1.25, 0.2, 1.25)
				var b := UnityPhysics.Body.new()
				b.node = t
				b.size = Vector3.ONE * 1.1656808
				b.layer = 7
				bodies[k] = b
				physics.add_body(b)
			if c[13] == "0" and bodies[k].kinematic:
				released.append(k)
			if c[14] == "0":
				gone.append(k)
		physics.simulate(0.02)
		for k: int in bodies:
			var b: UnityPhysics.Body = bodies[k]
			if b.kinematic or not frames[f].has(k):
				continue
			var c: PackedStringArray = frames[f][k]
			age[k] = age.get(k, 0) + 1
			var g := Vector3(float(c[3]), float(c[4]), float(c[5]))
			var q := Quaternion(float(c[6]), float(c[7]), float(c[8]), float(c[9]))
			if show.has(k) and age[k] < 14:
				print("%d.%02d  ours %s w %s  unity %s %s" % [k, age[k], b.pos, b.rot, g, q])
			if age[k] == 20 and k > 0:
				sum += b.pos.distance_to(g)
				var prev: PackedStringArray = frames[f - 1][k]
				var gv := (g - Vector3(float(prev[3]), float(prev[4]), float(prev[5]))) / 0.02
				vel += gv.distance_to(b.velocity)
				spin += b.rot.angle_to(q)
				n += 1
				if show.has(-1):
					print("%d at 0.4 s: off by %.3f, velocity ours %s unity %s" % [k, b.pos.distance_to(g), b.velocity, gv])
		for k: int in released:
			var b: UnityPhysics.Body = bodies[k]
			b.use_gravity = true
			physics.set_kinematic(b, false)
		for k: int in gone:
			physics.remove_body(bodies[k])
	print("mean error after 0.4 s: position %.4f, velocity %.4f, rotation %.4f rad (%d tiles)" % [sum / n, vel / n, spin / n, n])
	quit()
