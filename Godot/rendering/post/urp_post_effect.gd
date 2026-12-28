@tool
class_name UrpPostEffect
extends CompositorEffect
## URP bloom + UberPost (vignette, Neutral tonemapping, grading LUT) for SampleSceneProfile over DefaultVolumeProfile.
## Leaves display-linear colour behind, so the Environment must use the Linear tonemapper with exposure 1.

@export var bloom_threshold := 1.0
@export var bloom_intensity := 1.0
@export_range(0.0, 1.0) var bloom_scatter := 0.7
@export var bloom_max_iterations := 6
@export_range(0.0, 1.0) var vignette_intensity := 0.25
@export_range(0.01, 1.0) var vignette_smoothness := 0.4

const CONTEXT := &"urp_bloom"

var _bloom: ComputePass
var _uber: ComputePass


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		var passes: Array = [_bloom, _uber]
		RenderingServer.call_on_render_thread(func() -> void:
			for p: ComputePass in passes:
				if p:
					p.free_rids())


func _render_callback(_type: int, render_data: RenderData) -> void:
	var rd := RenderingServer.get_rendering_device()
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if rd == null or buffers == null:
		return
	if _bloom == null:
		_bloom = ComputePass.new(rd, "res://rendering/post/bloom.glsl")
		_uber = ComputePass.new(rd, "res://rendering/post/uber.glsl")
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1:
		return
	var half := Vector2i(maxi(1, size.x >> 1), maxi(1, size.y >> 1))
	var count := clampi(floori(log(float(maxi(half.x, half.y))) / log(2.0) - 1.0), 1, bloom_max_iterations)

	var sizes: Array[Vector2i] = []
	var down: Array[RID] = []
	var up: Array[RID] = []
	for i in count:
		var s := Vector2i(maxi(1, half.x >> i), maxi(1, half.y >> i))
		sizes.append(s)
		down.append(_texture(buffers, "down%d" % i, s))
		up.append(_texture(buffers, "up%d" % i, s))

	for view in buffers.get_view_count():
		var color := buffers.get_color_layer(view)
		_bloom_pass(0, color, color, down[0], half)
		for i in range(1, count):
			_bloom_pass(1, down[i - 1], down[i - 1], up[i], sizes[i])
			_bloom_pass(2, up[i], up[i], down[i], sizes[i])
		for i in range(count - 2, -1, -1):
			_bloom_pass(3, down[i], down[i + 1] if i == count - 2 else up[i + 1], up[i], sizes[i])
		var push := PackedInt32Array([size.x, size.y]).to_byte_array()
		push.append_array(PackedFloat32Array([bloom_intensity, vignette_intensity * 3.0, vignette_smoothness * 5.0, 0, 0, 0]).to_byte_array())
		_uber.run([_uber.image(0, color), _uber.sampled(1, up[0] if count > 1 else down[0], true)], push, size)


func _bloom_pass(mode: int, src: RID, low: RID, dst: RID, size: Vector2i) -> void:
	var threshold := bloom_threshold if is_equal_approx(bloom_threshold, 1.0) else pow((bloom_threshold + 0.055) / 1.055, 2.4)
	var push := PackedInt32Array([size.x, size.y, mode]).to_byte_array()
	push.append_array(PackedFloat32Array([lerpf(0.05, 0.95, bloom_scatter), threshold, threshold * 0.5, 65472.0, 0.0]).to_byte_array())
	_bloom.run([_bloom.sampled(0, src, true), _bloom.sampled(1, low, true), _bloom.image(2, dst)], push, size)


func _texture(buffers: RenderSceneBuffersRD, name: String, size: Vector2i) -> RID:
	if buffers.has_texture(CONTEXT, name):
		if buffers.get_texture_format(CONTEXT, name).width == size.x and buffers.get_texture_format(CONTEXT, name).height == size.y:
			return buffers.get_texture(CONTEXT, name)
		buffers.clear_context(CONTEXT)
	return buffers.create_texture(CONTEXT, name, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
