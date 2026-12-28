class_name Unity
## Unity (left handed, +Z forward) <-> Godot (right handed, -Z forward) conversion.
## The Godot world is the Unity world mirrored in Z. Values on the wire and in saves stay in Unity space.


static func vec(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, -z)


static func flip(v: Vector3) -> Vector3:
	return Vector3(v.x, v.y, -v.z)


static func quat(x: float, y: float, z: float, w: float) -> Quaternion:
	return Quaternion(-x, -y, z, w).normalized()


## Unity Quaternion.Euler(0, degrees, 0)
static func yaw(degrees: float) -> Quaternion:
	return Quaternion(Vector3.UP, -deg_to_rad(degrees))
