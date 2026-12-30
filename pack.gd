extends RefCounted
var settings: RefCounted
var overrides := {}
## Trusted archives only. Index names first; decompress only reachable shader files.
var error := ""
var files := {}
var archive := ZIPReader.new()
var remaining := 0
var expanded := 0
var directory := ""
var supplied := {}
var comparisons := {}
var clearable := []
var empty_channels := []
var history := []
var persistent := []
var resources := preload("textures.gd").new()
var final_vertex := ""
var raster_terrain := false
var terrain_ids := []
const TERRAIN_BASE := -20
const TERRAIN_DEPTH := -9
var raster_sky := false
var bridge := ""
var blocks := {}
var inputs := {}
var outputs := {}
var disabled := []
var unhandled := []
var final_input := -1
const SHADOW_COLOR := -60
const PRE_COLOR := -50
static func pre(stage: String) -> bool:
	return stage.begins_with("begin") or stage.begins_with("shadowcomp") or stage.begins_with("prepare")

func load_zip(path: String, preview_input := -1, dimension := 0) -> Dictionary:
	error = ""
	final_vertex = ""
	unhandled.clear()
	disabled.clear()
	history.clear()
	clearable.clear()
	empty_channels.clear()
	persistent.clear()
	resources = preload("textures.gd").new()
	bridge = ""
	files.clear()
	blocks.clear()
	inputs.clear()
	outputs.clear()
	remaining = 4 * 1024 * 1024
	expanded = 16 * 1024 * 1024
	final_input = preview_input
	if preview_input < -1 or preview_input > 15: return fail("Expected colortex index 0..15")
	if archive.open(path) != OK: return fail("Cannot open ZIP")
	var result := read_passes(dimension)
	archive.close()
	files.clear()
	return result

func read_passes(dimension: int) -> Dictionary:
	var prefix := "shaders/world%d/" % dimension
	directory = "shaders/"
	for name in archive.get_files():
		if not name.begins_with("shaders/") or name.ends_with("/"): continue
		if name in files: return fail("Duplicate archive entry: " + name)
		files[name] = null
		if name.begins_with(prefix) and name.ends_with(".fsh"): directory = prefix
	var options := preload("options.gd").new()
	if files.has("shaders/shaders.properties"):
		var properties := archive.read_file("shaders/shaders.properties").get_string_from_utf8()
		resources.index_properties(properties)
		options.parse(properties,directory.trim_prefix("shaders/"))
		for path in ["shaders/settings.glsl","shaders/lib/settings.glsl"]:
			if files.has(path): options.collect(archive.read_file(path).get_string_from_utf8())
		if settings and settings.valid(overrides):
			for key in overrides:
				if overrides[key] in ["true","false"]: options.defaults[key] = overrides[key]=="true"
	var linker := preload("varyings.gd").new()
	var preserve := RegEx.new()
	preserve.compile(r"\bconst\s+bool\s+colortex([0-9]+)Clear\s*=\s*(true|false)\s*;")
	var passes := {}
	var stages := []
	if final_input < 0:
		for family in ["begin", "shadowcomp", "prepare", "deferred", "composite"]:
			for i in 100:
				stages.append(family if i == 0 else family + str(i))
	stages.append("final")
	# Inventory only: properties may disable some candidates.
	for path: String in files:
		if path.get_base_dir() + "/" != directory: continue
		if path.ends_with(".csh") or (path.ends_with(".fsh") and path.get_file().get_basename() not in stages):
			var candidate: String = path.get_file().get_basename()
			if path.ends_with(".fsh") and options.disabled(candidate): disabled.append(candidate)
			else: unhandled.append(path.get_file())
	for stage: String in stages:
		var name := directory + stage + ".fsh"
		if not files.has(name): continue
		if final_input < 0 and options.disabled(stage):
			disabled.append(stage)
			continue
		var text := expand(name, [])
		if error == "":
			var pp := preload("preprocess.gd").new()
			text = pp.run(text)
			error = pp.error
		var vsh := directory + stage + ".vsh"
		if stage == "final" and raster_terrain and files.has(vsh) and error == "":
			var vertex_pp := preload("preprocess.gd").new()
			var vertex_text := vertex_pp.run(expand(vsh,[]))
			if vertex_pp.error != "": return fail(vertex_pp.error)
			if "texUV" in vertex_text: final_vertex = fullscreen_vertex(vertex_text)
		if error == "" and final_input < 0 and files.has(vsh) and linker.input.search(text) and "sunVec" in text:
			var vertex := expand(vsh,[])
			if error == "":
				text = linker.link(text,vertex)
				error = linker.error
		if error == "":
			for m in preserve.search_all(text):
				var id := m.get_string(1).to_int()
				var group := persistent if m.get_string(2) == "false" else clearable
				if id not in group: group.append(id)
			passes[stage] = translate(text, stage)
		if error != "": return fail(name + ": " + error)
	if passes.is_empty(): return fail("No matching fullscreen pass in " + directory)
	if final_input < 0:
		var generated := _scene_inputs()
		if error != "": return {}
		if generated != "":
			var ordered := {}
			for stage in passes:
				if pre(stage): ordered[stage] = passes[stage]
			ordered.deferred_bridge = generated
			ordered.merge(passes)
			return ordered
	return passes

