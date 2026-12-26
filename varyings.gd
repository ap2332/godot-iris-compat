extends RefCounted
## Link simple fullscreen outputs whose values do not depend on a vertex.
## Retain unsupported inputs so the compiler fails rather than guessing them.
var input := RegEx.new()
var error := ""

func _init():
	input.compile(r"(?m)^[ \t]*(?:flat\s+)?(?:in|varying)\s+(float|vec3)\s+([\w, \t]+);")

func link(fragment: String, vertex: String) -> String:
	var pp := preload("preprocess.gd").new()
	var vs := pp.run(vertex)
	if pp.error != "":
		error = pp.error
		return ""
	var entry := RegEx.new()
	entry.compile(r"\bvoid\s+main\s*\([^)]*\)\s*\{")
	var start := entry.search(vs)
	if not start: return fragment
	var body := vs.substr(start.get_end())
	var result := ""
	var cursor := 0
	for m in input.search_all(fragment):
		var declarations := ""
		for token in m.get_string(2).split(","):
			var name := token.strip_edges()
			var assignment := RegEx.new()
			assignment.compile("(?m)^\\s*" + name + "\\s*=\\s*([^;{}]+);")
			var expressions := assignment.search_all(body)
			if expressions.size() != 1 or name not in ["upVec", "sunVec", "eastVec", "vlFactor"]:
				declarations = ""
				break
			var expr := expressions[0].get_string(1)
			if "gl_" in expr or "texCoord" in expr or "texcoord" in expr:
				declarations = ""
				break
			declarations += m.get_string(1)+" "+name+" = "+expr+";\n"
		if declarations.is_empty(): continue
		result += fragment.substr(cursor,m.get_start()-cursor)+declarations
		cursor = m.get_end()
	return result + fragment.substr(cursor)
