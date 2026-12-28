class_name InputPayload
extends RefCounted
## A turn. `side` on the wire: auto turn sends 0 for -1 and 1 for 1; Player.turn() sends -1 or 1.

var side: int
var tile_count: int
var pos_x: float
var pos_z: float


func _init(p_side: int, p_tile_count: int, pos: Vector3) -> void:
	side = p_side
	tile_count = p_tile_count
	pos_x = pos.x
	pos_z = pos.z


static func from_dict(d: Dictionary) -> InputPayload:
	return InputPayload.new(int(d.get("side", 0)), int(d.get("tileCount", 0)),
		Vector3(float(d.get("posX", 0.0)), 0, float(d.get("posZ", 0.0))))


func to_json() -> String:
	return "{\"side\":%d,\"tileCount\":%d,\"posX\":%s,\"posZ\":%s}" % [side, tile_count, NetJson.number(pos_x), NetJson.number(pos_z)]