func _scene_inputs() -> String:
	var needed := []
	var produced := [0]
	for stage in inputs:
		for id in inputs[stage]:
			if id > 0 and id not in produced and id not in needed: needed.append(id)
		produced.append_array(outputs[stage])
	for id in needed:
		if id in persistent and id in produced: history.append(id)
	if raster_terrain:
		bridge = "terrain"
		for id in [3,12,13]:
			if id in clearable and id in needed and id not in terrain_ids: empty_channels.append(id)
		supplied.irisZ = TERRAIN_DEPTH
		var code := "/* RENDERTARGETS: " + ",".join(terrain_ids.map(func(i): return str(i))) + " */\n"
		code += "uniform sampler2D colortex0, depthtex0, irisZ;\n"
		var body := ""
		for i in terrain_ids.size():
			var id: int = terrain_ids[i]
			history.erase(id)
			var name := "irisAttachment%d" % id
			supplied[name] = TERRAIN_BASE-i
			code += "uniform sampler2D %s;\n" % name
			var fallback := "texelFetch(colortex0,p,0)" if id == 0 else "vec4(0.)"
			body += "gl_FragData[%d]=visible?texelFetch(%s,p,0):%s;\n" % [i,name,fallback]
		code += """
void main(){
 ivec2 p=ivec2(gl_GlobalInvocationID.xy);
 float z=texelFetch(irisZ,p,0).x;
 bool visible=(z<1. || IRIS_SKY) && z<=texelFetch(depthtex0,p,0).x+0.000002;
""".replace("IRIS_SKY","true" if raster_sky else "false")
		return translate(code+body+"}","deferred_bridge")
	var reflection := "shaders/program/final.fsh"
	if 6 in needed and 7 in needed and files.has(reflection) and "reflectivityAndRoughness" in archive.read_file(reflection).get_string_from_utf8():
		bridge = "normal-reflection"
		var code := "/* DRAWBUFFERS:67 */ uniform float irisReflectivity;\n" + NORMAL_MATERIAL
		code += "gl_FragData[0]=vec4(worldNormal*.5+.5,1.);gl_FragData[1]=vec4(irisReflectivity*(1.-roughness),roughness,.5,1.);}"
		return translate(code,"deferred_bridge")
	var terrain := "shaders/program/gbuffers_terrain.glsl"
	var solid := "shaders/src/writebuffers.glsl"
	var config: String = archive.read_file("shaders/iris-bridge.txt").get_string_from_utf8().strip_edges() if files.has("shaders/iris-bridge.txt") else ""
	if config == "normal-material" or (files.has(terrain) and "smoothnessD, materialMask, skyLightFactor" in archive.read_file(terrain).get_string_from_utf8()):
		var ids := []
		if 4 in needed: ids.append(4)
		if 6 in needed: ids.append(6)
		if ids.is_empty(): return ""
		bridge = "normal-material"
		for id in [3,12,13]:
			if id in clearable and id in needed: empty_channels.append(id)
		for id in ids: history.erase(id)
		var code := "/* RENDERTARGETS: " + ",".join(ids.map(func(i): return str(i))) + " */\n" + NORMAL_MATERIAL
		for i in ids.size():
			code += "gl_FragData[%d] = " % i + ("vec4(worldNormal,1.);" if ids[i] == 4 else "vec4(1.-roughness,irisMaterialMask/255.,irisSkyLight,1.);")
		return translate(code+"}","deferred_bridge")
	if files.has(solid) and files.has(directory+"gbuffers_terrain.fsh") and "GBUFFER_TERRAIN" in archive.read_file(directory+"gbuffers_terrain.fsh").get_string_from_utf8() and 1 in needed:
		bridge = "lit-color"
		return translate("/* DRAWBUFFERS:1 */ uniform sampler2D colortex0; void main(){gl_FragData[0]=texture(colortex0,texcoord);}","deferred_bridge")
	return ""

