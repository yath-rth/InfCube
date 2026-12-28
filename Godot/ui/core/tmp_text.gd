@tool
class_name TmpText
extends UguiGraphic
## TextMeshProUGUI: a port of TMP's layout (GenerateTextMesh) for single-font text, drawn with the original SDF
## atlases. Metrics are in the text's local units, y up, baseline of the first line at 0.

enum HAlign { LEFT = 1, CENTER = 2, RIGHT = 4 }
enum VAlign { TOP = 256, MIDDLE = 512, BOTTOM = 1024 }

@export_multiline var text := "":
	set(v):
		if v != text:
			text = v
			_text_dirty()
@export_enum("inconsolata_sdf", "liberation_sans_sdf") var font_id := "inconsolata_sdf"
## m_fontSizeBase
@export var font_size := 36.0:
	set(v):
		font_size = v
		_text_dirty()
@export var auto_size := false
@export var font_size_min := 18.0
@export var font_size_max := 72.0
@export var bold := false
@export var italic := false
@export var h_align := HAlign.LEFT
@export var v_align := VAlign.TOP
@export var character_spacing := 0.0
@export var word_wrap := true
@export var kerning := false
@export var extra_padding := false
@export var margin := Vector4.ZERO  # left, top, right, bottom

## Font size after auto-sizing (TMP_Text.fontSize).
var fitted_size := 0.0
## Per character: unicode, line, origin x, xAdvance, visible (x values include the alignment offset).
var char_code := PackedInt32Array()
var char_line := PackedInt32Array()
var char_origin := PackedFloat32Array()
var char_advance := PackedFloat32Array()
var char_visible := PackedByteArray()
## Per line: first char, last char, offset (down), last visible char.
var lines: Array = []
var _glyphs: Array = []
var _built := false
var _anchor_y := 0.0
var _max_ascender := 0.0
var _min_descender := 0.0
var _max_advance_seen := 0.0


func font() -> TmpFont:
	return TmpFont.get_font(font_id)


func _text_dirty() -> void:
	_built = false
	queue_redraw()
	var p := get_parent()
	if canvas and p is UguiRect and p.has_layout_group():
		_mark()


func _rect_resized() -> void:
	_built = false
	queue_redraw()


func _codes() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in text.length():
		out.append(text.unicode_at(i))
	return out


func _load_glyphs(codes: PackedInt32Array) -> void:
	var f := font()
	_glyphs.clear()
	for u in codes:
		var g: Variant = f.chars.get(u)
		if g == null and u != 10 and u != 0x200B:
			g = f.chars.get(0x25A1, f.chars.get(0x5F))  # stand-in for TMP's missing glyph
		_glyphs.append(g)


static func _is_space(u: int) -> bool:
	return u == 32 or (u >= 9 and u <= 13) or u == 0xA0 or u == 0x2028 or u == 0x2029


## Lays out `codes` at size fs. Returns false when auto-sizing has to try a smaller size.
func _layout_pass(codes: PackedInt32Array, fs: float, area_w: float, area_h: float, wrap: bool, may_shrink: bool) -> bool:
	var f := font()
	var s := fs / f.point_size
	var asc := f.ascent * s
	var desc := f.descent * s
	var line_step := -desc + asc + (f.line_height - (f.ascent - f.descent)) * s
	var spacing := _spacing(fs)
	var n := codes.size()
	char_code = codes
	char_line.resize(n)
	char_origin.resize(n)
	char_advance.resize(n)
	char_visible.resize(n)
	lines = []
	var x := 0.0
	var offset := 0.0
	var first := 0
	var last_visible := -1
	var first_word := true
	var brk := -1
	var i := 0
	_max_ascender = asc
	_min_descender = 0.0
	_max_advance_seen = 0.0
	while i < n:
		var u := codes[i]
		var g: Variant = _glyphs[i]
		var space := _is_space(u)
		var vis := not space and u != 0x200B
		var kern := 0.0
		if kerning and g != null and i + 1 < n and _glyphs[i + 1] != null:
			kern = f.kerning.get(int(g[9]) << 16 | int(_glyphs[i + 1][9]), 0.0)
		char_line[i] = lines.size()
		char_origin[i] = x
		char_visible[i] = 1 if vis else 0
		if vis:
			var tw: float = absf(x) + (g[4] * s if g != null else 0.0)
			if asc - (desc - offset) > area_h + 0.0001 and may_shrink:
				return false
			if tw > area_w + 0.0001:
				if wrap and i != first:
					var new_h := asc + line_step + offset - desc
					if may_shrink and (first_word or new_h > area_h + 0.0001):
						return false
					var b := brk if brk >= first else i - 1
					# Close the line at the saved break and restart from the next character.
					var lv := -1
					for k in range(b, first - 1, -1):
						if char_visible[k] == 1:
							lv = k
							break
					lines.append([first, b, offset, lv])
					offset += line_step
					i = b + 1
					first = i
					x = 0.0
					first_word = true
					last_visible = -1
					brk = -1
					continue
				elif not wrap and may_shrink:
					return false
			_max_advance_seen = maxf(_max_advance_seen, tw)
			last_visible = i
		if u != 10 and g != null:
			x += (g[4] + kern) * s + spacing
		char_advance[i] = x
		if u == 10 or i == n - 1:
			_min_descender = desc - offset
			lines.append([first, i, offset, last_visible])
		if u == 10:
			offset += line_step
			first = i + 1
			x = 0.0
			last_visible = -1
			first_word = true
			brk = -1
		elif space or u == 0x200B or u == 0x2D:
			first_word = false
			brk = i
		elif first_word:
			brk = i
		i += 1
	return true


