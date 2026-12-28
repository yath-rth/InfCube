@tool
class_name UguiImage
extends UguiGraphic
## Image: Simple and Sliced. `border` is left, bottom, right, top in sprite pixels.

enum Type { SIMPLE, SLICED }

@export var texture: Texture2D:
	set(v):
		texture = v
		queue_redraw()
@export var image_type := Type.SIMPLE
@export var border := Vector4.ZERO
## sprite.pixelsPerUnit / canvas.referencePixelsPerUnit
@export var sprite_ppu := 1.0
@export var ppu_multiplier := 1.0
@export var fill_center := true


func preferred_size() -> Vector2:
	if texture == null:
		return Vector2.ZERO
	if image_type == Type.SLICED:
		return Vector2(border.x + border.z, border.y + border.w) / sprite_ppu
	return texture.get_size() / sprite_ppu


func _draw() -> void:
	super()
	var c := final_color()
	if not graphic_enabled or c.a <= 0.0 or rect_size.x == 0.0 or rect_size.y == 0.0:
		return
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	if texture == null or image_type == Type.SIMPLE or border == Vector4.ZERO:
		_quad(pts, uvs, idx, 0.0, 0.0, rect_size.x, rect_size.y, 0.0, 0.0, 1.0, 1.0)
	else:
		var b := border / (sprite_ppu * ppu_multiplier)
		# GetAdjustedBorders: shrink borders that do not fit.
		for axis in 2:
			var combined := b[axis] + b[axis + 2]
			if rect_size[axis] < combined and combined != 0.0:
				var k := rect_size[axis] / combined
				b[axis] *= k
				b[axis + 2] *= k
		var ts := texture.get_size()
		var xs := [0.0, b.x, rect_size.x - b.z, rect_size.x]
		var ys := [0.0, b.w, rect_size.y - b.y, rect_size.y]
		var us := [0.0, border.x / ts.x, 1.0 - border.z / ts.x, 1.0]
		var vs := [0.0, border.w / ts.y, 1.0 - border.y / ts.y, 1.0]
		for x in 3:
			for y in 3:
				if x == 1 and y == 1 and not fill_center:
					continue
				if xs[x + 1] - xs[x] <= 0.0 or ys[y + 1] - ys[y] <= 0.0:
					continue
				_quad(pts, uvs, idx, xs[x], ys[y], xs[x + 1], ys[y + 1], us[x], vs[y], us[x + 1], vs[y + 1])
	if idx.is_empty():
		return
	var cols := PackedColorArray()
	cols.resize(pts.size())
	cols.fill(c)
	var t := texture.get_rid() if texture else RID()
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols, uvs, PackedInt32Array(), PackedFloat32Array(), t)


static func _quad(p: PackedVector2Array, u: PackedVector2Array, i: PackedInt32Array, x0: float, y0: float, x1: float, y1: float, u0: float, v0: float, u1: float, v1: float) -> void:
	var n := p.size()
	p.append_array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])
	u.append_array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)])
	i.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
