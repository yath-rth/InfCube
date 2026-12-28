class_name ShopItem
extends Resource
## ShopItemScriptableIObject with its SaveableVariables flattened.

@export var item_image: Texture2D
@export var item_image_tint := Color.WHITE
@export var item_name := ""
@export_multiline var item_description := ""
@export var item_price := 0
@export var item_quantity := 0
@export var is_purchased := false
@export var effects: Array[ItemEffectBase] = []


func to_save() -> Dictionary:
	return {itemPrice = item_price, itemQuantity = item_quantity, isPurchased = is_purchased}


func from_save(d: Dictionary) -> void:
	item_price = int(d.itemPrice)
	item_quantity = int(d.itemQuantity)
	is_purchased = bool(d.isPurchased)
