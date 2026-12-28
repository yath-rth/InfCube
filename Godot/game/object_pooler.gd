class_name ObjectPooler
extends Node3D
## ObjectPooler.cs, including two oddities of the original: an object instantiated because the pool ran dry is put
## in the queue while it is in use, and return_object() takes a 1-based index while get_object() is 0-based.

static var instance: ObjectPooler

## pool index -> [start size, prefab]
@export var start_sizes: Array[int] = [200, 10]
@export var prefabs: Array[PackedScene] = []

var pools: Array[Array] = []


func _enter_tree() -> void:
	instance = self


func _ready() -> void:
	for i in prefabs.size():
		pools.append([])
		for n in start_sizes[i]:
			var obj := _instantiate(i)
			pools[i].push_back(obj)
			UnityRuntime.set_active(obj, false)


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _instantiate(i: int) -> Node3D:
	var obj: Node3D = prefabs[i].instantiate()
	add_child(obj)
	return obj


func get_object(i: int) -> Node3D:
	if pools[i].size() > 0:
		var obj: Node3D = pools[i].pop_front()
		UnityRuntime.set_active(obj, true)
		return obj
	var fresh := _instantiate(i)
	pools[i].push_back(fresh)
	return fresh


func return_object(obj: Node3D, i: int) -> void:
	i -= 1
	pools[i].push_back(obj)
	UnityRuntime.set_active(obj, false)
