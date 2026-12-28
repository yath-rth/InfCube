class_name UpdatePayload
extends RefCounted

var players: Array[PlayerState] = []
var speed := 0.0


static func from_dict(d: Dictionary) -> UpdatePayload:
	var u := UpdatePayload.new()
	for p: Dictionary in d.get("players", []):
		u.players.append(PlayerState.from_dict(p))
	u.speed = float(d.get("speed", 0.0))
	return u
