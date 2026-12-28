class_name OnCollision
extends Node
## onCollision.cs. In the scene it only sits on the inactive Ghost, calling PlayerGhost.logTile, which does not exist.

signal collided

@export_flags_3d_physics var layers := 0


func on_trigger_enter(other_layer: int) -> void:
	if (layers >> other_layer) & 1:
		collided.emit()
