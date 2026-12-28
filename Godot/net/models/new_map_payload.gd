class_name NewMapPayload
extends RefCounted

var extension: Array[PathInfo] = []


static func from_dict(d: Dictionary) -> NewMapPayload:
	var p := NewMapPayload.new()
	p.extension = PathInfo.list_from(d.get("extension"))
	return p
