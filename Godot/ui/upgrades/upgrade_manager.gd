class_name UpgradeManager
extends Node
## UpgradeManager.cs (not in the enabled scene).

static var instance: UpgradeManager

@export var all_upgrade_items: Array[UpgradeItem] = []
@export var threshold := 10
var upgrade_ui: UguiRect
## Returns PointsManager.score.
var score_source := Callable()
var _last_recorded := 0


func _enter_tree() -> void:
	if instance == null:
		instance = self
	else:
		queue_free()


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _process(_dt: float) -> void:
	if score_source.is_valid():
		var s: int = score_source.call()
		if s - _last_recorded >= threshold:
			_last_recorded = s
			if upgrade_ui:
				upgrade_ui.visible = true


func purchase_item(item: UpgradeItem) -> void:
	if item.item_quantity <= 0 or item.is_purchased:
		return
	item.is_purchased = true
	for e in item.effects:
		e.apply_effect(item)
	Engine.time_scale = 1.0
	if upgrade_ui:
		upgrade_ui.visible = false
