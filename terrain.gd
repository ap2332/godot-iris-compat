extends RefCounted
var settings: RefCounted
var overrides := {}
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
var skins := preload("skin_stream.gd").new()
var palette: RID
var entities: RefCounted
var layers := {}
var family := "terrain"
const AFTER_ENTITIES := ["hand","spidereyes","armor_glint","clouds","water","weather"]
# Physical attachments follow the terrain pass; each layer maps local output
# locations to that shared layout by logical colortex ID.
var layout_ids := []
var writes := []

static func classify(obj: Node) -> String:
	return obj.get_meta("iris_program","entities" if obj.has_meta("iris_entity_id") else "terrain")

var path := ""
var error := ""
var blocks := {}
var locations := {}
var fog_coord := false
var mid4 := false
var next_location := 0
var sources := RDShaderSource.new()
var batches := []
var stride := 16
var vertices := PackedFloat32Array()
var rd: RenderingDevice
var owned := []
var targets := []
var opaque_depth := RID()
var depth_slot := -1
var depth_sampler := RID()
var pending_sets := []
var scene_slots := {}
var late := false
var late_camera := Transform3D.IDENTITY
var images := {}
var framebuffer: RID
var pipeline: RID
var resolved_program := ""
var shader: RID
var uniforms := {}
var size := Vector2i.ZERO
var shadow: RefCounted
signal ready(ok: bool)

# Use a fresh adapter for each program pair, even for compile-only diagnostics.
func read_pair(zip: String, kind := "terrain", shared := [], plan_only := false) -> bool:
	path = zip
	family = kind
	var pack := preload("pack.gd").new()
	if settings and settings.path == zip:
		pack.settings = settings
		pack.overrides = overrides
	if pack.archive.open(zip) != OK: return false
	pack.remaining = 4194304
	pack.expanded = 16777216
	for entry in pack.archive.get_files(): pack.files[entry] = null
	if pack.files.has("shaders/shaders.properties"):
		var props := pack.archive.read_file("shaders/shaders.properties").get_string_from_utf8()
		options.parse(props,"world0")
		pack.resources.index_properties(props)
	var base := ""
	var chain := [family]
	if family == "entities": chain.append_array(["textured_lit","textured","basic"])
	for candidate in chain:
		var key: String = "gbuffers_"+candidate
		if options.disabled(key): continue
		for root in ["shaders/world0/","shaders/"]:
			if pack.files.has(root+key+".vsh") and pack.files.has(root+key+".fsh"):
				base = root+key
				resolved_program = key
				break
		if base!="": break
	if base=="":
		error = "No active pair for gbuffers_"+family
		return false
	for ext in ["vsh","fsh"]:
		if plan_only and ext == "vsh": continue
		var pp := preload("preprocess.gd").new()
		var src := pp.run(pack.expand(base+"."+ext,[]))
		error = pack.error + pp.error
		if error != "": return false
		if ext == "vsh": sources.source_vertex = translate(src,true)
		else:
			writes = pack.targets(src)
			error = pack.error
			if error != "": return false
			if plan_only:
				pack.archive.close()
				for id in writes:
					if id not in shared: shared.append(id)
				if shared.size() > 8: error = "Combined geometry layout exceeds eight attachments"
				return error.is_empty()
			layout_ids = writes.duplicate() if shared.is_empty() else shared
			if layout_ids.is_empty() or layout_ids.size() > 8:
				error = "Expected one to eight terrain attachments"
				return false
			for id in writes:
				if id not in layout_ids:
					error = "Layer requests colortex%d outside terrain layout" % id
					return false
			sources.source_fragment = translate(src,false)
		if error != "": return false
	for key in textures:
		var image := pack.resources.geometry(pack.archive,"gbuffers",key,textures[key][1])
		if pack.resources.error != "":
			error = pack.resources.error
			return false
		if not image.is_empty(): images[key] = image
	pack.archive.close()
	return true

