class_name TriggerBox
extends Node3D
## BoxCollider with Is Trigger plus a Rigidbody without gravity (TileFaller, ScoreCounter, Cube, coin).
## Active while visible in the tree, like activeInHierarchy.

@export var size := Vector3.ONE
@export var unity_layer := 0


func _enter_tree() -> void:
	if UnityRuntime.instance != null:
		UnityRuntime.instance.physics.add_trigger(self)


func _exit_tree() -> void:
	if UnityRuntime.instance != null:
		UnityRuntime.instance.physics.remove_trigger(self)
