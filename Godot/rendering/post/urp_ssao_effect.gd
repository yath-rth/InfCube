@tool
class_name UrpSsaoEffect
extends CompositorEffect
## URP's Screen Space Ambient Occlusion renderer feature. Runs after the depth/normal prepass and before the opaque
## pass; the lit materials read the result through the shared Texture2DRD `ssao_texture.tres`.

static var output_texture: Texture2DRD = preload("res://rendering/post/ssao_texture.tres")
const CONTEXT := &"urp_ssao"

var _pass: ComputePass
var _output: RID
var _published: RID
var _output_size := Vector2i.ZERO


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_OPAQUE
	access_resolved_depth = true
	needs_normal_roughness = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		var p := _pass
		var out := _output
		if out.is_valid() and output_texture.texture_rd_rid == out:
			output_texture.texture_rd_rid = RID()
		RenderingServer.call_on_render_thread(func() -> void:
			if p:
				p.free_rids()
			if out.is_valid():
				RenderingServer.get_rendering_device().free_rid(out))


func _render_callback(_type: int, render_data: RenderData) -> void:
	var rd := RenderingServer.get_rendering_device()
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := render_data.get_render_scene_data()
	if rd == null or buffers == null or not buffers.has_texture(&"forward_clustered", &"normal_roughness"):
		return
	var projection := scene.get_cam_projection()
	if not projection.is_orthogonal():
		return
	if _pass == null:
		_pass = ComputePass.new(rd, "res://rendering/post/ssao.glsl")
	var size := buffers.get_internal_size()
	if size != _output_size:
		_output = ComputePass.make_texture(rd, size, RenderingDevice.DATA_FORMAT_R8_UNORM)
		rd.texture_clear(_output, Color.WHITE, 0, 1, 0, 1)
		_output_size = size
		# Swapping the texture inside a frame would invalidate material uniform sets that are about to be drawn.
		_publish.call_deferred(_output)
	if buffers.has_texture(CONTEXT, &"a") and buffers.get_texture_format(CONTEXT, &"a").width != size.x \
			or buffers.has_texture(CONTEXT, &"a") and buffers.get_texture_format(CONTEXT, &"a").height != size.y:
		buffers.clear_context(CONTEXT)
	var a := _texture(buffers, &"a", size)
	var b := _texture(buffers, &"b", size)
	var depth := buffers.get_depth_layer(0)
	var normal := buffers.get_texture(&"forward_clustered", &"normal_roughness")

	var cam := scene.get_cam_transform()
	var near := projection.get_z_near()
	var far := projection.get_z_far()
	var push := PackedFloat32Array([
		cam.basis.x.x, cam.basis.x.y, -cam.basis.x.z, 1.0 / absf(projection.x.x),
		cam.basis.y.x, cam.basis.y.y, -cam.basis.y.z, 1.0 / absf(projection.y.y),
		-cam.basis.z.x, -cam.basis.z.y, cam.basis.z.z, 0.0,
		size.x, size.y, near, far])
	for step: Array in [[0, b, a], [1, a, b], [2, b, a], [3, a, b]]:
		push[11] = step[0]
		var src: RID = step[1]
		var dst: RID = step[2]
		_pass.run([_pass.sampled(0, depth, false), _pass.sampled(1, normal, false), _pass.sampled(2, src, true),
				_pass.image(3, dst), _pass.image(4, _output)], push.to_byte_array(), size)


func _publish(texture: RID) -> void:
	var old := _published
	_published = texture
	output_texture.texture_rd_rid = texture
	if old.is_valid():
		RenderingServer.call_on_render_thread(func() -> void: RenderingServer.get_rendering_device().free_rid(old))


func _texture(buffers: RenderSceneBuffersRD, name: StringName, size: Vector2i) -> RID:
	if buffers.has_texture(CONTEXT, name):
		return buffers.get_texture(CONTEXT, name)
	return buffers.create_texture(CONTEXT, name, RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM,
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
