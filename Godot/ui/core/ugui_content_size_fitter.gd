class_name UguiContentSizeFitter
extends UguiLayout

enum Fit { UNCONSTRAINED, MIN_SIZE, PREFERRED_SIZE }
@export var horizontal_fit := Fit.UNCONSTRAINED
@export var vertical_fit := Fit.UNCONSTRAINED


func order() -> int:
	return 0


func set_layout(axis: int) -> bool:
	var fit := horizontal_fit if axis == 0 else vertical_fit
	if fit == Fit.UNCONSTRAINED:
		return false
	var s := UguiLayout.min_size(rect, axis)
	if fit == Fit.PREFERRED_SIZE:
		s = maxf(s, UguiLayout.preferred_size(rect, axis))
	# RectTransform.SetSizeWithCurrentAnchors
	var sd := rect.size_delta
	sd[axis] = s - rect.parent_size()[axis] * (rect.anchor_max_u[axis] - rect.anchor_min_u[axis])
	if sd == rect.size_delta:
		return false
	rect.size_delta = sd
	return true
