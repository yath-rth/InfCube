class_name Tile
extends Node3D
## Tile.cs with its BoxCollider and Rigidbody. The body only exists while the tile is active.

@export var pool_index := 1
@export var faller_layer := 9
@export var counter_layer := 10
@export var ghost := false
@export var unity_layer := 7
@export var collider_size := Vector3.ONE * 1.1656808
## GetComponent<Tile>().enabled is off on the ghost tiles of the scene
@export var component_enabled := true

var body := UnityPhysics.Body.new()


func _init() -> void:
	body.node = self


func _enter_tree() -> void:
	body.layer = unity_layer
	body.size = collider_size
	if not visibility_changed.is_connected(_on_visibility_changed):
		visibility_changed.connect(_on_visibility_changed)


func _ready() -> void:
	_on_visibility_changed()


func _exit_tree() -> void:
	if UnityRuntime.instance != null:
		UnityRuntime.instance.physics.remove_body(body)


func _on_visibility_changed() -> void:
	if UnityRuntime.instance == null:
		return
	if is_visible_in_tree():
		UnityRuntime.instance.physics.add_body(body)
	else:
		UnityRuntime.instance.physics.remove_body(body)


func setfaller_layer(layer: int) -> void:
	faller_layer = layer


func pass_by() -> void:
	var rt := UnityRuntime.instance
	body.use_gravity = true
	rt.physics.set_kinematic(body, false)

	await rt.wait_for_seconds(self, 0.4)
	rt.do_scale(self, Vector3.ZERO, 0.8)
	await rt.wait_for_seconds(self, 0.5)

	body.use_gravity = false
	rt.physics.set_kinematic(body, true)

	if ObjectPooler.instance != null:
		scale = Vector3.ONE
		ObjectPooler.instance.return_object(self, pool_index)


func _on_trigger_enter(other_layer: int) -> void:
	# Unity delivers trigger messages to disabled components too
	if other_layer == faller_layer:
		pass_by()
	if other_layer == counter_layer:
		if not ghost and GameManager.instance != null:
			PointsManager.instance.add_score(1)
