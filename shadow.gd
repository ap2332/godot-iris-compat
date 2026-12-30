extends RefCounted
## Refreshable, orthographic light-space capture. Scene traversal runs on the main
## thread; only packed vertex data crosses into RenderingDevice.
const VERT := """#version 450
layout(std430,set=0,binding=0) readonly buffer Geometry { float xyz[]; };
layout(location=0) out vec3 lightPos;
layout(location=1) flat out vec4 tint;
layout(push_constant) uniform State { vec4 color; vec4 scale; } state;
void main(){
 int i = 3*(gl_VertexIndex+int(state.scale.w));
 lightPos = vec3(xyz[i],xyz[i+1],xyz[i+2]);
 tint = state.color;
 gl_Position = vec4(lightPos.xy*state.scale.xy, 0.5-lightPos.z*state.scale.z, 1.0);
}
"""
const FRAG := """#version 450
layout(location=0) in vec3 lightPos;
layout(location=1) flat in vec4 tint;
layout(location=0) out vec4 albedo;
layout(location=1) out vec4 normal;
void main(){
 albedo = tint;
 normal = vec4(normalize(cross(dFdx(lightPos),dFdy(lightPos)))*0.5+0.5,1.0);
}
"""
var casters := []
var capacity := 0
const Stream = preload("instances.gd")
var instances_data := Stream.new()
var packet := []
var skins := preload("skin_stream.gd").new()
var palette: RID
var initial_pose := PackedByteArray()
var counts := PackedInt32Array()
var persistent := []
var cached_sets := {}
var transforms: RID
var program: RefCounted
var state_buffers := {}
var material_sampler: RID
var image_bindings := {}
var white: RID
var materials := []
var owned := []
var maps := {}
var values := {}
var rd: RenderingDevice
var size: int
var extent: float
var batches := []
var vertices := PackedVector3Array()
var view: Transform3D
var busy := false
var colors := []
var depths := []
signal finished(ok: bool)

func capture(scene: Node, light: DirectionalLight3D, center: Vector3, radius: float, resolution: int) -> bool:
	if busy or radius <= 0 or resolution < 16 or resolution > 4096 or not owned.is_empty(): return false
	size = resolution
	extent = radius
	view = Transform3D(light.global_basis.orthonormalized(), center).inverse()
	var proj := Projection.create_orthogonal(-radius,radius,-radius,radius,-radius,radius)
	values = {"shadowModelView":Projection(view), "shadowModelViewInverse":Projection(view.inverse()),
		"shadowProjection":proj, "shadowProjectionInverse":proj.inverse()}
	return await refresh(scene)

func refresh(scene: Node) -> bool:
	if busy or extent <= 0: return false
	busy = true
	casters.clear()
	vertices.clear()
	skins = preload("skin_stream.gd").new()
	capacity = 0
	batches.clear()
	materials.clear()
	var radius := extent
	var groups := [{}, {}]
	var nodes := scene.find_children("*","GeometryInstance3D",true,false)
	if program: nodes.sort_custom(func(a,b): return Stream.frozen(a) and not Stream.frozen(b))
	for obj in nodes:
		if obj is MeshInstance3D or obj is MultiMeshInstance3D:
			if not obj.is_visible_in_tree() or obj.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: continue
			if program:
				var multi: MultiMesh = obj.multimesh if obj is MultiMeshInstance3D else null
				if obj is MultiMeshInstance3D and (not multi or multi.transform_format != MultiMesh.TRANSFORM_3D or not multi.instance_count): continue
				var source: Mesh = multi.mesh if multi else obj.mesh
				if not source: continue
				var limit := multi.instance_count if multi else 1
				_append(groups,obj,source,Transform3D.IDENTITY)
				casters.append([weakref(obj),multi,limit])
				capacity += limit
				continue
			var transform: Transform3D = view * obj.global_transform
			if obj is MeshInstance3D:
				if obj.mesh: _append(groups,obj,obj.mesh,transform)
			else:
				var mm: MultiMesh = obj.multimesh
				if not mm or not mm.mesh or mm.transform_format != MultiMesh.TRANSFORM_3D: continue
				var count := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
				for index in count:
					_append(groups,obj,mm.mesh,transform * mm.get_instance_transform(index))
	for group in groups:
		for color: Color in group:
			batches.append([vertices.size(),group[color].size(),PackedFloat32Array([color.r,color.g,color.b,color.a,1/radius,1/radius,0.5/radius,vertices.size()]).to_byte_array(),color.a < 1.0])
			vertices.append_array(group[color])
	if vertices.is_empty(): vertices.resize(3) # Empty scene still clears maps.
	if program:
		packet = instances_data.prepare(casters,maxi(1,capacity),view)
		initial_pose = skins.pose()
		if skins.error or initial_pose.is_empty():
			push_error("Skin capture failed: "+skins.error)
			busy = false
			return false
	RenderingServer.call_on_render_thread(_render)
	var success: bool = await finished
	if not program: materials.clear()
	busy = false
	return success

