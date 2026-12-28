class_name ComputePass
extends RefCounted
## One compute shader plus the samplers its bindings need. Render thread only.

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _linear: RID
var _nearest: RID


func _init(rd: RenderingDevice, path: String) -> void:
	_rd = rd
	var file: RDShaderFile = load(path)
	_shader = rd.shader_create_from_spirv(file.get_spirv())
	_pipeline = rd.compute_pipeline_create(_shader)
	var state := RDSamplerState.new()
	state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_nearest = rd.sampler_create(state)
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_linear = rd.sampler_create(state)


func free_rids() -> void:
	for rid: RID in [_shader, _linear, _nearest]: # the pipeline goes with its shader
		if rid.is_valid():
			_rd.free_rid(rid)
	_shader = RID()
	_linear = RID()
	_nearest = RID()


func sampled(binding: int, texture: RID, linear: bool) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.binding = binding
	u.add_id(_linear if linear else _nearest)
	u.add_id(texture)
	return u


func image(binding: int, texture: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = binding
	u.add_id(texture)
	return u


func run(uniforms: Array[RDUniform], push: PackedByteArray, size: Vector2i) -> void:
	var uniform_set := UniformSetCacheRD.get_cache(_shader, 0, uniforms)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.compute_list_end()


static func make_texture(rd: RenderingDevice, size: Vector2i, format: RenderingDevice.DataFormat) -> RID:
	var f := RDTextureFormat.new()
	f.width = size.x
	f.height = size.y
	f.format = format
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	return rd.texture_create(f, RDTextureView.new())
