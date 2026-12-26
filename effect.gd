extends CompositorEffect

const Pack = preload("pack.gd")
signal loaded(message: String, success: bool)
var rd: RenderingDevice
var sampler: RID
var programs: Array = []
var elapsed := 0.0
var frame := 0

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true

func load_zip(path: String) -> void:
	var pack := Pack.new()
	var passes := pack.load_zip(path)
	if pack.error != "":
		loaded.emit(pack.error, false)
		return
	RenderingServer.call_on_render_thread(_compile.bind(passes))

func _compile(passes: Dictionary) -> void:
	rd = RenderingServer.get_rendering_device()
	if not rd:
		call_deferred("emit_signal", "loaded", "Forward+ required", false)
		return
	var summary := " → ".join(passes.keys())
	# Even count ensures the last dispatch writes back to the scene.
	if passes.size() % 2:
		passes["copy"] = Pack.new().translate("void main(){gl_FragColor=texelFetch(colortex0,ivec2(gl_GlobalInvocationID.xy),0);}")
	var next := []
	for stage in passes:
		var source := RDShaderSource.new()
		source.source_compute = passes[stage]
		var spirv := rd.shader_compile_spirv_from_source(source)
		var message := spirv.compile_error_compute
		if message != "":
			_release(next)
			call_deferred("emit_signal", "loaded", stage + ": " + message, false)
			return
		var shader := rd.shader_create_from_spirv(spirv)
		var pipeline := rd.compute_pipeline_create(shader) if shader.is_valid() else RID()
		if not pipeline.is_valid():
			if shader.is_valid(): rd.free_rid(shader)
			_release(next)
			call_deferred("emit_signal", "loaded", stage + ": pipeline failed", false)
			return
		next.append([shader, pipeline])
	if not sampler.is_valid():
		var state := RDSamplerState.new()
		state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		sampler = rd.sampler_create(state)
	_release(programs)
	programs = next
	call_deferred("emit_signal", "loaded", summary, true)

func _release(items: Array) -> void:
	for program in items:
		rd.free_rid(program[0]) # Also invalidates dependent pipelines and sets.
	items.clear()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and rd:
		for program in programs: rd.free_rid(program[0])
		if sampler.is_valid(): rd.free_rid(sampler)

func _render_callback(kind: int, data: RenderData) -> void:
	if kind != effect_callback_type or programs.is_empty(): return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers: return
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1: return
	if not buffers.has_texture(&"iris", &"scratch"):
		buffers.create_texture(&"iris", &"scratch", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var scratch := buffers.get_texture(&"iris", &"scratch")
	elapsed = Time.get_ticks_msec() * 0.001
	frame += 1
	var constants := PackedFloat32Array([size.x, size.y, elapsed, 0]).to_byte_array()
	constants.encode_s32(12, frame)
	for view in buffers.get_view_count():
		var pair := [buffers.get_color_layer(view), scratch]
		for program in programs:
			var input := RDUniform.new()
			input.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			input.binding = 0
			input.add_id(sampler)
			input.add_id(pair[0])
			var output := RDUniform.new()
			output.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
			output.binding = 1
			output.add_id(pair[1])
			var bindings := UniformSetCacheRD.get_cache(program[0], 0, [input, output])
			var list := rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(list, program[1])
			rd.compute_list_bind_uniform_set(list, bindings, 0)
			rd.compute_list_set_push_constant(list, constants, 16)
			rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
			rd.compute_list_end()
			pair.reverse()
