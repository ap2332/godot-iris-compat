extends RefCounted
## Resolve literal and single switch program defaults. Unknown/ambiguous
## expressions must not silently discard a potentially active stage.
var defaults := {}
var rules := {}

func collect(settings: String):
	var re := RegEx.new()
	re.compile(r"(?m)^[ \t]*(//[ \t]*)?#\s*define[ \t]+(\w+)[ \t]*(?://[^\n]*)?$")
	for m in re.search_all(settings.replace("\r","")):
		var name := m.get_string(2)
		var active := m.get_string(1).is_empty()
		if defaults.has(name) and defaults[name] != active: defaults[name] = null
		else: defaults[name] = active

# Resolve only MC_VERSION comparisons. Unknown conditions cannot prove
# a stage disabled; preserve both as unknown, including subsequent elifs.
func _version(line: String, re: RegEx) -> Variant:
	var m := re.search(line)
	if not m: return null
	var v := m.get_string(2).to_int()
	var mc := preload("preprocess.gd").MC_VERSION
	match m.get_string(1):
		"<": return mc < v
		"<=": return mc <= v
		">": return mc > v
		">=": return mc >= v
		"==": return mc == v
		"!=": return mc != v
	return null

func parse(properties: String, folder: String):
	var re := RegEx.new()
	re.compile(r"^#(?:if|elif)\s+MC_VERSION\s*(<=|>=|==|!=|<|>)\s*(\d+)\s*$")
	var stack := []
	var active := true
	for raw in properties.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("#if"):
			var test = _version(line,re)
			stack.append([active,test])
			active = active and test == true
		elif not stack.is_empty() and (line.begins_with("#elif") or line.begins_with("#else")):
			var branch: Array = stack.back()
			var test = true if line.begins_with("#else") else _version(line,re)
			active = branch[0] and branch[1] == false and test == true
			if branch[1] == false: branch[1] = test
		elif line.begins_with("#endif") and not stack.is_empty():
			active = stack.pop_back()[0]
		if not active or not line.begins_with("program."): continue
		var key := line.get_slice("=",0).strip_edges()
		if not key.ends_with(".enabled"): continue
		var name := key.trim_prefix("program.").trim_suffix(".enabled")
		if name.get_base_dir() != folder.trim_suffix("/"): continue
		var value := line.get_slice("=",1).get_slice("#",0).strip_edges()
		var id := name.get_file()
		if rules.has(id) and rules[id] != value: value = ""
		rules[id] = value

func disabled(stage: String) -> bool:
	var value: String = rules.get(stage,"")
	if value == "false": return true
	var negate := value.begins_with("!")
	var actual = defaults.get(value.trim_prefix("!").strip_edges())
	return actual != null and actual == negate
