class_name PowerUp
extends Resource
## PowerUpScriptableObject.cs. The project contains no power-up assets.

@export var power_up_prefab: PackedScene
@export var power_up_name := ""
@export var description := ""
@export var duration := 0.0
## objects with apply_effect(obj) and remove_effect(obj) (ItemEffectBase)
@export var effects: Array[Resource] = []
