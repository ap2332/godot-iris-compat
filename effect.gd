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

func load_zip(path: String, preview_input := -1, dimension := 0) -> void:
	var pack := Pack.new()
	var passes := pack.load_zip(path, preview_input, dimension)
	if pack.error != "":
		loaded.emit(pack.error, false)
		return
	RenderingServer.call_on_render_thread(_compile.bind(passes, pack))

func _compile(passes: Dictionary, pack: RefCounted) -> void:
	rd = RenderingServer.get_rendering_device()
	if not rd:
		call_deferred("emit_signal", "loaded", "Forward+ required", false)
		return
	var summary := " → ".join(passes.keys())
	if pack.final_input >= 0:
		summary = "Preview: final / colortex%d" % pack.final_input
	var writes := 0
	for stage in passes:
		if 0 in pack.outputs[stage]: writes += 1
	if not writes:
		call_deferred("emit_signal", "loaded", "No scene color output", false)
		return
	if writes % 2:
		passes["copy"] = pack.translate("void main(){gl_FragColor=texelFetch(colortex0,ivec2(gl_GlobalInvocationID.xy),0);}")
	var available := [0]
	var next := []
	for stage in passes:
		var reads: Array = pack.inputs[stage].duplicate()
		if stage == "final" and pack.final_input >= 0:
			if reads != [pack.final_input]:
				_release(next)
				call_deferred("emit_signal", "loaded", "Preview requires a single matching sampler; found " + str(reads), false)
				return
			reads = [0]
		for id in reads:
			if id not in available:
				_release(next)
				call_deferred("emit_signal", "loaded", stage + ": no producer for colortex" + str(id), false)
				return
		for id in pack.outputs[stage]:
			if id not in available: available.append(id)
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
		next.append([shader, pipeline, reads, pack.outputs[stage]])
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
	elapsed = Time.get_ticks_msec() * 0.001
	frame += 1
	var constants := PackedFloat32Array([size.x, size.y, elapsed, 0]).to_byte_array()
	constants.encode_s32(12, frame)
	for view in buffers.get_view_count():
		var textures := {0: buffers.get_color_layer(view)}
		var sides := {}
		for program in programs:
			var uniforms: Array[RDUniform] = []
			for id in program[2]:
				var input := RDUniform.new()
				input.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
				input.binding = uniforms.size()
				input.add_id(sampler)
				input.add_id(textures[id])
				uniforms.append(input)
			for id in program[3]:
				sides[id] = 1 - sides.get(id, 0)
				var dest := buffers.get_color_layer(view)
				if id != 0 or sides[id] != 0:
					var key := StringName("color%d_%d" % [id, sides[id]])
					if not buffers.has_texture(&"iris", key):
						buffers.create_texture(&"iris", key, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
							RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT,
							RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
					dest = buffers.get_texture(&"iris", key)
				textures[id] = dest
				var output := RDUniform.new()
				output.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
				output.binding = uniforms.size()
				output.add_id(dest)
				uniforms.append(output)
			var bindings := UniformSetCacheRD.get_cache(program[0], 0, uniforms)
			var list := rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(list, program[1])
			rd.compute_list_bind_uniform_set(list, bindings, 0)
			rd.compute_list_set_push_constant(list, constants, 16)
			rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
			rd.compute_list_end()
