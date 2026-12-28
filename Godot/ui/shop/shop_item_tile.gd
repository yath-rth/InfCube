class_name ShopItemTile
extends UguiComponent

@export var tile_item_image := NodePath()
@export var tile_text := NodePath()


func setup_tile(item: ShopItem, purchase_item: Callable) -> void:
	var b := rect.component(UguiButton) as UguiButton
	b.clicked.connect(purchase_item.bind(item))
	var img := get_node(tile_item_image) as UguiImage
	if item.item_image:
		img.texture = item.item_image
		img.color = item.item_image_tint
	(get_node(tile_text) as TmpText).text = str(item.item_price)
