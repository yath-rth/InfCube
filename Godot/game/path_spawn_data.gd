class_name PathSpawnData
extends RefCounted
## One saved path segment: side -1 (straight start), 0 or 1.

var side: int
var count: int


func _init(p_side: int, p_count: int) -> void:
	side = p_side
	count = p_count