const NORMAL_MATERIAL := """
uniform sampler2D irisNormalRoughness;
uniform mat4 gbufferModelViewInverse;
uniform float irisSkyLight, irisMaterialMask;
void main(){
 vec4 nr=texelFetch(irisNormalRoughness,ivec2(gl_GlobalInvocationID.xy),0);
 // Forward+ uses the upper half for the dynamic GI flag.
 float roughness=clamp(min(nr.a,1.-nr.a)*(255./127.),0.,1.);
 vec3 worldNormal=normalize(mat3(gbufferModelViewInverse)*(nr.xyz*2.-1.));
"""

func fail(message: String) -> Dictionary:
	error = message
	return {}

func expand(path: String, stack: Array) -> String:
	if stack.size() >= 32 or path in stack or not files.has(path):
		return "#error Missing or recursive include: " + path + "\n"
	if files[path] == null:
		var bytes := archive.read_file(path)
		remaining -= bytes.size()
		if remaining < 0:
			error = "Reachable sources exceed 4 MiB"
			return ""
		files[path] = bytes.get_string_from_utf8()
		if settings: files[path] = settings.patch(path,files[path],overrides)
	expanded -= len(files[path]) + 1
	if expanded < 0:
		error = "Include expansion exceeds 16M characters"
		return ""
	var result := ""
	for line in files[path].split("\n"):
		var s: String = line.strip_edges()
		if s.begins_with("#include") or s.begins_with("# include"):
			var parts := s.split('"')
			if parts.size() < 3:
				error = "Expected quoted include in " + path
				return ""
			var child := "shaders" + parts[1] if parts[1].begins_with("/") else path.get_base_dir().path_join(parts[1])
			result += expand(child.simplify_path(), stack + [path])
			if error != "": return ""
		elif not s.begins_with("#version") and not s.begins_with("#extension GL_ARB_shader_texture_lod"):
			result += line + "\n"
	return result

func targets(text: String) -> Array:
	var re := RegEx.new()
	re.compile(r"/\*\s*(RENDERTARGETS|DRAWBUFFERS)\s*:\s*([^*]*)\*/")
	var result := []
	for m in re.search_all(text):
		var indices := []
		var raw := m.get_string(2).strip_edges()
		for token in raw.split("" if m.get_string(1) == "DRAWBUFFERS" else ","):
			var part := token.strip_edges()
			var id := part.to_int()
			if not part.is_valid_int() or id < 0 or id > 15 or id in indices:
				error = "Invalid output targets " + raw
				return []
			indices.append(id)
		# Iris takes the last active directive (e.g. a base list extended inside #if).
		result = indices
	return [0] if result.is_empty() else result

# Raster path for the texUV compatibility profile. Use a single oversized
# triangle so the original vertex program supplies perspective interpolation.
func fullscreen_vertex(src: String) -> String:
	var re := RegEx.new()
	re.compile(r"\bvarying\s+vec2\s+texUV\s*;")
	src = re.sub(src,"layout(location=0) out vec2 texUV;")
	re.compile(r"\bftransform\s*\(\s*\)")
	src = re.sub(src,"vec4(irisUV()*2.-1.,0.,1.)",true)
	return """#version 450
vec2 irisUV(){ return vec2((gl_VertexIndex<<1)&2,gl_VertexIndex&2); }
""" + src.replace("gl_MultiTexCoord0","vec4(irisUV(),0.,1.)")

