class_name PathInfo
extends RefCounted
## `count` tiles towards `side`: 0 is +x, 1 is -x (Unity space, own path).

var side: int
var count: int


func _init(p_side := 0, p_count := 0) -> void:
	side = p_side
	count = p_count


static func list_from(value: Variant) -> Array[PathInfo]:
	var out: Array[PathInfo] = []
	if value is Array:
		for e: Dictionary in value:
			out.append(PathInfo.new(int(e.get("side", 0)), int(e.get("count", 0))))
	return out
