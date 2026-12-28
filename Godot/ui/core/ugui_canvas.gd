class_name UguiCanvas
extends CanvasLayer
## Screen Space - Overlay canvas with a CanvasScaler in "Scale With Screen Size" mode.

@export var reference_resolution := Vector2(1920, 1080)
@export_range(0, 1) var match_width_or_height := 1.0

var canvas_size := Vector2(1920, 1080)
var scale_factor := 1.0
var dirty := true
var _screen := Vector2.ZERO


func _enter_tree() -> void:
	add_to_group(&"ugui_canvas")
	process_priority = 1000
	process_mode = Node.PROCESS_MODE_ALWAYS
	visibility_changed.connect(func() -> void: dirty = true)
	get_viewport().gui_snap_controls_to_pixels = false


func _ready() -> void:
	solve_now()


func _process(_dt: float) -> void:
	var s := screen_size()
	if s != _screen:
		dirty = true
	if dirty:
		solve_now()


func screen_size() -> Vector2:
	return get_viewport().get_visible_rect().size


func solve_now() -> void:
	_screen = screen_size()
	var lw := log(_screen.x / reference_resolution.x) / log(2.0)
	var lh := log(_screen.y / reference_resolution.y) / log(2.0)
	scale_factor = pow(2.0, lerpf(lw, lh, match_width_or_height))
	canvas_size = _screen / scale_factor
	transform = Transform2D(Vector2(scale_factor, 0), Vector2(0, scale_factor), Vector2.ZERO)
	# Scroll views and fitters may dirty each other while solving, so settle a few passes.
	for i in 3:
		dirty = false
		for c in get_children():
			if c is UguiRect:
				c.solve(canvas_size)
		if not dirty:
			break


## SetActive on the canvas object.
func set_active(v: bool) -> void:
	visible = v
