class_name PlayerState
extends RefCounted

var session_id := ""
var player_id := ""
var position := Vector3.ZERO
var direction := Vector3.ZERO


static func from_dict(d: Dictionary) -> PlayerState:
	var p := PlayerState.new()
	p.session_id = str(d.get("sessionId", ""))
	p.player_id = str(d.get("playerId", ""))
	p.position = vec(d.get("position"))
	p.direction = vec(d.get("direction"))
	return p


static func vec(v: Variant) -> Vector3:
	if not v is Dictionary:
		return Vector3.ZERO
	return Vector3(float(v.get("x", 0.0)), float(v.get("y", 0.0)), float(v.get("z", 0.0)))
