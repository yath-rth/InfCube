class_name WelcomePayload
extends RefCounted

var player_id := ""
var other_id := ""
## sent by the server, not used by the original client
var spawn := Vector3.ZERO
var path: Array[PathInfo] = []
var start_speed := 0.0


static func from_dict(d: Dictionary) -> WelcomePayload:
	var w := WelcomePayload.new()
	w.player_id = str(d.get("playerId", ""))
	w.other_id = str(d.get("otherId", ""))
	w.spawn = PlayerState.vec(d.get("spawnPosition"))
	w.path = PathInfo.list_from(d.get("path"))
	w.start_speed = float(d.get("startSpeed", 0.0))
	return w
