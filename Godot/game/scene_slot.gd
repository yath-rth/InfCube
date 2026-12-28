class_name SceneSlot
extends Node3D
## Instances a scene of another area if it exists, so this area also runs on its own (tests).
## Direct instances work in its place everywhere: see resolve().

@export_file("*.tscn") var scene_path := ""

var instance_node: Node3D


func _enter_tree() -> void:
	if instance_node == null and ResourceLoader.exists(scene_path):
		instance_node = (load(scene_path) as PackedScene).instantiate()
		add_child(instance_node)


## The instanced node of a slot, or the node itself
static func resolve(node: Node3D) -> Node3D:
	return (node as SceneSlot).instance_node if node is SceneSlot else node
