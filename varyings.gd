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
	var imported := ""
	var uniforms := RegEx.new()
	uniforms.compile(r"\buniform\s+(?:float|vec[234]|mat[234])\s+(\w+)\s*;")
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
			var expr := _inline_locals(body.left(expressions[0].get_start()), expressions[0].get_string(1))
			if "gl_" in expr or "texCoord" in expr or "texcoord" in expr:
				declarations = ""
				break
			declarations += m.get_string(1)+" "+name+" = "+expr+";\n"
		if declarations.is_empty(): continue
		for u in uniforms.search_all(vs.left(start.get_start())):
			var ref := RegEx.new()
			ref.compile(r"\b"+u.get_string(1)+r"\b")
			if ref.search(declarations) and not ref.search(fragment) and not ref.search(imported):
				imported += u.get_string()+"\n"
		result += fragment.substr(cursor,m.get_start()-cursor)+declarations
		cursor = m.get_end()
	return imported + result + fragment.substr(cursor)

# Substitute straight-line numeric locals backwards to preserve reassignments.
func _inline_locals(prefix: String, expr: String) -> String:
	var local := RegEx.new()
	local.compile(r"^(?:(?:const\s+)?(?:float|vec[234])\s+)?(\w+)\s*=\s*([^;{}]+);$")
	var lines := prefix.split("\n")
	lines.reverse()
	for line in lines:
		line = line.strip_edges()
		if line.is_empty(): continue
		var m := local.search(line)
		if not m: break
		var word := RegEx.new()
		word.compile(r"(?<!\.)\b"+m.get_string(1)+r"\b")
		if not word.search(expr): continue
		var value := m.get_string(2)
		if expr.length()+word.search_all(expr).size()*(value.length()+2)>8192: break
		expr = word.sub(expr,"("+value+")",true)
	return expr