func _append(groups: Array, obj: GeometryInstance3D, mesh: Mesh, transform: Transform3D):
	for i in mesh.get_surface_count():
		if mesh is ArrayMesh and mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES: continue
		var mat := (obj.get_active_material(i) if obj is MeshInstance3D else (obj.material_override if obj.material_override else mesh.surface_get_material(i))) as BaseMaterial3D
		var color := mat.albedo_color.srgb_to_linear() if mat else Color.WHITE
		if obj.has_meta("iris_shadow_tint"): color = obj.get_meta("iris_shadow_tint")
		if color.a <= 0: continue
		var arrays := mesh.surface_get_arrays(i)
		var points: PackedVector3Array = transform * arrays[Mesh.ARRAY_VERTEX]
		var indices = arrays[Mesh.ARRAY_INDEX]
		if program:
			var stride := 6 if program.extended else 2
			var first := vertices.size()/stride
			var count: int = points.size() if indices == null or indices.is_empty() else indices.size()
			var uv = arrays[Mesh.ARRAY_TEX_UV]
			var id := float(obj.get_meta("iris_block_id",0))
			var center: Vector3 = transform * Vector3(obj.get_meta("iris_block_center",mesh.get_aabb().get_center()))
			var packed := PackedVector3Array()
			packed.resize(count*stride)
			var mid: Vector2 = obj.get_meta("iris_mid_uv",Vector2(.5,.5))
			var light: Vector2 = obj.get_meta("iris_light_uv",Vector2(.03125,.96875))
			for j in count:
				var idx: int = j if indices == null or indices.is_empty() else indices[j]
				var st: Vector2 = uv[idx] if uv != null and idx < uv.size() else Vector2.ZERO
				packed[stride*j] = points[idx]
				packed[stride*j+1] = Vector3(st.x,st.y,id)
				if program.extended:
					packed[stride*j+2] = arrays[Mesh.ARRAY_NORMAL][idx] if arrays[Mesh.ARRAY_NORMAL] != null else Vector3.UP
					packed[stride*j+3] = Vector3(mid.x,mid.y,light.x)
					var mid_block := (center-points[idx])*64.0
					packed[stride*j+4] = Vector3(light.y,mid_block.x,mid_block.y)
					packed[stride*j+5] = Vector3(mid_block.z,0,0)
			vertices.append_array(packed)
			var tex := mat.albedo_texture if mat else null
			if tex: materials.append(tex)
			var skin := skins.append(obj,arrays,count)
			var pc := PackedFloat32Array([color.r,color.g,color.b,color.a,capacity,1/extent,.5/extent,first,skin.x,skin.y,0.,0.])
			batches.append([first,count,pc.to_byte_array(),color.a < 1.,tex.get_rid() if tex else RID(),casters.size()])
			continue
		var group: Dictionary = groups[1 if color.a < 1.0 else 0]
		if not group.has(color): group[color] = PackedVector3Array()
		if indices == null or indices.is_empty(): group[color].append_array(points)
		else:
			var faces := PackedVector3Array()
			faces.resize(indices.size())
			for j in indices.size(): faces[j] = points[indices[j]]
			group[color].append_array(faces)


