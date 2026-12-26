extends RefCounted
## Narrow fullscreen GLSL 120 profile. Only load trusted archives and GPU code.
var error := ""
var files := {}
var budget := 0

func load_zip(path: String) -> Dictionary:
	error = ""
	files.clear()
	budget = 1048576
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return fail("Cannot open ZIP")
	for name in zip.get_files():
		if name.begins_with("shaders/") and name.get_extension() in ["fsh", "glsl"]:
			var data := zip.read_file(name)
			budget -= data.size()
			if budget < 0 or files.has(name):
				return fail("Duplicate entry or over 1 MiB of source")
			files[name] = data.get_string_from_utf8()
	zip.close()
	var passes := {}
	budget = 2097152
	for i in range(101):
		var stage := "final" if i == 100 else ("composite" if i == 0 else "composite" + str(i))
		var name := "shaders/" + stage + ".fsh"
		if files.has(name):
			var text := expand(name, [])
			if error != "": return {}
			passes[stage] = translate(text)
			if error != "": return {}
	if passes.is_empty(): return fail("No shaders/composite[1..99].fsh or final.fsh")
	return passes

func fail(message: String) -> Dictionary:
	error = message
	return {}

func expand(path: String, stack: Array) -> String:
	budget -= len(files.get(path, "")) + 1
	if stack.size() >= 24 or path in stack or not files.has(path) or budget < 0:
		error = "Invalid, recursive or oversized include: " + path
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
		elif not s.begins_with("#version"):
			result += line + "\n"
	return result

func translate(text: String) -> String:
	var re := RegEx.new()
	re.compile(r"(?:RENDERTARGETS|DRAWBUFFERS)\s*:\s*([0-9, ]+)")
	for m in re.search_all(text):
		if m.get_string(1).strip_edges() != "0":
			error = "Only colortex0 output supported"
			return ""
	re.compile(r"(?s)/\*.*?\*/|//[^\n]*")
	text = re.sub(text, " ", true)
	re.compile(r"\b(?:varying\s+vec2\s+texcoord|uniform\s+(?:sampler2D\s+colortex0|float\s+(?:viewWidth|viewHeight|frameTimeCounter)|int\s+frameCounter))\s*;")
	text = re.sub(text, "", true)
	re.compile(r"\bgl_FragData\s*\[\s*0\s*\]")
	text = re.sub(text, "irisColor", true)
	re.compile(r"\bvoid\s+main\s*\(")
	text = re.sub(text, "void irisMain(", true)
	return """#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(set=0,binding=0) uniform sampler2D colortex0;
layout(set=0,binding=1,rgba16f) uniform writeonly image2D irisOutput;
layout(push_constant,std430) uniform State {
 float viewWidth, viewHeight, frameTimeCounter; int frameCounter;
};
vec2 texcoord;
vec4 irisColor;
#define texture2D texture
""" + text.replace("gl_FragColor", "irisColor").replace("gl_FragCoord", "vec4(vec2(gl_GlobalInvocationID.xy)+0.5,0.,1.)") + """
void main(){
 ivec2 pixel=ivec2(gl_GlobalInvocationID.xy);
 if(any(greaterThanEqual(pixel,imageSize(irisOutput)))) return;
 texcoord=(vec2(pixel)+0.5)/vec2(viewWidth,viewHeight);
 irisMain();
 imageStore(irisOutput,pixel,irisColor);
}
"""
