class_name UguiMask
extends UguiComponent
## RectMask2D (sprite_mask false) or Mask with the built-in UIMask sprite. UIMask is opaque from 0.88 px inside
## its outline (two sprite pixels per unit), so its stencil is an inset rectangle here; the 5 unit corner arcs
## never touch any content in this game.

@export var sprite_mask := false
@export var padding := Vector4.ZERO  # left, bottom, right, top

const UIMASK_INSET := 0.0


func clip_rect() -> Rect2:
	var s := rect.rect_size.max(Vector2.ZERO)
	if sprite_mask:
		return Rect2(Vector2.ZERO, s).grow(-UIMASK_INSET)
	return Rect2(padding.x, padding.w, s.x - padding.x - padding.z, s.y - padding.y - padding.w)


func _enter_tree() -> void:
	super()
	rect.queue_redraw()
