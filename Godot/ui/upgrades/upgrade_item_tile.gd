class_name UpgradeItemTile
extends UguiComponent

@export var tile_item_image := NodePath()
@export var tile_name_text := NodePath()


func setup_tile(item: UpgradeItem, purchase_item: Callable) -> void:
	(rect.component(UguiButton) as UguiButton).clicked.connect(purchase_item.bind(item))
	if item.item_image:
		(get_node(tile_item_image) as UguiImage).texture = item.item_image
	else:
		push_error("Image component or item image is null for tile at index ")
	(get_node(tile_name_text) as TmpText).text = item.item_name
