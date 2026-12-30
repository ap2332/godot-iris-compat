extends RefCounted
var settings: RefCounted
var overrides := {}
## Narrow raster adapter. Only legacy shadow pairs with a material and optional noise
## sampler and up to two RGBA outputs are supported. No substitution on failure.
var vertex := ""
var fragment := ""
var error := ""
var locations := {}
var blocks := {}
var inputs := {}
var images := {}
var extended := false

func read(path: String, dimension := 0) -> bool:
	inputs.clear()
	images.clear()
	extended = false
	locations.clear()
	blocks.clear()
	error = ""
	var pack := preload("pack.gd").new()
	if settings and settings.path == path:
		pack.settings = settings
		pack.overrides = overrides
	if pack.archive.open(path) != OK:
		error = "Cannot open shadow ZIP"
		return false
	pack.remaining = 4 * 1024 * 1024
	pack.expanded = 16 * 1024 * 1024
	for entry in pack.archive.get_files():
		if entry.begins_with("shaders/"):
			if pack.files.has(entry):
				error = "Duplicate entry"
				return false
			pack.files[entry] = null
	var base := "shaders/world%d/shadow" % dimension
	if not pack.files.has(base+".vsh") and not pack.files.has(base+".fsh"): base = "shaders/shadow"
	for suffix in [".vsh", ".fsh"]:
		var pp := preload("preprocess.gd").new()
		var text := pack.expand(base+suffix,[])
		if pack.error != "":
			error = pack.error
			return false
		text = pp.run(text)
		if pp.error != "":
			error = pp.error
			return false
		if suffix == ".vsh": vertex = translate(text,true)
		elif pack.targets(text) not in [[0],[0,1]] or not pack.error.is_empty(): error = "Only shadowcolor0/1 in order supported"
		else: fragment = translate(text,false)
		if error != "": return false
	if pack.files.has("shaders/shaders.properties"):
		pack.resources.index_properties(pack.archive.read_file("shaders/shaders.properties").get_string_from_utf8())
	for name in inputs:
		var slot: int = inputs[name][0]
		images[slot] = pack.resources.geometry(pack.archive,"shadow",name,inputs[name][1])
		if pack.resources.error != "" or (images[slot].is_empty() and name != "noisetex"):
			error = pack.resources.error if pack.resources.error != "" else "Missing shadow input: "+name
			return false
	pack.archive.close()
	return true