func setup(scene: Node, zip: String, capture: RefCounted, kind := "terrain", shared := []) -> bool:
	shadow = capture
	family = kind
	var eligible := []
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
		eligible.append([obj,mesh,mm])
	# Plan the exact active union before translating any fragment outputs.
	if kind == "terrain" and not needed.is_empty() and needed.size() > 1:
		shared = []
		for label in ["terrain","entities","skybasic"] + AFTER_ENTITIES:
			if not needed.has(label): continue
			var plan: RefCounted = get_script().new()
			plan.settings = settings
			plan.overrides = overrides
			if not plan.read_pair(zip,label,shared,true):
				error = "gbuffers_"+label+": "+plan.error
				return false
	if not read_pair(zip,kind,shared): return false
	for entry in eligible:
		var obj: GeometryInstance3D = entry[0]
		var mesh: Mesh = entry[1]
		var mm: MultiMesh = entry[2]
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
			child.settings = settings
			child.overrides = overrides
			if not await child.setup(scene,zip,capture,label,layout_ids):
				error = "gbuffers_"+label+": "+child.error
				return false
			if label == "entities": entities = child
			layers[label] = child
			if label in SORTED and not child.scene_slots.is_empty(): late = true
	if batches.is_empty():
		error = "No eligible opaque triangle meshes"
		return false
	if skins.error:
		error = skins.error
		return false
	initial = instances_data.prepare(groups,capacity)
	initial.append(skins.pose())
	RenderingServer.call_on_render_thread(_upload)
	return await ready

# A program pair shares descriptor slots. Reserve 0..6 for scene data.
const LEGACY_TEXTURES := "#define texture2D texture\n#define texture2DGradARB textureGrad\n#define texture2DLod textureLod\n#define shadow2D(s,p) vec4(texture(s,p))\n#define shadow2DLod(s,p,l) vec4(textureLod(s,p,l))\n"
var textures := {}

func _samplers(src: String) -> String:
	var re := RegEx.new()
	re.compile(r"\buniform\s+([iu]?sampler\w+)\s+(\w+(?:\s*,\s*\w+)*)\s*;")
	# Skip declaration-only inputs, never substitute dummy render targets.
	var body := re.sub(src,"",true)
	var token := RegEx.new()
	var out := ""
	var cursor := 0
	for m in re.search_all(src):
		out += src.substr(cursor,m.get_start()-cursor)
		cursor = m.get_end()
		var kind := m.get_string(1)
		for part in m.get_string(2).split(","):
			var key := part.strip_edges()
			token.compile("\\b"+key+"\\b"+("(?!\\s*\\()" if key == "texture" else ""))
			if not token.search(body): continue
			if not textures.has(key): textures[key] = [7+textures.size(),kind]
			if textures[key][1] != kind:
				error = "Conflicting geometry sampler types: "+key
				return ""
			out += "layout(set=0,binding=%d) uniform %s %s;\n" % [textures[key][0],kind,key]
	out += src.substr(cursor)
	if textures.has("texture"):
		re.compile(r"\btexture\b(?!\s*\()")
		out = re.sub(out,"irisAlbedoSampler",true)
	re.compile(r"\bsampler\b")
	return re.sub(out,"irisSamplerParam",true)

