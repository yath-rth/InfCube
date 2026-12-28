class_name ShopManager
extends UguiComponent
## ShopManager.cs. Start runs once, the first time the shop canvas is shown.
##
## The game side is injected (duck typed), because it belongs to another area:
##   points_manager: `all_coins: int`, `remove_coins(int)`
##   save_manager:   `register_object(obj)`, `load_data_for_object(obj)`, `save_data()`
## Leave them null to get Unity's behaviour without those singletons.

@export var shop_name := "Shop Colors"
@export var all_shop_items: Array[ShopItem] = []
@export var shop_tile: PackedScene
@export var tile_parent := NodePath()
@export var currency_display := NodePath()

static var points_manager: Object
static var save_manager: Object

var id: String:
	get: return shop_name
var player_currency := 0
var items: Array[ShopItem] = []
var _loaded := false
var _cost := 0


func _awake() -> void:
	_start.call_deferred()


func _start() -> void:
	if is_instance_valid(save_manager):
		save_manager.register_object(self)
		save_manager.load_data_for_object(self)
	if not _loaded:
		for it in all_shop_items:
			items.append(it.duplicate())
	if is_instance_valid(points_manager):
		player_currency = points_manager.all_coins
		_show_currency(player_currency)
	var box := get_node(tile_parent) as UguiRect
	for i in all_shop_items.size():
		var tile := shop_tile.instantiate() as UguiRect
		box.add_child(tile)
		(tile.component(ShopItemTile) as ShopItemTile).setup_tile(items[i], purchase_item)


func _show_currency(v: int) -> void:
	(get_node(currency_display) as TmpText).text = "%04d" % v


func purchase_item(item: ShopItem) -> void:
	if not is_instance_valid(points_manager):
		push_error("NullReferenceException: PointsManager.instance")
		return
	player_currency = points_manager.all_coins
	if item.item_quantity <= 0:
		if item.is_purchased:
			for e in item.effects:
				e.apply_effect(item)
		return
	if item.item_price <= player_currency:
		item.is_purchased = true
		_cost = item.item_price
		item.item_quantity -= 1
		for e in item.effects:
			e.apply_effect(item)
	# Kept from Unity: a purchase that fails still removes the cost of the previous successful one.
	points_manager.remove_coins(_cost)
	_show_currency(points_manager.all_coins)
	if is_instance_valid(save_manager):
		save_manager.save_data()


## ISaveFuncs
func load_data(data: Variant) -> void:
	if data is Dictionary and data.get("shopItems") is Array:
		items = []
		for i in mini(data.shopItems.size(), all_shop_items.size()):
			var it := all_shop_items[i].duplicate() as ShopItem
			it.from_save(data.shopItems[i])
			items.append(it)
		_loaded = true


func save_data() -> Dictionary:
	return {shopItems = items.map(func(i: ShopItem) -> Dictionary: return i.to_save())}
