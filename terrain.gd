extends RefCounted
## Immutable local mesh data; instance transforms and colors stream separately.
var options := preload("options.gd").new()
var mesh_buffer: RID
var relight := {}
var centers := PackedVector3Array()
const SORTED := ["clouds","water","weather"]
var groups := []
var capacity := 0
const Stream = preload("instances.gd")
var instances_data := Stream.new()
var instance_buffer: RID
var light: RID
var counts := PackedInt32Array()
var initial: Array
var entities: RefCounted
var layers := {}
var family := "terrain"
const AFTER_ENTITIES := ["hand","spidereyes","armor_glint","clouds","water","weather"]
const MRT := {"hand":[0,6,7],"armor_glint":[0],"spidereyes":[0],"terrain":[0,6,7],"entities":[0,6,7],"water":[0,6,7],"clouds":[0,6],"weather":[0],"skybasic":[0]}

static func classify(obj: Node) -> String:
	return obj.get_meta("iris_program","entities" if obj.has_meta("iris_entity_id") else "terrain")

var path := ""
var error := ""
var blocks := {}
var locations := {}
var sources := RDShaderSource.new()
var batches := []
var vertices := PackedFloat32Array()
var rd: RenderingDevice
var owned := []
var targets := []
var framebuffer: RID
var pipeline: RID
var shader: RID
var uniforms := {}
var size := Vector2i.ZERO
var shadow: RefCounted
signal ready(ok: bool)

func setup(scene: Node, zip: String, capture: RefCounted, kind := "terrain") -> bool:
	path = zip
	shadow = capture
	family = kind
	var pack := preload("pack.gd").new()
	if pack.archive.open(zip) != OK: return false
	pack.remaining = 4194304
	pack.expanded = 16777216
	for entry in pack.archive.get_files(): pack.files[entry] = null
	if pack.files.has("shaders/shaders.properties"):
		options.parse(pack.archive.read_file("shaders/shaders.properties").get_string_from_utf8(),"world0")
	for ext in ["vsh","fsh"]:
		var pp := preload("preprocess.gd").new()
		var src := pp.run(pack.expand("shaders/world0/gbuffers_"+family+"."+ext,[]))
		error = pack.error + pp.error
		if error != "": return false
		if ext == "vsh": sources.source_vertex = translate(src,true)
		else:
			var outputs := pack.targets(src)
			if outputs.is_empty() and not pack.error: outputs = [0]
			if outputs != MRT[family]: error = "Unexpected targets for " + family
			else: sources.source_fragment = translate(src,false)
		if error != "": return false
	pack.archive.close()
	var needed := {}
	var nodes := scene.find_children("*","GeometryInstance3D",true,false)
	nodes.sort_custom(func(a,b): return Stream.frozen(a) and not Stream.frozen(b))
	for obj in nodes:
		if not (obj is MeshInstance3D or obj is MultiMeshInstance3D): continue
		if obj.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
		if not obj.is_visible_in_tree() or not obj.get_meta("iris_terrain",true): continue
		var mm: MultiMesh = obj.multimesh if obj is MultiMeshInstance3D else null
		if obj is MultiMeshInstance3D and (not mm or mm.transform_format != MultiMesh.TRANSFORM_3D or not mm.instance_count): continue
		var mesh: Mesh = mm.mesh if mm else obj.mesh
		if not mesh: continue
		var label := classify(obj)
		needed[label] = true
		if family != label: continue
		var first := batches.size()
		for i in mesh.get_surface_count(): _surface(obj,mesh,i)
		if batches.size() > first:
			var limit := mm.instance_count if mm else 1
			groups.append([weakref(obj),mm,limit])
			capacity += limit
	if family == "terrain":
		for label in ["entities","skybasic"]+AFTER_ENTITIES:
			if not needed.has(label): continue
			var child: RefCounted = get_script().new()
			if not await child.setup(scene,zip,capture,label):
				error = "gbuffers_"+label+": "+child.error
				return false
			if label == "entities": entities = child
			layers[label] = child
	if batches.is_empty():
		error = "No eligible opaque triangle meshes"
		return false
	initial = instances_data.prepare(groups,capacity)
	RenderingServer.call_on_render_thread(_upload)
	return await ready