func translate(src: String, vs: bool) -> String:
	var re := RegEx.new()
	re.compile(r"\b(?:float|vec[234])\s+round\s*\(")
	if re.search(src):
		re.compile(r"\bround\b")
		src = re.sub(src,"irisLegacyRound",true)
	var slot := 1 if vs else 2
	# Legacy programs can rely on implicit OpenGL matrices. Supply missing
	# wrapper inputs without duplicating pack uniforms, including grouped names.
	re.compile(r"\buniform\s+int\s+entityId\s*;")
	if re.search(src):
		src = re.sub(src,"")
		re.compile(r"\bentityId\b")
		src = re.sub(src,"irisDrawEntity",true)
	if vs:
		re.compile(r"\b(?:attribute|in)\s+(?:vec[234])\s+(at_tangent|mc_midTexCoord|at_midBlock|mc_Entity)\s*;")
		for m in re.search_all(src):
			if m.get_string(1) != "mc_Entity": stride = 24
			if m.get_string(1) == "at_midBlock": mid4 = "vec4" in m.get_string()
		src = re.sub(src,"",true)
		re.compile(r"\battribute\s+int\s+blockEntityId\s*;")
		if re.search(src):
			src = re.sub(src,"")
			re.compile(r"\bblockEntityId\b")
			src = re.sub(src,"irisDrawEntity",true)
		var required := {"gbufferProjection":"mat4","gbufferModelView":"mat4","cameraPosition":"vec3"}
		if family == "skybasic": required.skyColor = "vec3"
		for name in required:
			re.compile("\\buniform\\s+"+required[name]+"\\s+[^;{}]*\\b"+name+"\\b")
			if not re.search(src): src = "uniform %s %s;\n" % [required[name],name]+src
	if not vs and family == "skybasic":
		src = src.replace("gl_FragCoord","vec4(gl_FragCoord.x,viewHeight-gl_FragCoord.y,gl_FragCoord.zw)")
	src = _samplers(preload("pack.gd").legacy_fog(src))
	if error != "": return ""
	var block := preload("uniforms.gd").new()
	src = block.extract(src)
	error = block.error
	if error != "": return ""
	blocks[slot] = block
	if block.bytes.is_empty():
		block.bytes.resize(16)
		block.declaration = "vec4 irisPadding;"
	var header := "#version 450\nlayout(std140,set=0,binding=%d) uniform Scene%d {\n%s};\n" % [slot,slot,block.declaration]
	var direction := "out" if vs else "in"
	# Only standalone interface declarations, never function parameters.
	re.compile(r"(?m)^[ \t]*((?:flat|smooth|noperspective)\s+)?(?:varying|"+direction+r")\s+(float|int|uint|[iu]?vec[234]|mat[234](?:x[234])?)\s+(\w+(?:\s*,\s*\w+)*)\s*;")
	var linked := ""
	var cursor := 0
	for m in re.search_all(src):
		linked += src.substr(cursor,m.get_start()-cursor)
		cursor = m.get_end()
		var kind := m.get_string(2)
		var qualifier := m.get_string(1).strip_edges()
		if qualifier == "smooth": qualifier = ""
		for item in m.get_string(3).split(","):
			var field := kind+" "+item.strip_edges()
			var key := qualifier+" "+field
			if vs:
				locations[key] = next_location
				next_location += kind.substr(3,1).to_int() if kind.begins_with("mat") else 1
			if not locations.has(key):
				error = "Unlinked: "+field
				return ""
			linked += "layout(location=%d) %s %s %s;\n" % [locations[key],qualifier,direction,field]
	src = linked + src.substr(cursor)
	header += "layout(location=%d) flat %s int irisDrawEntity;\n" % [next_location,direction]
	if vs: fog_coord = "gl_FogFragCoord" in src
	if fog_coord:
		header += "layout(location=%d) %s float irisFogCoord;\n" % [next_location+1,direction]
		src = src.replace("gl_FogFragCoord","irisFogCoord")
	if vs:
		if mid4: header += "#define IRIS_MID4\n"
		re.compile(r"gl_TextureMatrix\s*\[\s*[01]\s*\]")
		src = re.sub(src,"mat4(1.)",true)
		re.compile(r"\bvoid\s+main\s*\(")
		src = re.sub(src,"void terrainMain(")
		src = src.replace("gl_ModelViewProjectionMatrix","(gbufferProjection*gbufferModelView)")
		for key in ["ProjectionMatrix","NormalMatrix","Normal","Vertex","Color","ModelViewMatrix","MultiTexCoord0","MultiTexCoord1"]:
			src = src.replace("gl_"+key,"iris"+key)
		header += LEGACY_TEXTURES
		if family == "skybasic": header += "#define SKY_SCREEN\n"
		if stride == 24: header += "#define IRIS_EXTENDED_VERTEX\n"
		return header + """
struct Point { vec4 posId; vec4 normal; vec4 uvLight; vec4 color;
#ifdef IRIS_EXTENDED_VERTEX
 vec4 tangent; vec4 atlas;
#endif
};
#ifdef IRIS_EXTENDED_VERTEX
vec4 at_tangent, mc_midTexCoord;
#ifdef IRIS_MID4
vec4 at_midBlock;
#else
vec3 at_midBlock;
#endif
#endif
layout(std430,set=0,binding=0) readonly buffer MeshData { Point points[]; };
struct Instance { mat4 model; vec4 tint; };
layout(std430,set=0,binding=6) readonly buffer Instances { Instance bodies[]; };
layout(push_constant) uniform Start { ivec4 index; ivec4 skin; } draw;
""" + preload("skin_stream.gd").GLSL + """
vec4 irisVertex, irisColor, irisMultiTexCoord0, irisMultiTexCoord1, mc_Entity;
vec3 irisNormal;
#define irisProjectionMatrix gbufferProjection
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
 irisDrawEntity=draw.index.y;
 Point p=points[gl_VertexIndex+draw.index.x];
 Instance body=bodies[draw.index.z+gl_InstanceIndex];
 if(draw.skin.y>0) body.model=body.model*irisDeform(draw.skin.xy);
 irisVertex=body.model*vec4(p.posId.xyz,1.);
 irisVertex.xyz-=cameraPosition;
 mc_Entity=vec4(p.posId.w,0.,0.,0.);
 irisColor=p.color*body.tint;
 irisNormal=normalize(transpose(inverse(mat3(body.model)))*p.normal.xyz);
#ifdef IRIS_EXTENDED_VERTEX
 at_tangent=vec4(normalize(mat3(body.model)*p.tangent.xyz),p.tangent.w*sign(determinant(mat3(body.model))));
 mc_midTexCoord=vec4(p.atlas.xy,0.,1.);
 #ifdef IRIS_MID4
 at_midBlock.w=float(draw.index.w)/15.;
 #endif
 at_midBlock.xyz=mat3(body.model)*vec3(p.atlas.zw,p.normal.w)*64.;
#endif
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
	# Modern explicit outputs already declare their storage. Route their names
	# through the same physical attachments as legacy gl_FragData indices.
	re.compile(r"layout\s*\(\s*location\s*=\s*(\d+)\s*\)\s*out\s+vec4\s+(\w+)\s*;")
	var outputs := {}
	for m in re.search_all(src):
		var index := m.get_string(1).to_int()
		if index >= writes.size() or outputs.has(index):
			error = "Duplicate or unmapped fragment output %d" % index
			return ""
		outputs[index] = m.get_string(2)
	src = re.sub(src,"",true)
	# RD requires a complete output mask. Unused locations have all writes
	# disabled by _pipeline, preserving the earlier layer's pixels.
	for i in layout_ids.size():
		if layout_ids[i] not in writes:
			header += "layout(location=%d) out vec4 irisMasked%d;\n" % [i,i]
	if writes.size() == 1: src = src.replace("gl_FragColor","gl_FragData[0]")
	for i in writes.size():
		header += "layout(location=%d) out vec4 %s;\n" % [layout_ids.find(writes[i]),outputs.get(i,"terrain%d" % i)]
		re.compile("gl_FragData\\s*\\[\\s*%d\\s*\\]" % i)
		src = re.sub(src,"terrain%d" % i,true)
	return header + LEGACY_TEXTURES + src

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
	var start := vertices.size()/stride
	var tint := mat.albedo_color if mat else Color.WHITE
	var id := float(obj.get_meta("iris_block_id",0))
	var light: Vector2 = obj.get_meta("iris_light_uv",Vector2(.03125,.96875))
	var use_uv2: bool = obj.get_meta("iris_light_uv2",false) and a[Mesh.ARRAY_TEX_UV2] != null
	var data := PackedFloat32Array()
	data.resize(count*stride)
	var mid_uv: Vector2 = obj.get_meta("iris_mid_uv",Vector2(.5,.5))
	var center: Vector3 = obj.get_meta("iris_block_center",mesh.get_aabb().get_center())
	var tangents = a[Mesh.ARRAY_TANGENT]
	for j in count:
		var k: int = indices[j] if indices != null and not indices.is_empty() else j
		var p: Vector3 = a[Mesh.ARRAY_VERTEX][k]
		var n: Vector3 = a[Mesh.ARRAY_NORMAL][k]
		var uv: Vector2 = a[Mesh.ARRAY_TEX_UV][k] if a[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO
		if use_uv2: light = a[Mesh.ARRAY_TEX_UV2][k]
		var c := tint
		if mat and mat.vertex_color_use_as_albedo and a[Mesh.ARRAY_COLOR] != null: c *= a[Mesh.ARRAY_COLOR][k]
		var b := j*stride
		data[b]=p.x; data[b+1]=p.y; data[b+2]=p.z; data[b+3]=id
		data[b+4]=n.x; data[b+5]=n.y; data[b+6]=n.z
		data[b+8]=uv.x; data[b+9]=uv.y; data[b+10]=light.x; data[b+11]=light.y
		data[b+12]=c.r; data[b+13]=c.g; data[b+14]=c.b; data[b+15]=c.a
		if stride == 24:
			if tangents != null and tangents.size() >= k*4+4:
				for col in 4: data[b+16+col] = tangents[k*4+col]
			else:
				var tangent := (Vector3.UP if abs(n.y)<.99 else Vector3.RIGHT).cross(n).normalized()
				data[b+16]=tangent.x; data[b+17]=tangent.y; data[b+18]=tangent.z; data[b+19]=1.
			data[b+20]=mid_uv.x; data[b+21]=mid_uv.y
			data[b+22]=center.x-p.x; data[b+23]=center.y-p.y; data[b+7]=center.z-p.z
	if use_uv2 and obj.get_meta("iris_dynamic_light",false):
		relight[[obj.get_instance_id(),i]] = [start*stride*4,data,indices,a[Mesh.ARRAY_VERTEX].size()]
	vertices.append_array(data)
	var maps := {"albedo":mat.albedo_texture if mat else null,
		"normals":obj.get_meta("iris_normals") if obj.has_meta("iris_normals") else (mat.normal_texture if mat else null),
		"specular":obj.get_meta("iris_specular") if obj.has_meta("iris_specular") else null}
	var skin := skins.append(obj,a,count)
	batches.append([PackedInt32Array([start,int(obj.get_meta("iris_entity_id",0)),capacity,clampi(int(obj.get_meta("iris_emission",0)),0,15),skin.x,skin.y,0,0]).to_byte_array(),count,maps,groups.size()])

func snapshot() -> Array:
	var changes := instances_data.delta()
	if not changes.is_empty() and skins.size:
		var pose := skins.pose()
		if pose.is_empty(): return []
		changes.append(pose)
	return changes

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
	if packet.size()>2 and rd.buffer_update(palette,0,packet[2].size(),packet[2]) != OK: push_error("Bone upload failed")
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
	if skins.weights.is_empty(): skins.weights.resize(2)
	for binding in [4,5]:
		var payload: PackedByteArray = skins.weights.to_byte_array() if binding==4 else initial[2]
		if payload.is_empty(): return false
		var handle := rd.storage_buffer_create(payload.size(),payload)
		if not handle.is_valid(): return false
		owned.append(handle)
		if binding==5: palette = handle
		common.append(_binding(binding,RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER,[handle]))
	skins.weights.clear()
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
	var defaults := {"albedo":white}
	var values := {"normals":[128,128,255,255],"specular":[0,0,0,0]}
	fmt.width = 1
	fmt.height = 1
	for key in values:
		if textures.has(key):
			defaults[key] = rd.texture_create(fmt,RDTextureView.new(),[PackedByteArray(values[key])])
			owned.append(defaults[key])
	var materials := {}
	for key in textures:
		var slot: int = textures[key][0]
		var kind: String = textures[key][1]
		var ids := []
		if images.has(key) or key == "noisetex":
			ids = preload("textures.gd").upload(rd,images.get(key,[]))
			owned.append_array(ids)
		elif shadow.maps.has(key):
			var pair: Array = shadow.maps[key]
			if kind == "sampler2DShadow" and pair.size() == 3: ids = [pair[2],pair[0]]
			elif kind == "sampler2D": ids = [pair[1],pair[0]]
		elif kind == "sampler2D":
			match key:
				"texture","gtexture","tex","gcolor","normals","specular":
					materials[slot] = key if key in values else "albedo"
					continue
				"lightmap": ids = [sampler,light]
				"depthtex1":
					if family in SORTED:
						depth_slot = slot
						depth_sampler = sampler
						continue
		if ids.is_empty() and kind == "sampler2D":
			var id: int = {"gaux1":4,"gaux2":5,"gaux3":6,"gaux4":7}.get(key,-1)
			if key.begins_with("colortex") and key.substr(8).is_valid_int(): id = key.substr(8).to_int()
			if id >= 0 and id < 16:
				scene_slots[slot] = id
				continue
		if ids.is_empty():
			error = "No geometry input for %s %s" % [kind,key]
			return false
		common.append(_binding(slot,RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,ids))
	if RID() in owned: return false
	for batch in batches:
		var bindings := common.duplicate()
		for slot in materials:
			var key: String = materials[slot]
			var source = batch[2][key]
			var tex: RID = defaults[key]
			if source != null:
				if not source is Texture2D:
					error = "Expected Texture2D for "+key
					return false
				tex = RenderingServer.texture_get_rd_texture(source.get_rid())
				if not tex.is_valid(): return false
			bindings.append(_binding(slot,RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,[sampler,tex]))
		if depth_slot >= 0 or not scene_slots.is_empty():
			pending_sets.append(bindings)
			batch.append(RID())
			continue
		var set_id := UniformSetCacheRD.get_cache(shader,0,bindings)
		if not set_id.is_valid(): return false
		batch.append(set_id)
	return true

func _bind_scene(depth: RID, scene := {}, linear := RID()) -> bool:
	for i in pending_sets.size():
		var bindings: Array[RDUniform] = pending_sets[i].duplicate()
		if depth_slot >= 0: bindings.append(_binding(depth_slot,RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,[depth_sampler,depth]))
		for slot in scene_slots:
			if not scene.has(scene_slots[slot]): return false
			bindings.append(_binding(slot,RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE,[linear,scene[scene_slots[slot]]]))
		var id := UniformSetCacheRD.get_cache(shader,0,bindings)
		if not id.is_valid(): return false
		batches[i][4] = id
	return true

func _resize(res: Vector2i) -> bool:
	for rid in targets: rd.free_rid(rid)
	targets.clear()
	if opaque_depth.is_valid():
		rd.free_rid(opaque_depth)
		opaque_depth = RID()
	var fmt := RDTextureFormat.new()
	fmt.width = res.x
	fmt.height = res.y
	for i in layout_ids.size()+1:
		fmt.format = RenderingDevice.DATA_FORMAT_D32_SFLOAT if i==layout_ids.size() else RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | (RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT if i==layout_ids.size() else RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT)
		var tex := rd.texture_create(fmt,RDTextureView.new())
		if not tex.is_valid(): return false
		targets.append(tex)
	# The last format is D32, already in GL depth order (near=0).
	for layer in layers.values():
		if layer.depth_slot < 0: continue
		if not opaque_depth.is_valid():
			fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
			opaque_depth = rd.texture_create(fmt,RDTextureView.new())
		if not opaque_depth.is_valid() or (not late and not layer._bind_scene(opaque_depth)): return false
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
		var attachments: Array[RDPipelineColorBlendStateAttachment] = []
		for id in layout_ids: attachments.append(RDPipelineColorBlendStateAttachment.new())
		blend.attachments = attachments
		if family in ["skybasic","spidereyes","armor_glint"]: depth.depth_compare_operator = RenderingDevice.COMPARE_OP_LESS_OR_EQUAL
		if family in ["skybasic","weather","clouds","spidereyes","armor_glint"]: depth.enable_depth_write = false
		for i in layout_ids.size():
			var id: int = layout_ids[i]
			var att := blend.attachments[i]
			if id not in writes:
				att.write_r = false
				att.write_g = false
				att.write_b = false
				att.write_a = false
			elif id == 0 and family in ["armor_glint","spidereyes"]:
				att.enable_blend = true
				att.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_COLOR if family == "armor_glint" else RenderingDevice.BLEND_FACTOR_SRC_ALPHA
				att.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
				att.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ZERO
				att.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
			elif id == 0 and family in ["water","weather","clouds"]:
				att.enable_blend = true
				att.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_ALPHA
				att.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
				att.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
				att.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
			if id in writes and not options.apply_blend("gbuffers_"+family,id,att):
				push_error("Unsupported blend for gbuffers_"+family)
				return false
		pipeline = rd.render_pipeline_create(shader,rd.framebuffer_get_format(fb),RenderingDevice.INVALID_ID,RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,RDPipelineRasterizationState.new(),RDPipelineMultisampleState.new(),depth,blend)
		if not pipeline.is_valid(): return false
	return true

func draw(res: Vector2i, camera: Transform3D, frame: Dictionary, scene := {}, linear := RID()) -> bool:
	scene = scene.duplicate()
	if scene.has(-50): scene[0] = scene[-50]
	if not _bind_scene(RID(),scene,linear): return false
	for layer in layers.values():
		if layer.family in SORTED and (late or layer.depth_slot >= 0): continue
		if not layer._bind_scene(RID(),scene,linear): return false
	if size != res:
		if not _resize(res): return false
		for layer in layers.values():
			if late and layer.family in SORTED: continue
			if not layer._pipeline(framebuffer): return false
		size = res
	var values := frame.duplicate()
	var rot := Transform3D(camera.basis,Vector3.ZERO)
	values.viewSize = Vector2(res)
	values.pixelSize = Vector2.ONE/Vector2(res)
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
	var clears := PackedColorArray()
	for id in layout_ids: clears.append(Color(0,0,0,0))
	var list := rd.draw_list_begin(framebuffer,RenderingDevice.DRAW_CLEAR_ALL,clears,1.)
	if layers.has("skybasic"): layers.skybasic._issue(list)
	_issue(list)
	if entities: entities._issue(list)
	for label in AFTER_ENTITIES:
		if label == SORTED[0] and (opaque_depth.is_valid() or late):
			rd.draw_list_end()
			if opaque_depth.is_valid() and rd.texture_copy(targets.back(),opaque_depth,Vector3.ZERO,Vector3.ZERO,Vector3(res.x,res.y,1),0,0,0,0) != OK: return false
			if late:
				late_camera = camera
				return true
			list = rd.draw_list_begin(framebuffer,RenderingDevice.DRAW_DEFAULT_ALL)
		if layers.has(label): layers[label]._issue(list,camera)
	rd.draw_list_end()
	return true

# Bind the latest deferred ping-pong sides. Masked slots use separate
# attachments so a sampled image is never attached to the same draw.
func draw_late(scene: Dictionary, linear: RID) -> bool:
	for label in SORTED:
		if not layers.has(label): continue
		var layer: RefCounted = layers[label]
		var attachments: Array[RID] = []
		for i in layout_ids.size():
			var id: int = layout_ids[i]
			attachments.append(scene[id] if id in layer.writes else targets[i])
		attachments.append(targets.back())
		var fb := FramebufferCacheRD.get_cache_multipass(attachments,[],1)
		if not fb.is_valid() or not layer._pipeline(fb) or not layer._bind_scene(opaque_depth,scene,linear): return false
		var list := rd.draw_list_begin(fb)
		layer._issue(list,late_camera)
		rd.draw_list_end()
	return true

func _update(values: Dictionary):
	values.irisFog_start = values.fogStart
	values.irisFog_end = values.fogEnd
	values.irisFog_scale = 1.0/maxf(values.fogEnd-values.fogStart,.0001)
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
			rd.draw_list_set_push_constant(list,push,push.size())
			rd.draw_list_draw(list,false,1,batch[1])
		return
	for batch in batches:
		var n := counts[batch[3]]
		if n == 0: continue
		rd.draw_list_bind_uniform_set(list,batch[4],0)
		rd.draw_list_set_push_constant(list,batch[0],batch[0].size())
		rd.draw_list_draw(list,false,n,batch[1])

func _notification(what: int):
	if what == NOTIFICATION_PREDELETE and rd:
		if opaque_depth.is_valid(): rd.free_rid(opaque_depth)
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
	for j in data.size()/stride:
		var k: int = part[2][j] if part[2]!=null and not part[2].is_empty() else j
		data[j*stride+10] = uv[k].x
		data[j*stride+11] = uv[k].y
	RenderingServer.call_on_render_thread(_patch_light.bind(part[0],data.to_byte_array()))
	return true

func _patch_light(offset: int, data: PackedByteArray):
	if rd.buffer_update(mesh_buffer,offset,data.size(),data)!=OK: push_error("Light UV upload failed")
