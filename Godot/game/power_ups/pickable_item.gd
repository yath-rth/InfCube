class_name PickableItem
extends TriggerBox
## The class `pickableItem` (in PowerUpItem.cs): a spinning pickup. Not used by any scene or prefab.

## `static event pickAction OnItemPick`
static var item_pick_listeners: Array[Callable] = []

@export var obj: PowerUp
@export var layers := 0

var _touching := {}


func _process(_delta: float) -> void:
	var e := Vector3(80.0, 100.0, 50.0) * UnityRuntime.delta_time
	# Transform.Rotate: z, then x, then y, in local space
	quaternion *= _euler(e)


## Quaternion.Euler(degrees) converted to Godot's axes
static func _euler(deg: Vector3) -> Quaternion:
	var r := deg * (PI / 180.0)
	var q := Quaternion(Vector3.UP, r.y) * Quaternion(Vector3.RIGHT, r.x) * Quaternion(Vector3.BACK, r.z)
	return Unity.quat(q.x, q.y, q.z, q.w)


func _physics_process(_delta: float) -> void:
	for t in UnityRuntime.instance.physics.triggers_touching(self):
		if _touching.has(t):
			continue
		_touching[t] = true
		if t.unity_layer == layers:
			for listener: Callable in item_pick_listeners.duplicate():
				listener.call(obj)
			queue_free()
			return
