extends RefCounted
## One instance per trusted ZIP. Store edits by declaration, never by global text replacement.
var path := ""
var fields := {}
var pages := {}
var profiles := {}
var sliders := PackedStringArray()
var labels := {}
var edits := {}
var conflicts := {}
var storage := ""

func scan(zip: String, locale := "en_us") -> bool:
	var archive := ZIPReader.new()
	if path != "" or archive.open(zip) != OK: return false
	path = zip
	storage = "user://iris-" + FileAccess.get_sha256(zip) + ".json"
	var files := archive.get_files()
	var props := "shaders/shaders.properties"
	if props in files:
		var raw := archive.read_file(props).get_string_from_utf8().replace("\r","").replace("\\\n"," ")
		for line in raw.split("\n"):
			var parts := line.split("=",true,1)
			if parts.size()!=2: continue
			var k := parts[0].strip_edges()
			var items := parts[1].get_slice("#",0).replace("\t"," ").split(" ",false)
			if k == "screen": pages[""] = items
			elif k.begins_with("screen.") and not k.ends_with(".columns"): pages[k.substr(7)] = items
			elif k == "sliders": sliders = items
			elif k.begins_with("profile."): profiles[k.substr(8)] = items
	var visible := {}
	for page in pages.values():
		for key in page: visible[key] = true
	var decl := RegEx.new()
	decl.compile(r"(?m)^[ \t]*(?:(//[ \t]*)?#[ \t]*define[ \t]+|const[ \t]+(float|int|bool)[ \t]+)([a-zA-Z_]\w*)(?:[ \t=]+([\w.+-]+))?[ \t]*;?[ \t]*(?://[^\n]*)?$")
	var choices := RegEx.new()
	choices.compile(r"//[^\[]*\[([\w.+ \t-]+)\]")
	var budget := 16777216
	for file in files:
		if not file.begins_with("shaders/") or file.get_extension() not in ["h","inc","glsl","vsh","fsh","csh","gsh"]: continue
		var source := archive.read_file(file).get_string_from_utf8().replace("\r","")
		budget -= source.length()
		if budget < 0: return false
		for m in decl.search_all(source):
			var key := m.get_string(3)
			var value := m.get_string(4)
			var options := PackedStringArray()
			var line := m.get_string()
			var toggle := value == ""
			if toggle:
				if key not in visible and not ("#ifdef "+key in source or "#ifndef "+key in source): continue
				value = "true" if m.get_string(1)=="" else "false"
				options = PackedStringArray(["false","true"])
			elif m.get_string(1) != "": continue
			elif m.get_string(2)=="bool" and key in visible: options = PackedStringArray(["false","true"])
			else:
				var found := choices.search(line)
				if not found: continue
				options = found.get_string(1).replace("\t"," ").split(" ",false)
				if value not in options: options.append(value)
			if key in conflicts: continue
			if key in fields and (fields[key].base != value or fields[key].choices != options):
				conflicts[key] = true
				fields.erase(key)
				continue
			fields[key] = {"base":value,"choices":options}
			if not edits.has(file): edits[file] = {}
			var pos := m.get_start(4)-m.get_start() if not toggle else 0
			edits[file][line] = [key,"#define " + key if toggle else line.left(pos),"" if toggle else line.substr(pos+value.length()),toggle]
	for lang in ["en_us",locale.to_lower()]:
		for file in files:
			if file.to_lower() != "shaders/lang/"+lang+".lang": continue
			for line in archive.read_file(file).get_string_from_utf8().split("\n"):
				var pair := line.split("=",true,1)
				if pair.size()==2: labels[pair[0].strip_edges()] = pair[1].strip_edges()
	archive.close()
	if not pages.has(""): pages[""] = PackedStringArray(["*"])
	return true

func valid(values: Dictionary) -> bool:
	for key in values:
		if key not in fields or not values[key] is String or values[key] not in fields[key].choices: return false
	return true

func profile(name: String, values: Dictionary, stack := []) -> bool:
	if name in stack or name not in profiles or stack.size()>=16: return false
	var draft := values.duplicate()
	for word in profiles[name]:
		if word.begins_with("profile."):
			if not profile(word.substr(8),draft,stack+[name]): return false
		else:
			var pair: PackedStringArray = word.replace(":","=").split("=",true,1)
			draft[pair[0].trim_prefix("!")] = pair[1] if pair.size()==2 else ("false" if word.begins_with("!") else "true")
	if not valid(draft): return false
	values.assign(draft)
	return true

func patch(file: String, src: String, values: Dictionary) -> String:
	if file not in edits or values.is_empty() or not valid(values): return src
	var lines := src.replace("\r","").split("\n")
	for i in lines.size():
		var rule: Array = edits[file].get(lines[i],[])
		if rule.is_empty() or not values.has(rule[0]): continue
		var v: String = values[rule[0]]
		lines[i] = (("//" if v=="false" else "")+rule[1]) if rule[3] else rule[1]+v+rule[2]
	return "\n".join(lines)

func saved() -> Dictionary:
	if FileAccess.file_exists(storage):
		var obj = JSON.parse_string(FileAccess.get_file_as_string(storage))
		if obj is Dictionary and valid(obj): return obj
	return {}

func save(values: Dictionary) -> bool:
	if not valid(values): return false
	var f := FileAccess.open(storage,FileAccess.WRITE)
	return f != null and f.store_string(JSON.stringify(values))
