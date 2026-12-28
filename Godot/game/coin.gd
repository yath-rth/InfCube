class_name Coin
extends TriggerBox
## pickableItem.cs (class PowerUpItem in the original). The original never spawns coins: coinChance stays 0 and the
## check is `< 0`. Its trigger tests for layer 10, the player's ScoreCounter.

@export var coin_mesh: Node3D
@export var coin_particles: Node3D

var _touching := {}


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	coin_mesh.quaternion *= Unity.yaw(100.0 * delta)


func _physics_process(_delta: float) -> void:
	if not is_visible_in_tree():
		_touching.clear()
		return
	for t in UnityRuntime.instance.physics.triggers_touching(self):
		if not _touching.has(t):
			_touching[t] = true
			if t.unity_layer == 10:
				_collect()


func _collect() -> void:
	UnityRuntime.set_active(coin_mesh, false)
	if GameManager.instance != null:
		PointsManager.instance.add_coin()
	UnityRuntime.set_active(coin_particles, true)
	await UnityRuntime.instance.wait_for_seconds(self, 1.0)
	UnityRuntime.set_active(coin_mesh, true)
	UnityRuntime.set_active(coin_particles, false)
	if ObjectPooler.instance != null:
		ObjectPooler.instance.return_object(self, 2)
