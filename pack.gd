extends RefCounted
## Trusted archives only. Index names first; decompress only reachable shader files.
var error := ""
var files := {}
var archive := ZIPReader.new()
var remaining := 0
var expanded := 0
var directory := ""
var inputs := {}
var outputs := {}
var final_input := -1

func load_zip(path: String, preview_input := -1, dimension := 0) -> Dictionary:
	error = ""
	files.clear()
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
	var passes := {}
	for i in range(100 if final_input >= 0 else 0, 101):
		var stage := "final" if i == 100 else ("composite" if i == 0 else "composite" + str(i))
		var name := directory + stage + ".fsh"
		if not files.has(name): continue
		var text := expand(name, [])
		if error == "": passes[stage] = translate(text, stage)
		if error != "": return fail(name + ": " + error)
	if passes.is_empty(): return fail("No matching fullscreen pass in " + directory)
	return passes

func fail(message: String) -> Dictionary:
	error = message
	return {}

func expand(path: String, stack: Array) -> String:
	if stack.size() >= 32 or path in stack or not files.has(path):
		error = "Missing or recursive include: " + path
		return ""
	if files[path] == null:
		var bytes := archive.read_file(path)
		remaining -= bytes.size()
		if remaining < 0:
			error = "Reachable sources exceed 4 MiB"
			return ""
		files[path] = bytes.get_string_from_utf8()
	expanded -= len(files[path]) + 1
	if expanded < 0:
		error = "Include expansion exceeds 16M characters"
		return ""
	var result := ""
	for line in files[path].split("\n"):
		var s: String = line.strip_edges()
		if s.begins_with("#include"):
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
		if not result.is_empty() and result != indices:
			error = "Conditional output layouts require preprocessing"
			return []
		result = indices
	return [0] if result.is_empty() else result

func translate(text: String, stage := "copy") -> String:
	var ids := targets(text)
	if error != "": return ""
	if stage == "final" and ids != [0]:
		error = "Final must write scene color"
		return ""
	outputs[stage] = ids
	var re := RegEx.new()
	re.compile(r"(?s)/\*.*?\*/|//[^\n]*")
	text = re.sub(text, " ", true)
	re.compile(r"\b(?:noperspective\s+)?(?:varying|in)\s+vec2\s+(?:texcoord|texCoord)\s*;")
	text = re.sub(text, "", true)
	re.compile(r"\buniform\s+(?:float\s+(?:viewWidth|viewHeight|frameTimeCounter|aspectRatio)(?:\s*,\s*(?:viewWidth|viewHeight|frameTimeCounter|aspectRatio))*|int\s+frameCounter)\s*;")
	text = re.sub(text, "", true)
	re.compile(r"\buniform\s+sampler2D\s+colortex(\d+)\s*;")
	var reads := []
	for m in re.search_all(text):
		var id := m.get_string(1).to_int()
		if id not in reads: reads.append(id)
	text = re.sub(text, "", true)
	if reads.is_empty(): reads.append(0)
	inputs[stage] = reads
	var header := """#version 450
#define MC_VERSION 12104
#define MC_RENDER_QUALITY 1.0
layout(local_size_x=8,local_size_y=8) in;
layout(push_constant,std430) uniform State {
 float viewWidth, viewHeight, frameTimeCounter; int frameCounter;
};
#define aspectRatio (viewWidth/viewHeight)
#define texture2D texture
#define texture2DLod textureLod
vec2 texcoord, texCoord;
"""
	for i in reads.size():
		header += "layout(set=0,binding=%d) uniform sampler2D colortex%d;\n" % [i, reads[i]]
	var store := ""
	for i in ids.size():
		header += "layout(set=0,binding=%d,rgba16f) uniform writeonly image2D irisOutput%d;\nvec4 irisColor%d = vec4(0.,0.,0.,1.);\n" % [reads.size()+i, i, i]
		store += "imageStore(irisOutput%d,pixel,irisColor%d);\n" % [i,i]
		re.compile("\\bgl_FragData\\s*\\[\\s*%d\\s*\\]" % i)
		text = re.sub(text, "irisColor%d" % i, true)
	re.compile(r"\bvoid\s+main\s*\(")
	text = re.sub(text, "void irisMain(", true)
	return header + text.replace("gl_FragColor", "irisColor0").replace("gl_FragCoord", "vec4(vec2(gl_GlobalInvocationID.xy)+0.5,0.,1.)") + """
void main(){
 ivec2 pixel=ivec2(gl_GlobalInvocationID.xy);
 if(any(greaterThanEqual(pixel,imageSize(irisOutput0)))) return;
 texcoord=(vec2(pixel)+0.5)/vec2(viewWidth,viewHeight);
 texCoord=texcoord;
 irisMain();
""" + store + "}\n"
