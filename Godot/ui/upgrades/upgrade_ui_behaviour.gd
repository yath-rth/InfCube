class_name UpgradeUiBehaviour
extends UguiComponent

@export var upgrade_ui_tile: PackedScene
@export var tile_parent := NodePath()
@export var randomize_items := false
@export var count := 0


func _on_enable() -> void:
	var m := UpgradeManager.instance
	if m == null:
		push_error("UpgradeManager instance is not found. Please ensure it is initialized before UpgradeUiBehaviour.")
		return
	for i in (count if randomize_items else m.all_upgrade_items.size()):
		var it := m.all_upgrade_items[randi() % m.all_upgrade_items.size() if randomize_items else i]
		var tile := upgrade_ui_tile.instantiate() as UguiRect
		get_node(tile_parent).add_child(tile)
		if it:
			(tile.component(UpgradeItemTile) as UpgradeItemTile).setup_tile(it, m.purchase_item)
	Engine.time_scale = 0.0


func _on_disable() -> void:
	for c in get_node(tile_parent).get_children():
		if c is UguiRect:
			c.queue_free()
