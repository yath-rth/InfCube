class_name ClientMessage
extends RefCounted
## {"type":…,"roomId":…,"playerId":…,"payload":…}; a missing payload is left out (NullValueHandling.Ignore).

var type: String
var room_id: String
var player_id: String
## object with to_json(), or null
var payload: RefCounted


func _init(p_type: String, p_room_id: String, p_player_id: String, p_payload: RefCounted = null) -> void:
	type = p_type
	room_id = p_room_id
	player_id = p_player_id
	payload = p_payload


func to_json() -> String:
	var s := "{\"type\":%s,\"roomId\":%s,\"playerId\":%s" % [NetJson.string(type), NetJson.string(room_id), NetJson.string(player_id)]
	if payload != null:
		s += ",\"payload\":" + str(payload.call("to_json"))
	return s + "}"