func translate(text: String, vs: bool) -> String:
	var declarations := RegEx.new()
	declarations.compile(r"\buniform\s+(sampler\w+)\s+(\w+)\s*;")
	var body := declarations.sub(text,"",true)
	var token := RegEx.new()
	for m in declarations.search_all(text):
		var name := m.get_string(2)
		if name in ["texture","gtexture","tex"]:
			if vs: text = text.replace(m.get_string(),"layout(set=0,binding=1) "+m.get_string())
			continue
		token.compile("\\b"+name+"\\b")
		if not token.search(body): text = text.replace(m.get_string(),"")
		elif m.get_string(1) in ["sampler2D","sampler3D"]:
			if not inputs.has(name): inputs[name] = [7+inputs.size(),m.get_string(1)]
			text = text.replace(m.get_string(),"layout(set=0,binding=%d) " % inputs[name][0]+m.get_string())
		else:
			error = "Unsupported shadow sampler: "+name
			return ""
	text = text.replace("texture2DLod(","textureLod(").replace("texture2D(","texture(")
	var block := preload("uniforms.gd").new()
	text = block.extract(text)
	if not block.error.is_empty():
		error = block.error
		return ""
	if not block.fields.is_empty():
		var slot := 2 if vs else 3
		blocks[slot] = block
		text = "layout(set=0,binding=%d,std140) uniform ShadowState%d {\n%s};\n" % [slot,slot,block.declaration] + text
	var re := RegEx.new()
	var dir := "out" if vs else "in"
	re.compile(r"(?m)^[ \t]*((?:flat\s+)?)(?:varying|"+dir+r")\s+(int|float|vec[234])\s+(\w+)\s*;")
	for match_var in re.search_all(text):
		var key := match_var.get_string(2)+" "+match_var.get_string(3)
		if vs: locations[key] = locations.size()
		if not locations.has(key):
			error = "Unlinked shadow varying: " + key
			return ""
		text = text.replace(match_var.get_string(),"layout(location=%d) %s %s;" % [locations[key], match_var.get_string(1)+dir,key])
	re.compile(r"\bvoid\s+main\s*\(")
	text = re.sub(text,"void irisEntry(")
	if vs:
		re.compile(r"\battribute\s+vec4\s+mc_Entity\s*;")
		text = re.sub(text,"").replace("gl_MultiTexCoord0","irisUV").replace("gl_Color","irisTint").replace("ftransform()","irisTransform()")
		extended = "at_midBlock" in text or "gl_Normal" in text or "mc_midTexCoord" in text or "gl_MultiTexCoord1" in text
		re.compile(r"\battribute\s+vec4\s+mc_midTexCoord\s*;")
		text = re.sub(text,"").replace("gl_NormalMatrix","mat3(1.)").replace("gl_Normal","irisNormal").replace("gl_MultiTexCoord1","irisLight")
		re.compile(r"\b(?:attribute|in)\s+vec3\s+at_midBlock\s*;")
		text = re.sub(text,"")
		re.compile(r"\bgl_TextureMatrix\s*\[\s*[01]\s*\]")
		var source := """#version 450
layout(std430,set=0,binding=0) readonly buffer Geometry { float xyz[]; };
struct Body { mat4 model; vec4 tint; };
layout(std430,set=0,binding=6) readonly buffer Bodies { Body bodies[]; };
vec4 irisTint;
layout(push_constant) uniform State { vec4 color; vec4 scale; vec4 skin; } state;
""" + preload("skin_stream.gd").GLSL + """
vec4 irisUV, mc_Entity, mc_midTexCoord, irisLight;
vec3 irisNormal, at_midBlock;
vec4 irisTransform(){
 int i = 6*(gl_VertexIndex+int(state.scale.w));
 vec4 p=bodies[gl_InstanceIndex+int(state.scale.x)].model*irisPose*vec4(xyz[i],xyz[i+1],xyz[i+2],1.);
 return vec4(p.xy*state.scale.y,-2.*p.z*state.scale.z,1.);
}
""" + re.sub(text,"mat4(1.)",true) + """
void main(){
 int i = 6*(gl_VertexIndex+int(state.scale.w));
 irisPose=irisDeform(ivec2(state.skin.xy));
 irisTint=state.color*bodies[gl_InstanceIndex+int(state.scale.x)].tint;
 irisUV=vec4(xyz[i+3],xyz[i+4],0.,1.);
 mc_Entity=vec4(xyz[i+5],0.,0.,0.);
#ifdef EXTENDED
 mat3 basis=mat3(bodies[gl_InstanceIndex+int(state.scale.x)].model*irisPose);
 irisNormal=normalize(transpose(inverse(basis))*vec3(xyz[i+6],xyz[i+7],xyz[i+8]));
 mc_midTexCoord=vec4(xyz[i+9],xyz[i+10],0.,1.);
 at_midBlock=vec3(xyz[i+13],xyz[i+14],xyz[i+15]);
 irisLight=vec4(xyz[i+11],xyz[i+12],0.,1.);
#endif
 irisEntry();
 gl_Position.z=(gl_Position.z+gl_Position.w)*.5;
}
"""
		if extended: source = source.replace("#version 450","#version 450\n#define EXTENDED").replace("6*(gl_VertexIndex","18*(gl_VertexIndex")
		return source
	re.compile(r"\buniform\s+sampler2D\s+(gtexture|tex|texture)\s*;")
	var material := re.search(text)
	if not material:
		error = "Expected shadow material sampler"
		return ""
	text = re.sub(text,"")
	re.compile("\\b"+material.get_string(1)+"\\b(?!\\s*\\()")
	text = re.sub(text,"irisMaterial",true).replace("texture2D(","texture(").replace("gl_FragColor","irisTint")
	re.compile(r"\blayout\s*\(\s*location\s*=\s*([01])\s*\)\s*out\s+vec4\s+(\w+)\s*;")
	for output in re.search_all(text):
		text = text.replace(output.get_string(),"")
		var name := RegEx.new()
		name.compile("\\b"+output.get_string(2)+"\\b")
		text = name.sub(text,"irisTint" if output.get_string(1)=="0" else "irisAux",true)
	re.compile(r"\bgl_FragData\s*\[\s*1\s*\]")
	text = re.sub(text,"irisAux",true)
	re.compile(r"\bgl_FragData\s*\[\s*0\s*\]")
	if not "irisTint" in text and not re.search(text):
		error = "Missing shadow color output"
		return ""
	return """#version 450
layout(set=0,binding=1) uniform sampler2D irisMaterial;
layout(location=0) out vec4 irisTint;
layout(location=1) out vec4 irisAux;
""" + re.sub(text,"irisTint",true) + "\nvoid main(){ irisAux=vec4(0.); irisEntry(); }\n"