func translate(src: String, vs: bool) -> String:
	var re := RegEx.new()
	re.compile(r"\b(?:float|vec[234])\s+round\s*\(")
	if re.search(src):
		re.compile(r"\bround\b")
		src = re.sub(src,"irisLegacyRound",true)
	var slot := 1 if vs else 2
	if not vs:
		re.compile(r"\buniform\s+int\s+entityId\s*;")
		src = re.sub(src,"")
	if vs and family in ["weather","skybasic","spidereyes","armor_glint"]:
		src = "uniform mat4 gbufferProjection, gbufferModelView; uniform vec3 cameraPosition, skyColor;\n"+src
	if not vs and family == "skybasic":
		src = src.replace("gl_FragCoord","vec4(gl_FragCoord.x,viewHeight-gl_FragCoord.y,gl_FragCoord.zw)")
	if vs and family == "water":
		re.compile(r"\buniform\s+sampler2D\s+lightmap\s*;")
		src = re.sub(src,"layout(set=0,binding=4) uniform sampler2D lightmap;")
	var block := preload("uniforms.gd").new()
	src = block.extract(src)
	error = block.error
	if error != "": return ""
	blocks[slot] = block
	if block.bytes.is_empty():
		block.bytes.resize(16)
		block.declaration = "vec4 irisPadding;"
	var header := "#version 450\nlayout(std140,set=0,binding=%d) uniform Scene%d {\n%s};\n" % [slot,slot,block.declaration]
	re.compile(r"\b(flat\s+)?varying\s+(float|vec[234])\s+(\w+)\s*;")
	for m in re.search_all(src):
		var k := m.get_string(2)+" "+m.get_string(3)
		if vs: locations[k] = locations.size()
		if not locations.has(k):
			error = "Unlinked: "+k
			return ""
		src = src.replace(m.get_string(),"layout(location=%d) %s%s %s;" % [locations[k],m.get_string(1),"out" if vs else "in",k])
	header += "layout(location=%d) flat %s int entityId;\n" % [locations.size(),"out" if vs else "in"]
	if vs:
		re.compile(r"\battribute\s+vec4\s+mc_Entity\s*;")
		src = re.sub(src,"")
		re.compile(r"gl_TextureMatrix\s*\[\s*[01]\s*\]")
		src = re.sub(src,"mat4(1.)",true)
		re.compile(r"\bvoid\s+main\s*\(")
		src = re.sub(src,"void terrainMain(")
		for key in ["NormalMatrix","Normal","Vertex","Color","ModelViewMatrix","MultiTexCoord0","MultiTexCoord1"]:
			src = src.replace("gl_"+key,"iris"+key)
		header += "#define texture2D texture\n"
		if family == "skybasic": header += "#define SKY_SCREEN\n"
		return header + """
struct Point { vec4 posId; vec4 normal; vec4 uvLight; vec4 color; };
layout(std430,set=0,binding=0) readonly buffer MeshData { Point points[]; };
struct Instance { mat4 model; vec4 tint; };
layout(std430,set=0,binding=6) readonly buffer Instances { Instance bodies[]; };
layout(push_constant) uniform Start { ivec4 index; } draw;
vec4 irisVertex, irisColor, irisMultiTexCoord0, irisMultiTexCoord1, mc_Entity;
vec3 irisNormal;
#define irisNormalMatrix mat3(gbufferModelView)
#define irisModelViewMatrix gbufferModelView
vec4 irisProject(){
#ifdef SKY_SCREEN
 return vec4(irisVertex.xy,1.,1.);
#else
 return gbufferProjection*gbufferModelView*irisVertex;
#endif
}
""" + src.replace("ftransform()","irisProject()") + """
void main(){
 entityId=draw.index.y;
 Point p=points[gl_VertexIndex+draw.index.x];
 Instance body=bodies[draw.index.z+gl_InstanceIndex];
 irisVertex=body.model*vec4(p.posId.xyz,1.);
 irisVertex.xyz-=cameraPosition;
 mc_Entity=vec4(p.posId.w,0.,0.,0.);
 irisColor=p.color*body.tint;
 irisNormal=normalize(transpose(inverse(mat3(body.model)))*p.normal.xyz);
 irisMultiTexCoord0=vec4(p.uvLight.xy,0.,1.);
 irisMultiTexCoord1=vec4(p.uvLight.zw,0.,1.);
#ifdef SKY_SCREEN
 irisVertex.xy=p.posId.xy;
 irisColor=vec4(skyColor,1.);
#endif
 terrainMain();
 gl_Position.y=-gl_Position.y;
 gl_Position.z=(gl_Position.z+gl_Position.w)*.5;
}
"""
	var samplers := ["gtexture","lightmap","shadowtex1"]
	for i in 3:
		re.compile("\\buniform\\s+sampler2D\\s+"+samplers[i]+"\\s*;")
		src = re.sub(src,"layout(set=0,binding=%d) uniform sampler2D %s;" % [3+i,samplers[i]])
		header += "layout(location=%d) out vec4 terrain%d;\n" % [i,i]
		re.compile("gl_FragData\\s*\\[\\s*%d\\s*\\]" % i)
		src = re.sub(src,"terrain%d" % i,true)
	return header + "#define texture2D texture\n" + src

