class_name DecreaseSpeed
extends ItemEffectBase
## "Upgrade Item Effects/Decrease Speed". The original's body is commented out, so applying it does nothing.

@export var speed_decrease_amount := 0.5


func remove_effect(_obj: Variant) -> void:
	push_error("NotImplementedException")
