class_name GameOverPayload
extends RefCounted

var loser_id := ""


static func from_dict(d: Dictionary) -> GameOverPayload:
	var p := GameOverPayload.new()
	p.loser_id = str(d.get("loserId", ""))
	return p
