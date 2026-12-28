class_name UpgradeItem
extends Resource

@export var item_image: Texture2D
@export var item_name := ""
@export_multiline var item_description := ""
@export var item_quantity := 1
@export var is_purchased := false
@export var effects: Array[ItemEffectBase] = []