func _texture(depth: bool) -> RID:
	var fmt := RDTextureFormat.new()
	fmt.width = size
	fmt.height = size
	fmt.format = RenderingDevice.DATA_FORMAT_D32_SFLOAT if depth else RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | (RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT if depth else RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT)
	var tex := rd.texture_create(fmt, RDTextureView.new())
	owned.append(tex)
	return tex

func _render():
	rd = RenderingServer.get_rendering_device()
	var ok := rd != null and _draw()
	vertices.clear()
	if not program: batches.clear()
	call_deferred("emit_signal", "finished", ok)

var shader: RID
var pipeline: RID
var framebuffers := []

func _compile() -> bool:
	var src := RDShaderSource.new()
	src.source_vertex = program.vertex if program else VERT
	src.source_fragment = program.fragment if program else FRAG
	var spv := rd.shader_compile_spirv_from_source(src)
	if spv.compile_error_vertex or spv.compile_error_fragment:
		push_error(spv.compile_error_vertex + spv.compile_error_fragment)
		return false
	shader = rd.shader_create_from_spirv(spv)
	owned.append(shader)
	return shader.is_valid()

# Fixed meshes and light volume. Stream transforms without rebuilding vertices.
func stream() -> bool:
	if busy or not program or cached_sets.is_empty(): return false
	var update := instances_data.delta()
	if update.is_empty(): return false
	var pose := skins.pose() if skins.size else PackedByteArray()
	if skins.size and pose.is_empty(): return false
	busy = true
	RenderingServer.call_on_render_thread(_redraw.bind(update,pose))
	var success: bool = await finished
	busy = false
	return success

func _redraw(update: Array, pose: PackedByteArray):
	var ok := instances_data.apply(rd,transforms,counts,update)
	if ok and not pose.is_empty(): ok = rd.buffer_update(palette,0,pose.size(),pose) == OK
	for layer in [1,0]:
		if ok: ok = _pass(cached_sets,framebuffers[layer],layer == 1)
	call_deferred("emit_signal","finished",ok)

func _draw() -> bool:
	if not shader.is_valid() and not _compile(): return false
	var data := vertices.to_byte_array()
	var buffer := rd.storage_buffer_create(data.size(),data)
	if not buffer.is_valid(): return false
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = 0
	u.add_id(buffer)
	var sets := {}
	if program:
		cached_sets.clear()
		for old in persistent: rd.free_rid(old)
		persistent = [buffer]
		if packet.is_empty(): return false
		transforms = rd.storage_buffer_create(packet[0].size(),packet[0])
		if not transforms.is_valid(): return false
		persistent.append(transforms)
		counts = packet[1]
		packet.clear()
		var instances := RDUniform.new()
		instances.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		instances.binding = 6
		instances.add_id(transforms)
		var state_bindings: Array[RDUniform] = [u,instances]
		if skins.weights.is_empty(): skins.weights.resize(2)
		var influences := skins.weights.to_byte_array()
		skins.weights.clear()
		for binding in [4,5]:
			var payload := influences if binding == 4 else initial_pose
			var handle := rd.storage_buffer_create(payload.size(),payload)
			if not handle.is_valid(): return false
			if binding == 5: palette = handle
			persistent.append(handle)
			var storage := RDUniform.new()
			storage.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
			storage.binding = binding
			storage.add_id(handle)
			state_bindings.append(storage)
		initial_pose.clear()
		for slot in program.blocks:
			var bytes: PackedByteArray = program.blocks[slot].encode(values)
			if not state_buffers.has(slot):
				state_buffers[slot] = rd.uniform_buffer_create(bytes.size(),bytes)
				owned.append(state_buffers[slot])
			else: rd.buffer_update(state_buffers[slot],0,bytes.size(),bytes)
			var binding := RDUniform.new()
			binding.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
			binding.binding = slot
			binding.add_id(state_buffers[slot])
			state_bindings.append(binding)
		for slot in program.images:
			if not image_bindings.has(slot):
				var binding := RDUniform.new()
				binding.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
				binding.binding = slot
				for rid in preload("textures.gd").upload(rd,program.images[slot]):
					if not rid.is_valid(): return false
					owned.append(rid)
					binding.add_id(rid)
				image_bindings[slot] = binding
			state_bindings.append(image_bindings[slot])
		if not white.is_valid():
			var fmt := RDTextureFormat.new()
			fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
			fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
			white = rd.texture_create(fmt,RDTextureView.new(),[PackedByteArray([255,255,255,255])])
			material_sampler = rd.sampler_create(RDSamplerState.new())
			owned.append_array([white,material_sampler])
		for batch in batches:
			var key: RID = batch[4]
			if sets.has(key): continue
			var texture := RenderingServer.texture_get_rd_texture(key) if key.is_valid() else white
			if not texture.is_valid():
				return false
			var sampler := RDUniform.new()
			sampler.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			sampler.binding = 1
			sampler.add_id(material_sampler)
			sampler.add_id(texture)
			var uniforms := state_bindings.duplicate()
			uniforms.append(sampler)
			sets[key] = rd.uniform_set_create(uniforms,shader,0)
	else:
		sets[RID()] = rd.uniform_set_create([u],shader,0)
	if maps.is_empty(): _allocate()
	var success := not RID() in sets.values() and not RID() in owned
	for layer in [1,0]:
		if not success: break
		success = _pass(sets,framebuffers[layer],layer == 1)
	if not program: rd.free_rid(buffer)
	elif success: cached_sets = sets
	return success

