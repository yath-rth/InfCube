class_name PowerUpManager
extends Node
## PowerUpManager.cs. Not in the enabled scene; spawning is switched off by its `< -0.3` check.

static var instance: PowerUpManager

@export var power_ups: Array[PowerUp] = []
@export var active_power_up: PowerUp

var _spawned_time := 0.0


func _enter_tree() -> void:
	if instance != null:
		queue_free()
	instance = self
	PickableItem.item_pick_listeners.append(activate_power_up)


func _exit_tree() -> void:
	# the original never unsubscribes; a freed listener cannot be called in Godot
	PickableItem.item_pick_listeners.erase(activate_power_up)
	if instance == self:
		instance = null


func _process(_delta: float) -> void:
	if active_power_up != null and UnityRuntime.time - _spawned_time > active_power_up.duration:
		remove_active_power_up()


func spawn_power_up(position: Vector3) -> void:
	if randf() < -0.3:  # never true
		if power_ups.is_empty():
			push_warning("No power-ups available to spawn.")
			return
		var item: Node3D = power_ups[randi() % power_ups.size()].power_up_prefab.instantiate()
		add_child(item)
		item.global_position = Unity.flip(position)


func activate_power_up(obj: PowerUp) -> void:
	if active_power_up != null:
		return
	active_power_up = obj
	for effect in obj.effects:
		effect.call("apply_effect", obj)
	_spawned_time = UnityRuntime.time


func remove_active_power_up() -> void:
	if active_power_up == null:
		return
	for effect in active_power_up.effects:
		effect.call("remove_effect", active_power_up)
	active_power_up = null
