class_name PositionPayload
extends RefCounted

var position: Vector3


func _init(p_position: Vector3) -> void:
	position = p_position


func to_json() -> String:
	return "{\"x\":%s,\"y\":%s,\"z\":%s}" % [NetJson.number(position.x), NetJson.number(position.y), NetJson.number(position.z)]
