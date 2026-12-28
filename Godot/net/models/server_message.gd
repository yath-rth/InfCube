class_name ServerMessage
extends RefCounted

var type := ""
var room_id := ""
var timestamp := 0
var payload := {}


## null if the text is not a JSON object
static func parse(text: String) -> ServerMessage:
	var d: Variant = JSON.parse_string(text)
	if not d is Dictionary:
		return null
	var m := ServerMessage.new()
	m.type = str(d.get("type", ""))
	m.room_id = str(d.get("roomId", ""))
	m.timestamp = int(d.get("timestamp", 0))
	if d.get("payload") is Dictionary:
		m.payload = d["payload"]
	return m
