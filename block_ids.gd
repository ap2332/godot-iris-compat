extends RefCounted
## Resolve unqualified, stateless Minecraft blocks. Reject conflicting IDs.
static func lookup(path: String, block: String, fallback: int) -> int:
	var zip := ZIPReader.new()
	if zip.open(path) != OK: return fallback
	var name := "shaders/block.properties"
	if not zip.file_exists(name):
		zip.close()
		return fallback
	var src := zip.read_file(name).get_string_from_utf8().replace("\r","").replace("\\\n"," ")
	zip.close()
	var match_id := -1
	for line in src.split("\n"):
		var parts := line.get_slice("#",0).split("=",true,1)
		if parts.size() != 2: continue
		var key := parts[0].strip_edges()
		if not key.begins_with("block.") or not key.substr(6).is_valid_int(): continue
		for token in parts[1].replace("\t"," ").split(" ",false):
			if token.trim_prefix("minecraft:") != block.trim_prefix("minecraft:"): continue
			var id := key.substr(6).to_int()
			if match_id != -1 and match_id != id: return fallback
			match_id = id
	return fallback if match_id == -1 else match_id
