extends CompositorEffect
var settings: RefCounted
var overrides := {}

const Pack = preload("pack.gd")
signal loaded(message: String, success: bool)
var rd: RenderingDevice
var sampler: RID
var nearest: RID
var noise_sampler: RID
var noise: RID
var previous_position := Vector3.ZERO
var last_time := 0.0
var rebuild := false
var capture_requested := false
var deferred_sides := {}
var has_deferred := false
var previous_view := Projection()
var previous_projection := Projection()
var opaque_program := []
## Only opt in for fully opaque, dry terrain scenes without entity programs.
var dry_terrain_only := false
var vacant_targets: Array[int] = []
var clear_targets := []
var history := []
var active_textures := []
var needs_normals := false
var external := {}
var terrain: RefCounted
var draw_terrain := false
var shadow_path := ""

func capture_terrain(scene: Node) -> bool:
	if shadow_path.is_empty() or terrain or not programs.is_empty(): return false
	var adapter := preload("terrain.gd").new()
	adapter.settings = settings
	adapter.overrides = overrides.duplicate()
	if not await adapter.setup(scene,shadow_path,shadow_capture):
		push_error("Terrain setup: "+adapter.error)
		return false
	terrain = adapter
	return true

var shadow_capture: RefCounted

func capture_static_shadows(scene: Node, light: DirectionalLight3D, center: Vector3, radius := 64.0, resolution := 1024, shadow_zip := "") -> bool:
	if shadow_capture != null: return false
	shadow_capture = preload("shadow.gd").new()
	if not shadow_zip.is_empty():
		var adapter := preload("shadow_program.gd").new()
		adapter.settings = settings
		adapter.overrides = overrides.duplicate()
		if not adapter.read(shadow_zip):
			print("Shadow program: ",adapter.error)
			shadow_capture = null
			return false
		shadow_capture.program = adapter
	if not await shadow_capture.capture(scene, light, center, radius, resolution):
		shadow_capture = null
		return false
	shadow_path = shadow_zip
	external.merge(shadow_capture.maps)
	return true

## Await from the main thread after caster changes. Light volume stays fixed.
func refresh_shadows(scene: Node) -> bool:
	if not shadow_capture: return false
	return await shadow_capture.refresh(scene)

var extra_values := {}
var trace_enabled := false
var trace: Array = []
var strict := false
var _terrain_frame := {}
var _camera := Transform3D.IDENTITY
var _pending_terrain := false

## Register before loading. Texture and sampler RIDs are borrowed, not owned.
## Use a comparison sampler for a sampler2DShadow declaration.
func bind_texture(name: String, texture: RID, sampler_rid: RID) -> void:
	external[name] = [texture, sampler_rid]

func set_uniforms(values: Dictionary) -> void:
	RenderingServer.call_on_render_thread(_set_values.bind(values.duplicate(true)))

func _set_values(values: Dictionary) -> void:
	extra_values = values

func with_opaque_depth() -> Array[CompositorEffect]:
	var snapshot := preload("opaque.gd").new()
	snapshot.owner_ref = weakref(self)
	capture_requested = true
	return [snapshot, self]

const DEPTH := """#version 450
layout(local_size_x=8, local_size_y=8) in;
layout(set=0,binding=0) uniform sampler2D rawDepth;
layout(set=0,binding=1,r32f) uniform writeonly image2D depthOutput;
void main(){
 ivec2 p=ivec2(gl_GlobalInvocationID.xy);
 if(any(greaterThanEqual(p,imageSize(depthOutput))))return;
 float d=1.0-texelFetch(rawDepth,p,0).r;
 imageStore(depthOutput,p,vec4(d));
}
"""
var programs: Array = []
var elapsed := 0.0
var frame := 0

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true

