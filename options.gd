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

func parse(properties: String, folder: String):
	var depth := 0
	for raw in properties.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("#if"): depth += 1
		if line.begins_with("#endif"): depth = maxi(0,depth-1)
		if depth or not line.begins_with("program."): continue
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
