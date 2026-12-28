@tool
class_name TmpFont
extends RefCounted
## A TMP_FontAsset: face info, glyph metrics, kerning and the original SDF atlas.

const INCONSOLATA := "inconsolata_sdf"
const LIBERATION := "liberation_sans_sdf"
const DIR := "res://assets/fonts/"

static var _cache := {}

var point_size: float
var line_height: float
var ascent: float
var cap_line: float
var descent: float
var bold_style: float
var bold_spacing: float
var normal_style: float
var normal_spacing: float
var italic: float
var atlas_size: Vector2
var atlas: Texture2D
var chars := {}  # unicode -> PackedFloat32Array [w, h, bx, by, advance, rx, ry, rw, rh, glyph index]
var kerning := {}  # (first << 16 | second) -> advance
var mobile := false
var gradient_scale: float
var ratio_a: float
var face_dilate: float
var outline_width: float
var softness: float
var outline_color: Color
var _materials := {}


static func get_font(id: String) -> TmpFont:
	if not _cache.has(id):
		var f := TmpFont.new()
		f._load(id)
		_cache[id] = f
	return _cache[id]


func _load(id: String) -> void:
	var d: Dictionary = (load(DIR + id + ".json") as JSON).data
	var face: Dictionary = d.face
	point_size = face.pointSize
	line_height = face.lineHeight
	ascent = face.ascentLine
	cap_line = face.capLine
	descent = face.descentLine
	bold_style = d.boldStyle
	bold_spacing = d.boldSpacing
	normal_style = d.normalStyle
	normal_spacing = d.normalSpacingOffset
	italic = d.italicStyle * 0.01
	atlas_size = Vector2(d.atlas[0], d.atlas[1])
	atlas = load(DIR + id + ".png")
	for k: String in d.chars:
		var gi := int(d.chars[k])
		var g := PackedFloat32Array(d.glyphs[str(gi)])
		g.append(gi)
		chars[int(k)] = g
	for k: String in d.kerning:
		var p := k.split(",")
		kerning[int(p[0]) << 16 | int(p[1])] = float(d.kerning[k])
	var m: Dictionary = d.material
	mobile = m.shader == "mobile"
	gradient_scale = m._GradientScale
	ratio_a = m._ScaleRatioA
	face_dilate = m.get("_FaceDilate", 0.0)
	outline_width = 0.0 if mobile else float(m._OutlineWidth)
	softness = m.get("_OutlineSoftness", 0.0)
	var oc: Array = m.get("_OutlineColor", [0, 0, 0, 1])
	outline_color = Color(oc[0], oc[1], oc[2], oc[3])


func has_char(u: int) -> bool:
	return chars.has(u)


func material(bold: bool) -> ShaderMaterial:
	if not _materials.has(bold):
		var m := ShaderMaterial.new()
		m.shader = load("res://ui/core/tmp_mobile.gdshader" if mobile else "res://ui/core/tmp_desktop.gdshader")
		m.set_shader_parameter("atlas", atlas)
		m.set_shader_parameter("atlas_width", atlas_size.x)
		m.set_shader_parameter("gradient_scale", gradient_scale)
		m.set_shader_parameter("weight", ((bold_style if bold else normal_style) / 4.0 + face_dilate) * ratio_a * 0.5)
		if not mobile:
			m.set_shader_parameter("outline_width", outline_width * ratio_a)
			m.set_shader_parameter("softness", softness * ratio_a)
			m.set_shader_parameter("outline_color", outline_color)
		_materials[bold] = m
	return _materials[bold]


## ShaderUtilities.GetPadding
func padding(extra: bool) -> float:
	var p := (face_dilate + softness + outline_width) * ratio_a
	if extra:
		p += 4.0
	return minf(p, 1.0) * gradient_scale + 1.25