func load_zip(path: String, preview_input := -1, dimension := 0) -> void:
	if strict:
		var switches := {}
		if settings and settings.path == path and settings.valid(overrides):
			for key in overrides:
				if overrides[key] in ["true","false"]: switches[key] = overrides[key] == "true"
		var report := preload("inventory.gd").scan(path,dimension,switches)
		for item in report.get("programs",[]):
			if item.reason in ["unsupported","unknown"]:
				loaded.emit(item.reason+": "+item.file,false)
				return
	var pack := Pack.new()
	if settings and settings.path == path:
		pack.settings = settings
		pack.overrides = overrides.duplicate()
	var bindings := {}
	for name in external:
		var slot := -100 - pack.supplied.size()*2
		if name in ["shadowcolor","shadowcolor0","shadowcolor1"]: slot = Pack.SHADOW_COLOR - int(name=="shadowcolor1")
		pack.supplied[name] = slot
		bindings[slot] = external[name]
		if external[name].size() == 3:
			pack.comparisons[name] = slot - 1
			bindings[slot - 1] = [external[name][0],external[name][2]]
	if terrain and path == terrain.path and preview_input < 0 and dimension == 0:
		pack.raster_terrain = true
		pack.terrain_ids = terrain.layout_ids.duplicate()
		pack.raster_sky = terrain.layers.has("skybasic")
	var passes := pack.load_zip(path, preview_input, dimension)
	if dry_terrain_only and pack.raster_terrain:
		for id in vacant_targets:
			if id > 0 and id < 16 and id not in pack.persistent and id not in pack.terrain_ids and id not in pack.empty_channels:
				pack.empty_channels.append(id)
	if pack.bridge == "terrain":
		for label in ["terrain"] + terrain.layers.keys():
			var resolved: String = terrain.resolved_program if label=="terrain" else terrain.layers[label].resolved_program
			if resolved in pack.disabled:
				loaded.emit("Requested disabled geometry: "+label,false)
				return
		pack.unhandled.erase("gbuffers_terrain.fsh")
		pack.unhandled.erase("shadow.fsh")
		for layer in terrain.layers.values(): pack.unhandled.erase(layer.resolved_program+".fsh")
	if not pack.disabled.is_empty(): print("DISABLED ",path.get_file()," ",pack.disabled)
	if preview_input < 0 and not pack.unhandled.is_empty():
		print("OUTSIDE SUBSET ", path.get_file(), " | ", ", ".join(pack.unhandled))
	if pack.error != "":
		loaded.emit(pack.error, false)
		return
	RenderingServer.call_on_render_thread(_compile.bind(passes, pack, bindings))

func _copy_source(pack: RefCounted, stage: String) -> String:
	return pack.translate("uniform sampler2D colortex0; void main(){gl_FragColor=texelFetch(colortex0,ivec2(gl_GlobalInvocationID.xy),0);}", stage)

func _final_pipeline(shader: RID) -> RID:
	var color := RDAttachmentFormat.new()
	color.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	color.usage_flags = RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var format := rd.framebuffer_format_create([color])
	var blend := RDPipelineColorBlendState.new()
	blend.attachments = [RDPipelineColorBlendStateAttachment.new()]
	return rd.render_pipeline_create(shader,format,RenderingDevice.INVALID_ID,RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,RDPipelineRasterizationState.new(),RDPipelineMultisampleState.new(),RDPipelineDepthStencilState.new(),blend)

