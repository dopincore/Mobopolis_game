extends CompositorEffect
## One-sided, inclined focal plane for the orthographic gameplay camera.
const Kernels = preload("res://tilt_shift_kernels.gd")
const CONTEXT := &"distant_diorama"
const TEXTURE := &"color_radius"

var device: RenderingDevice
var shaders: Array[RID] = []
var pipelines: Array[RID] = []
var depth_sampler: RID
var lock := Mutex.new()
var parameters := PackedFloat32Array()

var focus_extension := 0.0

func set_view(camera: Camera3D, pivot: Vector3, eye_distance: float, planning: bool, dt: float,
		subject := AABB()) -> void:
	var basis := camera.global_basis
	var pitch_sin := clampf(basis.z.y, 0.0, 1.0)
	var elevation := asin(pitch_sin)
	var height := camera.size
	var ground_span := height / maxf(.15, pitch_sin)
	var start := maxf(6.0, .115 * ground_span)
	var transition := maxf(15.0, .315 * ground_span)
	# Rotate the sensor-parallel plane partway towards the ground. Its intersection
	# with street level follows the camera pivot, independently of eye clearance.
	var tilt := .24 * (PI * .5 - elevation)
	var slope := tan(minf(elevation + tilt, deg_to_rad(78)))
	var extension := 0.0
	if subject.has_volume():
		var offset := subject.get_center() - pivot
		var half_size := subject.size * .5
		var half_width := height * .5 * camera.get_viewport().get_visible_rect().size.aspect()
		if absf(offset.dot(basis.x)) <= half_width + half_size.dot(basis.x.abs()) and absf(offset.dot(basis.y)) <= height * .5 + half_size.dot(basis.y.abs()):
			var forward := -Vector3(basis.z.x, 0, basis.z.z).normalized()
			var normal := forward - Vector3.UP * slope
			var far_edge := offset.dot(normal) + half_size.dot(normal.abs())
			extension = maxf(0, far_edge + 1.0 - start)
	# Acquire the entire selected lot immediately; ease back when it leaves focus.
	focus_extension = maxf(extension, lerpf(focus_extension, extension, 1.0 - exp(-12.0 * maxf(dt, 0))))
	var strength := 1.0 - smoothstep(deg_to_rad(57), deg_to_rad(73), elevation)
	if planning:
		strength = 0.0
	lock.lock()
	parameters = PackedFloat32Array([camera.near, camera.far, eye_distance, height,
		pitch_sin, cos(elevation), start + focus_extension, start + focus_extension + transition,
		strength, slope, start, 0])
	lock.unlock()

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	device = RenderingServer.get_rendering_device()
	if device:
		RenderingServer.call_on_render_thread(_prepare)

func _prepare() -> void:
	for code: String in [Kernels.BACKGROUND, Kernels.APERTURE]:
		var source := RDShaderSource.new()
		source.source_compute = "#version 450\n" + code
		var binary := device.shader_compile_spirv_from_source(source)
		if not binary.compile_error_compute.is_empty():
			push_error(binary.compile_error_compute)
			return
		var shader := device.shader_create_from_spirv(binary)
		shaders.append(shader)
		pipelines.append(device.compute_pipeline_create(shader))
	depth_sampler = device.sampler_create(RDSamplerState.new())

func _binding(slot: int, texture: RID, sampler := RID()) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.binding = slot
	if sampler.is_valid():
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		uniform.add_id(sampler)
	else:
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.add_id(texture)
	return uniform

func _render_callback(_stage: int, data: RenderData) -> void:
	lock.lock()
	var active := not parameters.is_empty() and parameters[8] > .001
	var params := parameters.to_byte_array() if active else PackedByteArray()
	lock.unlock()
	if not active or pipelines.size() != 2:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers:
		return
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1:
		return
	if buffers.has_texture(CONTEXT, TEXTURE):
		var format := device.texture_get_format(buffers.get_texture(CONTEXT, TEXTURE))
		if Vector2i(format.width, format.height) != size:
			buffers.clear_context(CONTEXT)
	if not buffers.has_texture(CONTEXT, TEXTURE):
		buffers.create_texture(CONTEXT, TEXTURE, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, false, false)
	var scratch := buffers.get_texture(CONTEXT, TEXTURE)
	for view in buffers.get_view_count():
		var color := buffers.get_color_layer(view)
		var depth := buffers.get_depth_layer(view)
		var commands := device.compute_list_begin()
		_dispatch(commands, 0, [_binding(0,color), _binding(1,depth,depth_sampler), _binding(2,scratch)], size, params)
		device.compute_list_add_barrier(commands)
		_dispatch(commands, 1, [_binding(0,scratch), _binding(1,color)], size)
		device.compute_list_end()

func _dispatch(commands: int, stage: int, bindings: Array, size: Vector2i, params := PackedByteArray()) -> void:
	var uniforms := UniformSetCacheRD.get_cache(shaders[stage], 0, bindings)
	device.compute_list_bind_compute_pipeline(commands, pipelines[stage])
	device.compute_list_bind_uniform_set(commands, uniforms, 0)
	if not params.is_empty():
		device.compute_list_set_push_constant(commands, params, params.size())
	device.compute_list_dispatch(commands, ceili(size.x/8.0), ceili(size.y/8.0), 1)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and device:
		for rid in shaders + [depth_sampler]:
			if rid.is_valid():
				device.free_rid(rid)