func _allocate():
	var state := RDSamplerState.new()
	var raw := rd.sampler_create(state)
	state.enable_compare = true
	state.compare_op = RenderingDevice.COMPARE_OP_LESS_OR_EQUAL
	var compare := rd.sampler_create(state)
	owned.append_array([raw,compare])
	colors = [_texture(false),_texture(false)]
	depths = [_texture(true),_texture(true)]
	for layer in 2:
		var fb := rd.framebuffer_create([colors[0],colors[1],depths[layer]])
		framebuffers.append(fb)
		owned.append(fb)
	for i in 2:
		maps["shadowcolor%d" % i] = [colors[i],raw]
		maps["shadowtex%d" % i] = [depths[i],raw,compare]
	maps.shadow = maps.shadowtex0
	maps.watershadow = maps.shadowtex1
	maps.shadowcolor = maps.shadowcolor0

func _pipeline(fb: RID):
	var depth := RDPipelineDepthStencilState.new()
	depth.enable_depth_test = true
	depth.enable_depth_write = true
	depth.depth_compare_operator = RenderingDevice.COMPARE_OP_LESS
	var blend := RDPipelineColorBlendState.new()
	blend.attachments = [RDPipelineColorBlendStateAttachment.new(), RDPipelineColorBlendStateAttachment.new()]
	pipeline = rd.render_pipeline_create(shader,rd.framebuffer_get_format(fb),RenderingDevice.INVALID_ID,RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,RDPipelineRasterizationState.new(),RDPipelineMultisampleState.new(),depth,blend)
	owned.append(pipeline)

func _pass(sets: Dictionary, fb: RID, opaque: bool) -> bool:
	if not pipeline.is_valid(): _pipeline(fb)
	if not pipeline.is_valid(): return false
	var list := rd.draw_list_begin(fb,RenderingDevice.DRAW_CLEAR_ALL,[Color.WHITE,Color(0.5,0.5,1)],1.0)
	rd.draw_list_bind_render_pipeline(list,pipeline)
	for batch in batches:
		if opaque and batch[3]: continue
		var n := counts[batch[5]] if program else 1
		if n == 0: continue
		rd.draw_list_bind_uniform_set(list,sets[batch[4] if program else RID()],0)
		rd.draw_list_set_push_constant(list,batch[2],batch[2].size())
		rd.draw_list_draw(list,false,n,batch[1])
	rd.draw_list_end()
	return true

func _notification(what: int):
	if what == NOTIFICATION_PREDELETE and rd:
		for old in persistent: rd.free_rid(old)
		owned.reverse()
		for rid in owned:
			if rid.is_valid(): rd.free_rid(rid)
