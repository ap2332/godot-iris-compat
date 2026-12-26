extends RefCounted
## Resolve literal and single switch program defaults. Unknown/ambiguous
## expressions must not silently discard a potentially active stage.
var blends := {}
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
		if not active: continue
		if line.begins_with("blend.") and "=" in line:
			var target := line.get_slice("=",0).strip_edges().trim_prefix("blend.")
			if "/" in target and target.get_base_dir() != folder.trim_suffix("/"): continue
			blends[target.get_file()] = line.get_slice("=",1).get_slice("#",0).strip_edges()
		if not line.begins_with("program."): continue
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

const FACTORS := {
	"ZERO":RenderingDevice.BLEND_FACTOR_ZERO, "ONE":RenderingDevice.BLEND_FACTOR_ONE,
	"SRC_ALPHA":RenderingDevice.BLEND_FACTOR_SRC_ALPHA, "ONE_MINUS_SRC_ALPHA":RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
	"DST_ALPHA":RenderingDevice.BLEND_FACTOR_DST_ALPHA, "ONE_MINUS_DST_ALPHA":RenderingDevice.BLEND_FACTOR_ONE_MINUS_DST_ALPHA,
	"SRC_COLOR":RenderingDevice.BLEND_FACTOR_SRC_COLOR, "ONE_MINUS_SRC_COLOR":RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_COLOR,
	"DST_COLOR":RenderingDevice.BLEND_FACTOR_DST_COLOR, "ONE_MINUS_DST_COLOR":RenderingDevice.BLEND_FACTOR_ONE_MINUS_DST_COLOR
}

func apply_blend(stage: String, target: int, att: RDPipelineColorBlendStateAttachment) -> bool:
	var key := stage+".colortex"+str(target)
	if not blends.has(key): key = stage
	if not blends.has(key): return true
	var value: String = blends[key]
	if value == "off":
		att.enable_blend = false
		return true
	var args := value.replace("\t"," ").split(" ",false)
	if args.size()!=4: return false
	for arg in args:
		if not FACTORS.has(arg): return false
	att.enable_blend = true
	att.src_color_blend_factor = FACTORS[args[0]]
	att.dst_color_blend_factor = FACTORS[args[1]]
	att.src_alpha_blend_factor = FACTORS[args[2]]
	att.dst_alpha_blend_factor = FACTORS[args[3]]
	return true