func _compile(passes: Dictionary, pack: RefCounted, bindings: Dictionary) -> void:
	rd = RenderingServer.get_rendering_device()
	if not rd:
		call_deferred("emit_signal", "loaded", "Forward+ required", false)
		return
	var summary := " → ".join(passes.keys())
	if pack.final_input >= 0:
		summary = "Preview: final / colortex%d" % pack.final_input
	if pack.bridge == "terrain":
		var sequence := ["shadow"]
		var late_stages := []
		for label in ["skybasic","terrain","entities"] + terrain.AFTER_ENTITIES:
			if label != "terrain" and not terrain.layers.has(label): continue
			if terrain.late and label in terrain.SORTED: late_stages.append("gbuffers_"+label)
			else: sequence.append("gbuffers_"+label)
		if terrain.late:
			var stages := passes.keys()
			var at := 0
			while at < stages.size() and stages[at].begins_with("deferred"): at += 1
			for stage in late_stages:
				stages.insert(at,stage)
				at += 1
			summary = " → ".join(stages)
		summary = " → ".join(sequence)+" → "+summary
	if pack.bridge != "": summary += " / " + pack.bridge
	if not pack.unhandled.is_empty(): summary += " (partial)"
	var early := {}
	var post_writes := 0
	var ordered := {}
	for stage: String in passes:
		if stage.begins_with("shadowcomp") and not shadow_capture:
			call_deferred("emit_signal","loaded","shadowcomp requires a shadow capture",false)
			return
		if Pack.pre(stage) or stage.begins_with("deferred"):
			ordered[stage] = passes[stage]
			for id in pack.outputs[stage]: early[id] = 1 - early.get(id, 0)
		elif 0 in pack.outputs[stage]: post_writes += 1
	if pack.bridge == "terrain" and terrain.late:
		for layer in terrain.layers.values():
			for id in layer.scene_slots.values():
				if id not in early or id in layer.writes:
					call_deferred("emit_signal","loaded",layer.family+": missing or feedback deferred colortex"+str(id),false)
					return
	if early.get(0,0) == 1:
		ordered["deferred_copy"] = _copy_source(pack, "deferred_copy")
		early[0] = 0
	ordered.merge(passes)
	passes = ordered
	if not post_writes and 0 not in early:
		call_deferred("emit_signal", "loaded", "No scene color output", false)
		return
	if post_writes % 2: passes["post_copy"] = _copy_source(pack, "post_copy")
	var available := [0, -1, -2, -5]
	available.append_array(pack.resources.assets.keys())
	available.append_array(pack.history)
	if dry_terrain_only: available.append_array(pack.empty_channels)
	for slot in bindings:
		if rd.texture_is_valid(bindings[slot][0]) and bindings[slot][1].is_valid(): available.append(slot)
	var need_opaque := not early.is_empty()
	for ids in pack.inputs.values():
		if -4 in ids: need_opaque = true
	if need_opaque and not capture_requested:
		call_deferred("emit_signal", "loaded", "Use with_opaque_depth() for deferred or depthtex1/2", false)
		return
	if need_opaque: available.append(-4)
	if pack.bridge == "terrain":
		available.append(Pack.TERRAIN_DEPTH)
		for i in pack.terrain_ids.size(): available.append(Pack.TERRAIN_BASE-i)
	for ids in pack.inputs.values():
		if -1 in ids or need_opaque:
			ordered = {"depth": DEPTH}
			ordered.merge(passes)
			passes = ordered
			pack.inputs.depth = [-3]
			pack.outputs.depth = [-1]
			pack.blocks.depth = preload("uniforms.gd").new()
			available.append(-3)
			break
	var next := []
	var next_opaque := []
	for stage in passes:
		var reads: Array = pack.inputs[stage].duplicate()
		if stage == "final" and pack.final_input >= 0:
			if reads.filter(func(id): return id >= 0) != [pack.final_input]:
				_release(next)
				call_deferred("emit_signal", "loaded", "Preview requires a single matching sampler; found " + str(reads), false)
				return
			reads[reads.find(pack.final_input)] = 0
		for id in reads:
			if id not in available:
				_release(next)
				call_deferred("emit_signal", "loaded", stage + ": no producer for colortex" + str(id), false)
				return
		for id in pack.outputs[stage]:
			if id not in available: available.append(id)
		var source := RDShaderSource.new()
		var raster: bool = stage == "final" and pack.final_vertex != ""
		if raster:
			source.source_vertex = pack.final_vertex
			source.source_fragment = passes[stage]
			summary += " / raster final"
		else: source.source_compute = passes[stage]
		var spirv := rd.shader_compile_spirv_from_source(source)
		var message := spirv.compile_error_compute + spirv.compile_error_vertex + spirv.compile_error_fragment
		if message != "":
			_release(next)
			call_deferred("emit_signal", "loaded", stage + ": " + message, false)
			return
		var shader := rd.shader_create_from_spirv(spirv)
		var pipeline := (_final_pipeline(shader) if raster else rd.compute_pipeline_create(shader)) if shader.is_valid() else RID()
		if not pipeline.is_valid():
			if shader.is_valid(): rd.free_rid(shader)
			_release(next)
			call_deferred("emit_signal", "loaded", stage + ": pipeline failed", false)
			return
		var block = pack.blocks[stage]
		var ubo := RID()
		if not block.fields.is_empty(): ubo = rd.uniform_buffer_create(block.bytes.size())
		next.append([shader, pipeline, reads, pack.outputs[stage], block, ubo, bindings, Pack.pre(stage) or stage.begins_with("deferred"), raster, stage])
		if stage == "depth" and need_opaque: next_opaque = next.back()
	if not sampler.is_valid():
		var state := RDSamplerState.new()
		nearest = rd.sampler_create(state)
		state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		sampler = rd.sampler_create(state)
		state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
		state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
		noise_sampler = rd.sampler_create(state)
	for ids in pack.inputs.values():
		if -2 in ids and not noise.is_valid(): noise = preload("textures.gd").make_noise(rd)
	var fresh := []
	for slot in pack.resources.assets:
		var asset: Array = pack.resources.assets[slot]
		var tex := rd.texture_create(asset[0], RDTextureView.new(), [asset[1]])
		if not tex.is_valid():
			for rid in fresh: rd.free_rid(rid)
			_release(next)
			call_deferred("emit_signal", "loaded", "Texture upload failed", false)
			return
		fresh.append(tex)
		bindings[slot] = [tex,noise_sampler]
	history = pack.history.duplicate()
	clear_targets = pack.empty_channels.duplicate() if dry_terrain_only else []
	draw_terrain = pack.bridge == "terrain"
	needs_normals = pack.bridge in ["normal-material","normal-reflection"]
	for rid in active_textures: rd.free_rid(rid)
	active_textures = fresh
	rebuild = true
	_release(programs)
	deferred_sides = early
	has_deferred = not early.is_empty()
	frame = 0
	programs = next
	opaque_program = next_opaque
	call_deferred("emit_signal", "loaded", summary, true)

