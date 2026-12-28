class_name ColorItemFunction
extends ItemEffectBase
## "Change Player Color": writes the item's tint into Player.mat (_BaseColor).

## Called with the colour. The integrator sets this to GameColors.set_player_color.
static var set_player_color := Callable()


func apply_effect(obj: Variant) -> void:
	if obj is ShopItem:
		if set_player_color.is_valid():
			set_player_color.call(obj.item_image_tint)
		else:
			push_warning("ColorItemFunction.set_player_color is not connected")


func remove_effect(_obj: Variant) -> void:
	push_error("NotImplementedException")
