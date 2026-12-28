class_name IncreaseSize
extends ItemEffectBase
## "Upgrade Item Effects/Increase Size". Its asset is not used by the scene.

@export var size_increase_amount := 0.5


func apply_effect(obj: Variant) -> void:
	if obj is UpgradeItem and PathSpawner.instance != null:
		PathSpawner.instance.tile_size += size_increase_amount
