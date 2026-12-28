extends RefCounted
## Static scan of trusted packs. A discovery is not a draw call.
static func scan(path: String, dimension := 0, switches := {}) -> Dictionary:
	var archive := ZIPReader.new()
	if archive.open(path) != OK: return {"error":"Cannot open ZIP"}
	var paths := archive.get_files()
	var root := "shaders/"
	for file in paths:
		if file.begins_with(root): break
		if "/shaders/" in file:
			root = file.get_slice("/shaders/",0)+"/shaders/"
			break
	var folder := "world%d/" % dimension
	var options := preload("options.gd").new()
	var rules := archive.read_file(root+"shaders.properties").get_string_from_utf8() if paths.has(root+"shaders.properties") else ""
	options.parse(rules,"")
	options.parse(rules,folder)
	for settings in ["settings.glsl","lib/settings.glsl"]:
		if paths.has(root+settings): options.collect(archive.read_file(root+settings).get_string_from_utf8())
	options.defaults.merge(switches,true)
	var pattern := RegEx.new()
	pattern.compile(r"^(?:(world-?\d+)/)?(\w+)\.(vsh|fsh|csh|gsh|tes|tcs)$")
	var programs := []
	for name in paths:
		if not name.begins_with(root): continue
		var file := name.trim_prefix(root)
		var m := pattern.search(file)
		if not m: continue
		var stage := m.get_string(3)
		var program := m.get_string(2)
		var key := program.left(-2) if stage=="csh" and program.length()>2 and program[-2]=="_" else program
		var enabled := file.begins_with(folder) if m.get_string(1)!="" else not paths.has(root+folder+file)
		var reason := "discovered"
		var rule: String = options.rules.get(key,"true")
		if not enabled or options.disabled(key): reason = "disabled"
		elif rule!="true" and options.defaults.get(rule.trim_prefix("!").strip_edges())==null: reason = "unknown"
		elif stage not in ["vsh","fsh"] or key.begins_with("begin") or key.begins_with("prepare") or key.begins_with("shadowcomp"): reason = "unsupported"
		programs.append({"file":file,"program":program,"stage":stage,"reason":reason})
	archive.close()
	return {"sha256":FileAccess.get_sha256(path),"dimension":dimension,"settings":switches,"programs":programs}