func translate(text: String, stage := "copy") -> String:
	var ids := targets(text)
	if error != "": return ""
	if stage == "final" and ids.size() == 1:
		# Final writes location zero to the display, not a numbered intermediate.
		ids = [0]
	elif stage == "final":
		error = "Final must write scene color"
		return ""
	if stage.begins_with("shadowcomp"):
		for i in ids.size():
			if ids[i] > 1:
				error = "Only shadowcolor0/1 supported"
				return ""
			ids[i] = SHADOW_COLOR - ids[i]
	elif pre(stage) and 0 in ids: ids[ids.find(0)] = PRE_COLOR
	outputs[stage] = ids
	var re := RegEx.new()
	re.compile(r"(?s)/\*.*?\*/|//[^\n]*")
	text = re.sub(text, " ", true)
	re.compile(r"\b(?:noperspective\s+)?(?:varying|in)\s+vec2\s+(?:texcoord|texCoord|texUV)\s*;")
	text = re.sub(text, "", true)
	text = legacy_fog(text)
	# GLSL 1.20 packs may define their own round overloads.
	re.compile(r"\b(?:float|vec[234])\s+round\s*\(")
	if re.search(text):
		re.compile(r"\bround\b")
		text = re.sub(text,"irisLegacyRound",true)
	var block := preload("uniforms.gd").new()
	text = block.extract(text)
	if block.error != "":
		error = block.error
		return ""
	blocks[stage] = block
	re.compile(r"\buniform\s+([ui]?sampler\w+)\s+(\w+(?:\s*,\s*\w+)+)\s*;")
	for group in re.search_all(text):
		var separate := ""
		for item in group.get_string(2).split(","):
			separate += "uniform %s %s; " % [group.get_string(1),item.strip_edges()]
		text = text.replace(group.get_string(),separate)
	re.compile(r"\buniform\s+([ui]?sampler\w+)\s+(\w+)\s*;")
	var declarations := re.search_all(text)
	text = re.sub(text, "", true)
	var reads := []
	var names := []
	var types := []
	var word := RegEx.new()
	var aliases := {"gcolor":0, "gdepth":1, "gnormal":2, "composite":3, "gaux1":4, "gaux2":5, "gaux3":6, "gaux4":7, "depthtex0":-1, "depthtex1":-4, "depthtex2":-4, "gdepthtex":-1, "noisetex":-2}
	for m in declarations:
		var name := m.get_string(2)
		word.compile("\\b" + name + "\\b")
		if not word.search(text) or name in names: continue
		var asset := -99
		if name not in supplied and not resources.entries.is_empty():
			asset = resources.resolve(archive,stage,name,m.get_string(1))
			if resources.error != "":
				error = resources.error
				return ""
		if asset == -99 and m.get_string(1) != "sampler2D" and not (m.get_string(1) == "sampler2DShadow" and name in supplied):
			error = "Unsupported sampler: " + name + " " + m.get_string(1)
			return ""
		var id: int = aliases.get(name, -99)
		if name.begins_with("colortex") and name.substr(8).is_valid_int(): id = name.substr(8).to_int()
		if name in supplied: id = supplied[name]
		if name in ["shadowcolor","shadowcolor0","shadowcolor1"]: id = SHADOW_COLOR - int(name=="shadowcolor1")
		if pre(stage) and id == 0: id = PRE_COLOR
		if m.get_string(1) == "sampler2DShadow" and comparisons.has(name): id = comparisons[name]
		if asset != -99: id = asset
		if name == "irisNormalRoughness" and stage == "deferred_bridge": id = -5
		if id == -99 or id > 15:
			error = "Unsupported sampler: " + name
			return ""
		reads.append(id)
		names.append(name)
		types.append(m.get_string(1))
	if stage == "copy":
		reads.append(0)
		names.append("colortex0")
		types.append("sampler2D")
	inputs[stage] = reads
	var header := """#version 450
layout(local_size_x=8,local_size_y=8) in;
#define texture2D texture
#define texture2DLod textureLod
#define shadow2D(s,p) vec4(texture(s,p))
#define shadow2DLod(s,p,l) vec4(textureLod(s,p,l))
vec2 texcoord, texCoord, texUV;
"""
	if not block.fields.is_empty():
		header += "layout(std140,set=0,binding=%d) uniform IrisState {\n" % (reads.size()+ids.size()) + block.declaration + "};\n"
	for i in reads.size():
		header += "layout(set=0,binding=%d) uniform %s %s;\n" % [i, types[i], names[i]]
	# Keep named outputs as private globals, then widen to RGBA at store.
	var named := {}
	re.compile(r"\blayout\s*\(\s*location\s*=\s*(\d+)\s*\)\s*out\s+(float|vec[234])\s+(\w+)\s*;")
	for decl in re.search_all(text):
		var loc := decl.get_string(1).to_int()
		if loc >= ids.size() or named.has(loc):
			error = "Invalid output location %d" % loc
			return ""
		var suffix := {"float":",0.,0.,1.","vec2":",0.,1.","vec3":",1.","vec4":""}
		named[loc] = "vec4(" + decl.get_string(3) + suffix[decl.get_string(2)] + ")"
	text = re.sub(text,"$2 $3;",true)
	if stage == "final" and final_vertex != "":
		header = header.replace("layout(local_size_x=8,local_size_y=8) in;","")
		header = header.replace("vec2 texcoord, texCoord, texUV;","layout(location=0) in vec2 texUV;")
		header += "layout(location=0) out vec4 irisFinal;\nvec4 irisColor0=vec4(0.,0.,0.,1.);\n"
		re.compile(r"gl_FragData\s*\[\s*0\s*\]")
		text = re.sub(text,"irisColor0",true).replace("gl_FragColor","irisColor0")
		re.compile(r"\bvoid\s+main\s*\(")
		return header + re.sub(text,"void irisMain(") + "\nvoid main(){irisMain();irisFinal=" + named.get(0,"irisColor0") + ";}\n"
	# A single invalid HDR sample can contaminate entire bloom tiles or history.
	header += """
vec4 irisFiniteHalf(vec4 value) {
 return mix(clamp(value, vec4(-65504.), vec4(65504.)), vec4(0.), isnan(value));
}
"""
	var store := ""
	for i in ids.size():
		header += "layout(set=0,binding=%d,rgba16f) uniform writeonly image2D irisOutput%d;\nvec4 irisColor%d = vec4(0.,0.,0.,1.);\n" % [reads.size()+i, i, i]
		store += "imageStore(irisOutput%d,pixel,irisFiniteHalf(%s));\n" % [i,named.get(i,"irisColor%d" % i)]
		re.compile("\\bgl_FragData\\s*\\[\\s*%d\\s*\\]" % i)
		text = re.sub(text, "irisColor%d" % i, true)
	re.compile(r"\bvoid\s+main\s*\(")
	text = re.sub(text, "void irisMain(", true)
	return header + text.replace("gl_FragColor", "irisColor0").replace("gl_FragCoord", "vec4(vec2(gl_GlobalInvocationID.xy)+0.5,0.,1.)") + """
void main(){
 ivec2 pixel=ivec2(gl_GlobalInvocationID.xy);
 if(any(greaterThanEqual(pixel,imageSize(irisOutput0)))) return;
 texcoord=(vec2(pixel)+0.5)/vec2(imageSize(irisOutput0));
 texCoord=texcoord; texUV=texcoord;
 irisMain();
""" + store + "}\n"

static func legacy_fog(text: String) -> String:
	var re := RegEx.new()
	for field in ["start", "end", "density", "scale", "color"]:
		re.compile("\\bgl_Fog\\s*\\.\\s*" + field + "\\b")
		if re.search(text):
			var kind := "vec4" if field == "color" else "float"
			text = "uniform " + kind + " irisFog_" + field + ";\n" + re.sub(text, "irisFog_" + field, true)
	return text