func _surface(obj: GeometryInstance3D, mesh: Mesh, i: int):
	if mesh is ArrayMesh and mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES: return
	var material := obj.material_override
	if not material: material = obj.get_active_material(i) if obj is MeshInstance3D else mesh.surface_get_material(i)
	if obj.has_meta("iris_material"): material = obj.get_meta("iris_material")
	var mat := material as BaseMaterial3D
	if material and (not mat or (family in ["terrain","entities"] and mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED)): return
	var a := mesh.surface_get_arrays(i)
	if a[Mesh.ARRAY_NORMAL] == null: return
	var indices = a[Mesh.ARRAY_INDEX]
	var count: int = indices.size() if indices != null and not indices.is_empty() else a[Mesh.ARRAY_VERTEX].size()
	var start := vertices.size()/16
	var tint := mat.albedo_color if mat else Color.WHITE
	var id := float(obj.get_meta("iris_block_id",0))
	var light: Vector2 = obj.get_meta("iris_light_uv",Vector2(.03125,.96875))
	var use_uv2: bool = obj.get_meta("iris_light_uv2",false) and a[Mesh.ARRAY_TEX_UV2] != null
	var data := PackedFloat32Array()
	data.resize(count*16)
	for j in count:
		var k: int = indices[j] if indices != null and not indices.is_empty() else j
		var p: Vector3 = a[Mesh.ARRAY_VERTEX][k]
		var n: Vector3 = a[Mesh.ARRAY_NORMAL][k]
		var uv: Vector2 = a[Mesh.ARRAY_TEX_UV][k] if a[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO
		if use_uv2: light = a[Mesh.ARRAY_TEX_UV2][k]
		var c := tint
		if mat and mat.vertex_color_use_as_albedo and a[Mesh.ARRAY_COLOR] != null: c *= a[Mesh.ARRAY_COLOR][k]
		var b := j*16
		data[b]=p.x; data[b+1]=p.y; data[b+2]=p.z; data[b+3]=id
		data[b+4]=n.x; data[b+5]=n.y; data[b+6]=n.z
		data[b+8]=uv.x; data[b+9]=uv.y; data[b+10]=light.x; data[b+11]=light.y
		data[b+12]=c.r; data[b+13]=c.g; data[b+14]=c.b; data[b+15]=c.a
	if use_uv2 and obj.get_meta("iris_dynamic_light",false):
		relight[[obj.get_instance_id(),i]] = [start*64,data,indices,a[Mesh.ARRAY_VERTEX].size()]
	vertices.append_array(data)
	batches.append([PackedInt32Array([start,int(obj.get_meta("iris_entity_id",0)),capacity,0]).to_byte_array(),count,mat.albedo_texture if mat else null,groups.size()])

func snapshot() -> Array:
	return instances_data.delta()

func stream() -> bool:
	var packet := snapshot()
	if packet.is_empty(): return false
	var updates := {}
	for label in layers:
		updates[label] = layers[label].snapshot()
		if updates[label].is_empty(): return false
	RenderingServer.call_on_render_thread(_apply.bind(packet,updates))
	return true

func _apply(packet: Array, updates: Dictionary):
	if not instances_data.apply(rd,instance_buffer,counts,packet): push_error("Instance upload failed")
	elif family in SORTED: _positions(packet[0],instances_data.base)
	for label in updates: layers[label]._apply(updates[label],{})

func _upload():
	rd = RenderingServer.get_rendering_device()
	var ok := _init_gpu()
	vertices.clear()
	call_deferred("emit_signal","ready",ok)

func _binding(binding: int, kind: int, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.binding = binding
	u.uniform_type = kind
	for rid in ids: u.add_id(rid)
	return u

func _init_gpu() -> bool:
	var spv := rd.shader_compile_spirv_from_source(sources)
	error = spv.compile_error_vertex + spv.compile_error_fragment
	if not error.is_empty(): return false
	shader = rd.shader_create_from_spirv(spv)
	owned.append(shader)
	if not shader.is_valid(): return false
	var data := vertices.to_byte_array()
	var mesh := rd.storage_buffer_create(data.size(),data)
	mesh_buffer = mesh
	owned.append(mesh)
	var common: Array[RDUniform] = [_binding(0,RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER,[mesh])]
	if initial.is_empty(): return false
	instance_buffer = rd.storage_buffer_create(initial[0].size(),initial[0])
	if not instance_buffer.is_valid(): return false
	owned.append(instance_buffer)
	counts = initial[1]
	if family in SORTED:
		centers.resize(capacity)
		_positions(initial[0],0)
	initial.clear()
	common.append(_binding(6,RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER,[instance_buffer]))
	for slot in blocks:
		var buf := rd.uniform_buffer_create(blocks[slot].bytes.size())
		owned.append(buf)
		uniforms[slot] = buf
		common.append(_binding(slot,RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER,[buf]))
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var white := rd.texture_create(fmt,RDTextureView.new(),[PackedByteArray([255,255,255,255])])
	var gradient := Image.create(16,16,false,Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			gradient.set_pixel(x,y,Color(.06,.07,.1)+Color(.7,.8,.9)*(y/15.)+Color(.94,.64,.3)*(x/15.))
	fmt.width = 16
	fmt.height = 16
	fmt.usage_bits |= RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	light = rd.texture_create(fmt,RDTextureView.new(),[gradient.get_data()])
	var sampler := rd.sampler_create(RDSamplerState.new())
	owned.append_array([white,light,sampler])
	common.append(_binding(4,RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,[sampler,light]))
	common.append(_binding(5,RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,[sampler,shadow.maps.shadowtex1[0]]))
	if RID() in owned: return false
	for batch in batches:
		var tex: RID = RenderingServer.texture_get_rd_texture(batch[2].get_rid()) if batch[2] else white
		var bindings := common.duplicate()
		bindings.append(_binding(3,RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,[sampler,tex]))
		var set_id := UniformSetCacheRD.get_cache(shader,0,bindings)
		if not set_id.is_valid(): return false
		batch.append(set_id)
	return true

func _resize(res: Vector2i) -> bool:
	for rid in targets: rd.free_rid(rid)
	targets.clear()
	var fmt := RDTextureFormat.new()
	fmt.width = res.x
	fmt.height = res.y
	for i in 4:
		fmt.format = RenderingDevice.DATA_FORMAT_D32_SFLOAT if i==3 else RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | (RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT if i==3 else RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT)
		var tex := rd.texture_create(fmt,RDTextureView.new())
		if not tex.is_valid(): return false
		targets.append(tex)
	framebuffer = rd.framebuffer_create(targets)
	if not framebuffer.is_valid(): return false
	return _pipeline(framebuffer)

func _pipeline(fb: RID) -> bool:
	if not pipeline.is_valid():
		var depth := RDPipelineDepthStencilState.new()
		depth.enable_depth_test = true
		depth.enable_depth_write = true
		depth.depth_compare_operator = RenderingDevice.COMPARE_OP_LESS
		var blend := RDPipelineColorBlendState.new()
		blend.attachments = [RDPipelineColorBlendStateAttachment.new(),RDPipelineColorBlendStateAttachment.new(),RDPipelineColorBlendStateAttachment.new()]
		if family in ["skybasic","spidereyes","armor_glint"]: depth.depth_compare_operator = RenderingDevice.COMPARE_OP_LESS_OR_EQUAL
		if family in ["skybasic","weather","clouds","spidereyes","armor_glint"]: depth.enable_depth_write = false
		for i in 3:
			var att := blend.attachments[i]
			if i >= MRT[family].size():
				att.write_r = false
				att.write_g = false
				att.write_b = false
				att.write_a = false
			elif i == 0 and family in ["armor_glint","spidereyes"]:
				att.enable_blend = true
				att.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_COLOR if family == "armor_glint" else RenderingDevice.BLEND_FACTOR_SRC_ALPHA
				att.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
				att.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ZERO
				att.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
			elif i == 0 and family in ["water","weather","clouds"]:
				att.enable_blend = true
				att.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_ALPHA
				att.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
				att.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
				att.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
			if i < MRT[family].size() and not options.apply_blend("gbuffers_"+family,MRT[family][i],att):
				push_error("Unsupported blend for gbuffers_"+family)
				return false
		pipeline = rd.render_pipeline_create(shader,rd.framebuffer_get_format(fb),RenderingDevice.INVALID_ID,RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,RDPipelineRasterizationState.new(),RDPipelineMultisampleState.new(),depth,blend)
		if not pipeline.is_valid(): return false
	return true

func draw(res: Vector2i, camera: Transform3D, frame: Dictionary) -> bool:
	if size != res:
		if not _resize(res): return false
		for layer in layers.values():
			if not layer._pipeline(framebuffer): return false
		size = res
	var values := frame.duplicate()
	var rot := Transform3D(camera.basis,Vector3.ZERO)
	values.gbufferModelView = Projection(rot.inverse())
	values.gbufferModelViewInverse = Projection(rot)
	values.shadowModelView = Projection(shadow.view * Transform3D(Basis(),camera.origin))
	values.shadowLightPosition = camera.basis.inverse()*shadow.view.basis.inverse().z*100.
	values.sunPosition = values.shadowLightPosition
	values.fogStart = frame.get("fogStart",40.)
	values.fogEnd = frame.get("fogEnd",160.)
	_update(values)
	values.moonPosition = frame.get("moonPosition",-values.sunPosition)
	for label in layers:
		var uniforms_for_layer := values.duplicate()
		if label in ["skybasic","clouds"]: uniforms_for_layer.fogEnd = frame.get("skyFogEnd",frame.far)
		layers[label]._update(uniforms_for_layer)
	var zero := Color(0,0,0,0)
	var list := rd.draw_list_begin(framebuffer,RenderingDevice.DRAW_CLEAR_ALL,[zero,zero,zero],1.)
	if layers.has("skybasic"): layers.skybasic._issue(list)
	_issue(list)
	if entities: entities._issue(list)
	for label in AFTER_ENTITIES:
		if layers.has(label): layers[label]._issue(list,camera)
	rd.draw_list_end()
	return true

func _update(values: Dictionary):
	for slot in blocks:
		var bytes: PackedByteArray = blocks[slot].encode(values)
		rd.buffer_update(uniforms[slot],0,bytes.size(),bytes)

func _positions(data: PackedByteArray, offset: int):
	for i in data.size()/80:
		var b := i*80+48
		centers[offset+i] = Vector3(data.decode_float(b),data.decode_float(b+4),data.decode_float(b+8))

func _ordered(camera: Transform3D) -> Array:
	var ordered := []
	for batch in batches:
		var base: int = batch[0].decode_s32(8)
		for i in counts[batch[3]]:
			var z := camera.basis.z.dot(centers[base+i]-camera.origin)
			ordered.append([z,ordered.size(),batch,base+i])
	ordered.sort_custom(func(a,b): return a[0]<b[0] or (a[0]==b[0] and a[1]<b[1]))
	return ordered

func _issue(list: int, camera := Transform3D.IDENTITY):
	rd.draw_list_bind_render_pipeline(list,pipeline)
	if family in SORTED and capacity > 1:
		var previous := RID()
		for item in _ordered(camera):
			var batch: Array = item[2]
			if previous != batch[4]:
				previous = batch[4]
				rd.draw_list_bind_uniform_set(list,previous,0)
			var push: PackedByteArray = batch[0].duplicate()
			push.encode_s32(8,item[3])
			rd.draw_list_set_push_constant(list,push,16)
			rd.draw_list_draw(list,false,1,batch[1])
		return
	for batch in batches:
		var n := counts[batch[3]]
		if n == 0: continue
		rd.draw_list_bind_uniform_set(list,batch[4],0)
		rd.draw_list_set_push_constant(list,batch[0],16)
		rd.draw_list_draw(list,false,n,batch[1])

func _notification(what: int):
	if what == NOTIFICATION_PREDELETE and rd:
		for rid in targets: rd.free_rid(rid)
		for rid in owned:
			if rid.is_valid(): rd.free_rid(rid)

func upload_lightmap(data: PackedByteArray):
	if rd.texture_update(light,0,data) != OK: push_error("Lightmap upload failed")
	for layer in layers.values(): layer.upload_lightmap(data)

# Main thread. Retain only opted-in surfaces, indexed by instance ID and surface.
func update_light_uv(obj: MeshInstance3D, surface: int, uv: PackedVector2Array) -> bool:
	if not is_instance_valid(obj): return false
	var part: Array = relight.get([obj.get_instance_id(),surface],[])
	if part.is_empty() or uv.size()!=part[3]: return false
	var data: PackedFloat32Array = part[1]
	for j in data.size()/16:
		var k: int = part[2][j] if part[2]!=null and not part[2].is_empty() else j
		data[j*16+10] = uv[k].x
		data[j*16+11] = uv[k].y
	RenderingServer.call_on_render_thread(_patch_light.bind(part[0],data.to_byte_array()))
	return true

func _patch_light(offset: int, data: PackedByteArray):
	if rd.buffer_update(mesh_buffer,offset,data.size(),data)!=OK: push_error("Light UV upload failed")