func _release(items: Array) -> void:
	for program in items:
		if program[5].is_valid(): rd.free_rid(program[5])
		rd.free_rid(program[0]) # Also invalidates dependent pipelines and sets.
	items.clear()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and rd:
		for program in programs:
			rd.free_rid(program[0])
			if program[5].is_valid(): rd.free_rid(program[5])
		for rid in active_textures: rd.free_rid(rid)
		for rid in [sampler, nearest, noise_sampler, noise]:
			if rid.is_valid(): rd.free_rid(rid)

func before_transparency(data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if opaque_program.is_empty() or not buffers: return
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1: return
	for view in buffers.get_view_count():
		var key := StringName("opaque%d" % view)
		if not buffers.has_texture(&"iris_opaque", key):
			buffers.create_texture(&"iris_opaque", key, RenderingDevice.DATA_FORMAT_R32_SFLOAT,
				RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT,
				RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
		var src := RDUniform.new()
		src.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		src.binding = 0
		src.add_id(nearest)
		src.add_id(buffers.get_depth_layer(view))
		var dest := RDUniform.new()
		dest.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		dest.binding = 1
		dest.add_id(buffers.get_texture(&"iris_opaque", key))
		_dispatch(opaque_program, [src, dest], size)

	if has_deferred:
		_update_frame(data, buffers, size)
		_run(buffers, size, true)

func _render_callback(kind: int, data: RenderData) -> void:
	if kind != effect_callback_type or programs.is_empty(): return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers: return
	var size := buffers.get_internal_size()
	if size.x < 1 or size.y < 1: return
	if not has_deferred: _update_frame(data, buffers, size)
	_run(buffers, size, false)

func _update_frame(data: RenderData, buffers: RenderSceneBuffersRD, size: Vector2i) -> void:
	elapsed = Time.get_ticks_msec() * 0.001
	frame += 1
	if rebuild:
		buffers.clear_context(&"iris")
		rebuild = false
	var scene := data.get_render_scene_data()
	var gpu_projection := scene.get_cam_projection()
	# Undo the Forward+ clip correction: GL y = -VK y; GL z = w - 2 VK z.
	var gl_clip := Projection(Vector4(1,0,0,0),Vector4(0,-1,0,0),Vector4(0,0,-2,0),Vector4(0,0,1,1))
	var proj := gl_clip * gpu_projection
	var camera := scene.get_cam_transform()
	var values := {
		"irisFog_start": 0.0, "irisFog_end": proj.get_z_far(), "irisFog_scale": 1.0/proj.get_z_far(),
		"aspectRatioInverse":float(size.y)/size.x, "fovYInverse":0.5/atan(1.0/proj.y.y),
		"frameTimeSmooth": elapsed-last_time if frame>1 else 1.0/60.0,
		"framemod4": frame%4, "framemod8": frame%8, "framemod600":frame%600,
		"eyePosition":camera.origin, "playerLookVector":-camera.basis.z,
		"frameMod":frame%16, "irisReflectivity":0.04, "irisSkyLight": 1.0, "irisMaterialMask": 0.0,
		"viewWidth": size.x, "viewHeight": size.y, "aspectRatio": float(size.x)/size.y,
		"texelSize": Vector2(1.0/size.x,1.0/size.y), "pixelSizeX": 1.0/size.x, "pixelSizeY": 1.0/size.y,
		"frameTimeCounter": elapsed, "frameCounter": frame, "frameTime": elapsed-last_time if frame>1 else 0.0,
		"cameraPosition": camera.origin, "previousCameraPosition": previous_position if frame>1 else camera.origin,
		"near": proj.get_z_near(), "far": proj.get_z_far(), "eyeAltitude": camera.origin.y,
		"gbufferPreviousProjection": previous_projection if frame > 1 else proj,
		"gbufferPreviousModelView": previous_view if frame > 1 else Projection(camera.affine_inverse()),
		"gbufferProjection": proj, "gbufferProjectionInverse": proj.inverse(),
		"gbufferModelView": Projection(camera.affine_inverse()), "gbufferModelViewInverse": Projection(camera)
	}
	if shadow_capture: values.merge(shadow_capture.values,true)
	values.merge(extra_values,true)
	_terrain_frame = values
	_camera = camera
	_pending_terrain = draw_terrain
	trace.clear()
	previous_view = Projection(camera.affine_inverse())
	previous_projection = proj
	previous_position = camera.origin
	last_time = elapsed
	for program in programs:
		if program[5].is_valid():
			var bytes: PackedByteArray = program[4].encode(values)
			rd.buffer_update(program[5], 0, bytes.size(), bytes)

func _run(buffers: RenderSceneBuffersRD, size: Vector2i, early: bool) -> void:
	for view in buffers.get_view_count():
		var textures := {0: buffers.get_color_layer(view), -3: buffers.get_depth_layer(view), -2: noise}
		if not opaque_program.is_empty():
			var key := StringName("opaque%d" % view)
			if not buffers.has_texture(&"iris_opaque", key): return
			textures[-4] = buffers.get_texture(&"iris_opaque", key)
		for id in history + clear_targets:
			var key := StringName("history%d_%d" % [view,id])
			if not buffers.has_texture(&"iris", key):
				buffers.create_texture(&"iris", key, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
					RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT,
					RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
				rd.texture_clear(buffers.get_texture(&"iris", key), Color(0,0,0,0),0,1,0,1)
			textures[id] = buffers.get_texture(&"iris", key)
		var sides := {}
		if early:
			textures[-1] = textures[-4]
			if needs_normals:
				textures[-5] = buffers.get_texture_slice(&"forward_clustered", &"normal_roughness",view,0,1,1)
		else:
			# The scene layer now includes transparent draws. Restore only auxiliary MRTs.
			sides = deferred_sides.duplicate()
			for id in sides:
				if id != 0: textures[id] = buffers.get_texture(&"iris", StringName("color%d_%d_%d" % [view,id,sides[id]]))
		for program in programs:
			if program[7] != early: continue
			var stage: String = program[9]
			var extent := size
			if stage.begins_with("shadowcomp"): extent = Vector2i.ONE * shadow_capture.size
			if stage == "deferred_bridge" and draw_terrain:
				if _pending_terrain:
					_pending_terrain = false
					if not terrain.draw(size,_camera,_terrain_frame,textures,sampler):
						push_error("Terrain draw failed")
						enabled = false
						return
				textures[Pack.TERRAIN_DEPTH] = terrain.targets.back()
				for i in terrain.layout_ids.size(): textures[Pack.TERRAIN_BASE-i] = terrain.targets[i]
			var uniforms: Array[RDUniform] = []
			var reads := {}
			var writes := {}
			for id in program[2]:
				var input := RDUniform.new()
				input.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
				input.binding = uniforms.size()
				if id in program[6] and not textures.has(id):
					input.add_id(program[6][id][1])
					input.add_id(program[6][id][0])
				else:
					input.add_id(noise_sampler if id == -2 else (nearest if id in [-3,Pack.TERRAIN_DEPTH] else sampler))
					input.add_id(textures[id])
				if trace_enabled: reads[_channel(id)] = input.get_ids()[1].get_id()
				uniforms.append(input)
			for id in program[3]:
				sides[id] = 1 - sides.get(id, 0)
				var dest := buffers.get_color_layer(view)
				if id != 0 or sides[id] != 0:
					var key := StringName("color%d_%d_%d" % [view, id, sides[id]])
					if not buffers.has_texture(&"iris", key):
						buffers.create_texture(&"iris", key, RenderingDevice.DATA_FORMAT_R32_SFLOAT if id == -1 else RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
							RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | (RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT if id == 0 or (early and draw_terrain and terrain.late and id in terrain.layout_ids) else 0),
							RenderingDevice.TEXTURE_SAMPLES_1, extent, 1, 1, true, false)
					dest = buffers.get_texture(&"iris", key)
				textures[id] = dest
				if trace_enabled: writes[_channel(id)] = dest.get_id()
				if program[8]: continue
				var output := RDUniform.new()
				output.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
				output.binding = uniforms.size()
				output.add_id(dest)
				uniforms.append(output)
			if program[5].is_valid():
				var ubo := RDUniform.new()
				ubo.binding = uniforms.size() + int(program[8])
				ubo.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
				ubo.add_id(program[5])
				uniforms.append(ubo)
			if program[8]:
				var fb := FramebufferCacheRD.get_cache_multipass([textures[0]],[],1)
				var bindings := UniformSetCacheRD.get_cache(program[0],0,uniforms)
				var list := rd.draw_list_begin(fb)
				rd.draw_list_bind_render_pipeline(list,program[1])
				rd.draw_list_bind_uniform_set(list,bindings,0)
				rd.draw_list_draw(list,false,1,3)
				rd.draw_list_end()
			else: _dispatch(program, uniforms, extent)
			if trace_enabled: trace.append({"frame":frame,"sequence":trace.size(),"program":stage,"reads":reads,"writes":writes})
		if early and draw_terrain and terrain.late and not terrain.draw_late(textures,sampler):
			push_error("Deferred geometry draw failed")
			enabled = false
			return
		if not early:
			for id in history:
				var dest := buffers.get_texture(&"iris", StringName("history%d_%d" % [view,id]))
				rd.texture_copy(textures[id],dest,Vector3.ZERO,Vector3.ZERO,Vector3(size.x,size.y,1),0,0,0,0)

func _channel(id: int) -> String:
	if id in [Pack.SHADOW_COLOR,Pack.SHADOW_COLOR-1]: return "shadowcolor%d" % (Pack.SHADOW_COLOR-id)
	if id == Pack.PRE_COLOR: return "colortex0"
	if id >= 0: return "colortex%d" % id
	return "slot%d" % id

func _dispatch(program: Array, uniforms: Array[RDUniform], size: Vector2i) -> void:
	var bindings := UniformSetCacheRD.get_cache(program[0], 0, uniforms)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, program[1])
	rd.compute_list_bind_uniform_set(list, bindings, 0)
	rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	rd.compute_list_end()

## Main thread after movement. Queues instance data only; shadows are separate.
func refresh_geometry() -> bool:
	return terrain != null and terrain.stream()

## ZIP shadows only. Await before another refresh; use refresh_shadows for topology changes.
func refresh_casters() -> bool:
	if not shadow_capture: return false
	return await shadow_capture.stream()

## Supply linear block (x) × sky (y) light colors. No world lighting simulation.
func set_lightmap(image: Image) -> bool:
	if not terrain or not image or image.get_size() != Vector2i(16,16): return false
	if image.get_format() != Image.FORMAT_RGBA8 or image.has_mipmaps(): return false
	RenderingServer.call_on_render_thread(terrain.upload_lightmap.bind(image.get_data()))
	return true