func _spacing(fs: float) -> float:
	var f := font()
	return (f.normal_spacing + character_spacing + (f.bold_spacing if bold else 0.0)) * fs * 0.01


## Port of the auto-size bisection. Leaves the final layout in the char and line arrays.
func build() -> void:
	if _built:
		return
	_built = true
	var codes := _codes()
	_load_glyphs(codes)
	var w := rect_size.x - margin.x - margin.z
	var h := rect_size.y - margin.y - margin.w
	if auto_size:
		var lo := font_size_min
		var hi := font_size_max
		var fs := clampf(font_size, lo, hi)
		for it in 100:
			if not _layout_pass(codes, fs, w, h, word_wrap, fs > font_size_min):
				hi = fs
				fs -= maxf((fs - lo) / 2.0, 0.05)
				fs = maxf(int(fs * 20.0 + 0.5) / 20.0, font_size_min)
			elif hi - lo > 0.051 and fs < font_size_max:
				lo = fs
				fs += maxf((hi - fs) / 2.0, 0.05)
				fs = minf(int(fs * 20.0 + 0.5) / 20.0, font_size_max)
			else:
				break
		fitted_size = fs
	else:
		fitted_size = font_size
		_layout_pass(codes, fitted_size, w, h, word_wrap, false)
	_align(w)


func _align(w: float) -> void:
	var spacing := _spacing(fitted_size)
	for l: Array in lines:
		var last: int = l[3] if l[3] >= 0 else l[1]
		var max_adv := char_advance[last] - spacing
		var dx := margin.x
		match h_align:
			HAlign.CENTER: dx += w / 2.0 - max_adv / 2.0
			HAlign.RIGHT: dx += w - max_adv
		for i in range(l[0], l[1] + 1):
			char_origin[i] += dx
			char_advance[i] += dx
	match v_align:
		VAlign.TOP: _anchor_y = _max_ascender + margin.y
		VAlign.MIDDLE: _anchor_y = rect_size.y / 2.0 + (_max_ascender + margin.y + _min_descender - margin.w) / 2.0
		VAlign.BOTTOM: _anchor_y = rect_size.y + _min_descender - margin.w


## Distance from the top of the rect down to the baseline of the line.
func baseline_y(line: int) -> float:
	return _anchor_y + (lines[line][2] if line < lines.size() else 0.0)


func ascender() -> float:
	return font().ascent * fitted_size / font().point_size


func descender() -> float:
	return font().descent * fitted_size / font().point_size


func _measure(width: float, fs: float, wrap: bool) -> Vector2:
	var codes := _codes()
	_built = false
	if codes.is_empty():
		return Vector2.ZERO
	_load_glyphs(codes)
	_layout_pass(codes, fs, width, 32767.0, wrap, false)
	var r := Vector2(_max_advance_seen + maxf(margin.x, 0.0) + maxf(margin.z, 0.0), _max_ascender - _min_descender + maxf(margin.y, 0.0) + maxf(margin.w, 0.0))
	return Vector2(int(r.x * 100.0 + 1.0) / 100.0, int(r.y * 100.0 + 1.0) / 100.0)


func preferred_width() -> float:
	return _measure(32767.0, font_size_max if auto_size else font_size, false).x


func preferred_height() -> float:
	var w := rect_size.x - margin.x - margin.z
	return _measure(w if w != 0.0 else 32767.0, font_size_max if auto_size else font_size, word_wrap).y


func _draw() -> void:
	super()
	build()
	var c := final_color()
	if not graphic_enabled or text.is_empty() or c.a <= 0.0:
		return
	var f := font()
	if material != f.material(bold):
		material = f.material(bold)
	var s := fitted_size / f.point_size
	var pad := f.padding(extra_padding)
	var style_pad := (f.bold_style if bold else f.normal_style) / 4.0 * f.gradient_scale * f.ratio_a
	if style_pad + pad > f.gradient_scale:
		pad = f.gradient_scale - style_pad
	var mid := f.cap_line / 2.0
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in char_code.size():
		if char_visible[i] == 0 or _glyphs[i] == null or _glyphs[i][0] <= 0.0:
			continue
		var g: PackedFloat32Array = _glyphs[i]
		var by := baseline_y(char_line[i])
		var x0 := char_origin[i] + (g[2] - pad - style_pad) * s
		var x1 := x0 + (g[0] + pad * 2.0 + style_pad * 2.0) * s
		var y0 := by - (g[3] + pad) * s
		var y1 := y0 + (g[1] + pad * 2.0) * s
		var sh0 := 0.0
		var sh1 := 0.0
		if italic:
			sh0 = f.italic * (g[3] + pad + style_pad - mid) * s
			sh1 = f.italic * (g[3] - g[1] - pad - style_pad - mid) * s
		# TMP grows the UVs by the style padding on both axes but the quad only horizontally.
		var e := pad + style_pad
		var u0 := (g[5] - e) / f.atlas_size.x
		var u1 := (g[5] + g[7] + e) / f.atlas_size.x
		var v0 := 1.0 - (g[6] + g[8] + e) / f.atlas_size.y
		var v1 := 1.0 - (g[6] - e) / f.atlas_size.y
		var n := pts.size()
		pts.append_array([Vector2(x0 + sh0, y0), Vector2(x1 + sh0, y0), Vector2(x1 + sh1, y1), Vector2(x0 + sh1, y1)])
		uvs.append_array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)])
		idx.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	if idx.is_empty():
		return
	var cols := PackedColorArray()
	cols.resize(pts.size())
	cols.fill(c)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols, uvs)
