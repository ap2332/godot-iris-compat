extends RefCounted
## Run Khronos' GLSL preprocessor, not a C expression evaluator. Preserve Iris
## directives as unique tokens so inactive branches lose their directives too.
const MC_VERSION := 12104
var error := ""

func run(source: String) -> String:
	var binary := OS.get_environment("IRIS_GLSLANG")
	if binary.is_empty():
		binary = OS.get_environment("LOCALAPPDATA").path_join("IrisCompat/glslang.exe") if OS.get_name() == "Windows" else "/usr/bin/glslangValidator"
	if not binary.is_absolute_path() or not FileAccess.file_exists(binary):
		error = "Install glslang (setup.ps1) or set IRIS_GLSLANG to its absolute path"
		return ""
	var rx := RegEx.new()
	rx.compile(r"(?s)//[^\n]*|/\*.*?\*/")
	var tokens := {}
	var code := "#version 450 compatibility\n#define MC_VERSION " + str(MC_VERSION) + "\n#define MC_RENDER_QUALITY 1.0\n#define MC_HAND_DEPTH 0.125\n#define MC_SHADOW_QUALITY 1.0\n"
	var offset := 0
	var directive := RegEx.new()
	directive.compile(r"^/\*\s*(DRAWBUFFERS|RENDERTARGETS)\s*:")
	for m in rx.search_all(source):
		code += source.substr(offset, m.get_start() - offset)
		var comment := m.get_string()
		if directive.search(comment):
			var token := "IRIS_MRT_MARKER_%d_END" % tokens.size()
			tokens[token] = comment
			code += " " + token + " "
		else:
			code += " " + "\n".repeat(comment.count("\n"))
		offset = m.get_end()
	code += source.substr(offset)
	rx.compile(r"(?m)^\s*#\s*include\b")
	if rx.search(code):
		error = "Only literal ZIP includes are supported"
		return ""
	var temp := FileAccess.create_temp(FileAccess.WRITE_READ, "iris", "frag", true)
	if not temp:
		error = "Cannot create GLSL input"
		return ""
	temp.store_string(code)
	var path := temp.get_path_absolute()
	temp.close()
	var output := []
	var exit := OS.execute(binary, ["-E", "-w", "-S", "frag", path], output, true)
	DirAccess.remove_absolute(path)
	var text := "".join(output).replace("\r", "")
	if exit != 0:
		error = "Preprocessor: " + text.replace(path, "shader").left(400)
		return ""
	for token in tokens: text = text.replace(token, tokens[token])
	rx.compile(r"(?m)^[ \t]*#(?:version|line|extension|pragma)\b[^\n]*")
	return rx.sub(text, "", true)
