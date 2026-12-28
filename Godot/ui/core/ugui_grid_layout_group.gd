class_name UguiGridLayoutGroup
extends UguiLayoutGroup
## GridLayoutGroup with a fixed column or row count, or flexible.

@export var start_corner := 0
@export var start_axis := 0
@export var cell_size := Vector2(100, 100)
@export var spacing := Vector2.ZERO
@export var constraint := 0
@export var constraint_count := 2


func set_layout(axis: int) -> bool:
	var kids := layout_children()
	if axis == 0:
		for c in kids:
			c.anchor_min_u = Vector2(0, 1)
			c.anchor_max_u = Vector2(0, 1)
			c.size_delta = cell_size
		return false
	var n := kids.size()
	if n == 0:
		return false
	var cx := 1
	var cy := 1
	if constraint == 1:
		cx = constraint_count
		if n > cx:
			cy = ceili(float(n) / cx)
	elif constraint == 2:
		cy = constraint_count
		if n > cy:
			cx = ceili(float(n) / cy)
	else:
		cx = maxi(1, floori((rect.rect_size.x - padding(0) + spacing.x + 0.001) / (cell_size.x + spacing.x)))
		cy = maxi(1, floori((rect.rect_size.y - padding(1) + spacing.y + 0.001) / (cell_size.y + spacing.y)))
	var per_main := cx if start_axis == 0 else cy
	var ax: int
	var ay: int
	if start_axis == 0:
		ax = clampi(cx, 1, n)
		ay = clampi(cy, 1, ceili(float(n) / per_main))
	else:
		ay = clampi(cy, 1, n)
		ax = clampi(cx, 1, ceili(float(n) / per_main))
	var req := Vector2(ax, ay) * cell_size + Vector2(ax - 1, ay - 1) * spacing
	var off := Vector2(start_offset(0, req.x), start_offset(1, req.y))
	for i in n:
		@warning_ignore("integer_division")
		var p := Vector2i(i % per_main, i / per_main) if start_axis == 0 else Vector2i(i / per_main, i % per_main)
		if start_corner % 2 == 1:
			p.x = ax - 1 - p.x
		if start_corner >= 2:
			p.y = ay - 1 - p.y
		set_child(kids[i], 0, off.x + (cell_size.x + spacing.x) * p.x, cell_size.x, 1.0)
		set_child(kids[i], 1, off.y + (cell_size.y + spacing.y) * p.y, cell_size.y, 1.0)
	return false
