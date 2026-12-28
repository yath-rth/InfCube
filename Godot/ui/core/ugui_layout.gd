class_name UguiLayout
extends UguiComponent
## Base of layout controllers. set_layout returns true when it changed the size of its own rect.


## Self controllers (fitters) run before group controllers, as in LayoutRebuilder.
func order() -> int:
	return 1


func set_layout(_axis: int) -> bool:
	return false


## LayoutUtility.GetPreferredSize for the object `r`.
static func preferred_size(r: UguiRect, axis: int) -> float:
	var v := 0.0
	if r is TmpText and r.graphic_enabled:
		v = r.preferred_width() if axis == 0 else r.preferred_height()
	elif r is UguiImage and r.graphic_enabled:
		v = r.preferred_size()[axis]
	for c in r._layout:
		if c is UguiLayoutGroup and c.component_enabled:
			v = maxf(v, c.total_preferred(axis))
	return v


static func min_size(r: UguiRect, axis: int) -> float:
	var v := 0.0
	for c in r._layout:
		if c is UguiLayoutGroup and c.component_enabled:
			v = maxf(v, c.total_min(axis))
	return v
