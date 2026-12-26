extends RefCounted
## Static, orthographic light-space capture. Scene traversal runs on the main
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
var owned := []
var maps := {}
var values := {}
var rd: RenderingDevice
var size: int
var extent: float
var batches := []
var vertices := PackedVector3Array()
var view: Transform3D
signal finished(ok: bool)

func capture(scene: Node, light: DirectionalLight3D, center: Vector3, radius: float, resolution: int) -> bool:
	if radius <= 0 or resolution < 16 or resolution > 4096 or not owned.is_empty(): return false
	size = resolution
	extent = radius
	view = Transform3D(light.global_basis.orthonormalized(), center).inverse()
	var proj := Projection.create_orthogonal(-radius,radius,-radius,radius,-radius,radius)
	values = {"shadowModelView":Projection(view), "shadowModelViewInverse":Projection(view.inverse()),
		"shadowProjection":proj, "shadowProjectionInverse":proj.inverse()}
	var groups := [{}, {}]
	for obj: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if not obj.mesh or not obj.is_visible_in_tree() or obj.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: continue
		var transform := view * obj.global_transform
		for i in obj.mesh.get_surface_count():
			if obj.mesh is ArrayMesh and obj.mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES: continue
			var mat := obj.get_active_material(i) as BaseMaterial3D
			var color := mat.albedo_color.srgb_to_linear() if mat else Color.WHITE
			if obj.has_meta("iris_shadow_tint"): color = obj.get_meta("iris_shadow_tint")
			if color.a <= 0: continue
			var group: Dictionary = groups[1 if color.a < 1.0 else 0]
			if not group.has(color): group[color] = PackedVector3Array()
			var arrays := obj.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = transform * arrays[Mesh.ARRAY_VERTEX]
			var indices = arrays[Mesh.ARRAY_INDEX]
			if indices == null or indices.is_empty(): group[color].append_array(points)
			else:
				var faces := PackedVector3Array()
				faces.resize(indices.size())
				for j in indices.size(): faces[j] = points[indices[j]]
				group[color].append_array(faces)
	for group in groups:
		for color: Color in group:
			batches.append([vertices.size(),group[color].size(),PackedFloat32Array([color.r,color.g,color.b,color.a,1/radius,1/radius,0.5/radius,vertices.size()]).to_byte_array(),color.a < 1.0])
			vertices.append_array(group[color])
	if vertices.is_empty(): return false
	RenderingServer.call_on_render_thread(_render)
	return await finished

func _texture(depth: bool) -> RID:
	var fmt := RDTextureFormat.new()
	fmt.width = size
	fmt.height = size
	fmt.format = RenderingDevice.DATA_FORMAT_D32_SFLOAT if depth else RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | (RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT if depth else RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT)
	var tex := rd.texture_create(fmt, RDTextureView.new())
	owned.append(tex)
	return tex

func _render():
	rd = RenderingServer.get_rendering_device()
	var ok := rd != null and _draw()
	vertices.clear()
	batches.clear()
	call_deferred("emit_signal", "finished", ok)

func _draw() -> bool:
	var src := RDShaderSource.new()
	src.source_vertex = VERT
	src.source_fragment = FRAG
	var spv := rd.shader_compile_spirv_from_source(src)
	if spv.compile_error_vertex or spv.compile_error_fragment:
		push_error(spv.compile_error_vertex + spv.compile_error_fragment)
		return false
	var shader := rd.shader_create_from_spirv(spv)
	var data := vertices.to_byte_array()
	var buffer := rd.storage_buffer_create(data.size(),data)
	if not shader.is_valid() or not buffer.is_valid():
		for rid in [shader,buffer]:
			if rid.is_valid(): rd.free_rid(rid)
		return false
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = 0
	u.add_id(buffer)
	var uniforms := rd.uniform_set_create([u],shader,0)
	var state := RDSamplerState.new()
	var raw := rd.sampler_create(state)
	state.enable_compare = true
	state.compare_op = RenderingDevice.COMPARE_OP_LESS_OR_EQUAL
	var compare := rd.sampler_create(state)
	owned.append_array([raw,compare])
	var colors := [_texture(false),_texture(false)]
	var depths := [_texture(true),_texture(true)]
	var success := uniforms.is_valid() and not RID() in owned
	for layer in [1,0]:
		if not success: break
		var fb := rd.framebuffer_create([colors[0],colors[1],depths[layer]])
		if not fb.is_valid():
			success = false
			break
		success = _pass(shader,uniforms,fb,layer == 1)
		# Keep framebuffer alive until its attachments are released.
	rd.free_rid(buffer)
	rd.free_rid(shader)
	for i in 2:
		maps["shadowcolor%d" % i] = [colors[i],raw]
		maps["shadowtex%d" % i] = [depths[i],raw,compare]
	maps.shadow = maps.shadowtex0
	maps.watershadow = maps.shadowtex1
	maps.shadowcolor = maps.shadowcolor0
	return success

func _pass(shader: RID, uniforms: RID, fb: RID, opaque: bool) -> bool:
	var depth := RDPipelineDepthStencilState.new()
	depth.enable_depth_test = true
	depth.enable_depth_write = true
	depth.depth_compare_operator = RenderingDevice.COMPARE_OP_LESS
	var blend := RDPipelineColorBlendState.new()
	blend.attachments = [RDPipelineColorBlendStateAttachment.new(), RDPipelineColorBlendStateAttachment.new()]
	var pipeline := rd.render_pipeline_create(shader,rd.framebuffer_get_format(fb),RenderingDevice.INVALID_ID,RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,RDPipelineRasterizationState.new(),RDPipelineMultisampleState.new(),depth,blend)
	if not pipeline.is_valid(): return false
	var list := rd.draw_list_begin(fb,RenderingDevice.DRAW_CLEAR_ALL,[Color.WHITE,Color(0.5,0.5,1)],1.0)
	rd.draw_list_bind_render_pipeline(list,pipeline)
	rd.draw_list_bind_uniform_set(list,uniforms,0)
	for batch in batches:
		if opaque and batch[3]: continue
		rd.draw_list_set_push_constant(list,batch[2],32)
		rd.draw_list_draw(list,false,1,batch[1])
	rd.draw_list_end()
	return true

func _notification(what: int):
	if what == NOTIFICATION_PREDELETE and rd:
		for rid in owned:
			if rid.is_valid(): rd.free_rid(rid)
