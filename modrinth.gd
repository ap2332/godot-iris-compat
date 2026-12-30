extends RefCounted
## Only fetch shader projects. Never extract third-party archives.
const API := "https://api.modrinth.com/v2/"
const CACHE := "user://iris-modrinth"
const LIMIT := 32 * 1024 * 1024
const HEADERS := ["User-Agent: ap2332/godot-iris-compat/0.24.0 (https://github.com/ap2332/godot-iris-compat)"]
var error := ""
var request := HTTPRequest.new()

func attach(parent: Node):
	request.timeout = 30.0
	request.max_redirects = 0
	request.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.add_child(request)

func _fetch(url: String, limit: int) -> PackedByteArray:
	error = ""
	request.body_size_limit = limit
	if request.request(url,HEADERS) != OK:
		error = "Cannot start request."
		return []
	var result: Array = await request.request_completed
	if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200:
		error = "Modrinth HTTP %d (network result %d). Try again later." % [result[1],result[0]]
		return []
	return result[3]

func _json(route: String):
	var bytes := await _fetch(API+route, 8 * 1024 * 1024)
	if error: return null
	var data = JSON.parse_string(bytes.get_string_from_utf8())
	if data == null: error = "Invalid Modrinth response."
	return data

func search(query: String, offset: int) -> Array:
	var filter := '[["project_type:shader"],["categories:iris"]]'.uri_encode()
	var route := "search?limit=20&index=downloads&offset=%d&facets=%s&query=%s" % [offset,filter,query.strip_edges().uri_encode()]
	var data = await _json(route)
	if data is Dictionary and data.get("hits") is Array: return data.hits
	if not error: error = "No project list."
	return []

func releases(project: Dictionary) -> Array:
	var id := str(project.project_id)
	var data = await _json("project/"+id.uri_encode()+"/version?loaders="+'["iris"]'.uri_encode())
	var list := []
	if not data is Array: return list
	for version in data:
		if version.get("project_id") != id or not "iris" in version.get("loaders",[]): continue
		for file in version.get("files",[]):
			if not file.get("primary",false) or not str(file.filename).to_lower().ends_with(".zip"): continue
			if not str(file.url).begins_with("https://cdn.modrinth.com/data/"+id+"/versions/"): continue
			var sha := str(file.get("hashes",{}).get("sha1",""))
			if sha.length()!=40 or not sha.is_valid_hex_number(): continue
			if file.size <= 0 or file.size > LIMIT: continue
			var name := str(project.slug).validate_filename().left(64)+"-"+str(version.id).validate_filename()+".zip"
			list.append({"label":str(version.version_number)+" · "+str(version.version_type)+" · "+String.humanize_size(int(file.size)),"file":file,"sha":sha,"path":CACHE.path_join(name)})
	return list

func installed() -> Array[String]:
	var files: Array[String] = []
	if DirAccess.dir_exists_absolute(CACHE):
		for name in DirAccess.get_files_at(CACHE):
			if name.ends_with(".zip"): files.append(CACHE.path_join(name))
	return files

func _valid(path: String) -> bool:
	var zip := ZIPReader.new()
	if zip.open(path)!=OK: return false
	var files := zip.get_files()
	zip.close()
	if files.size()>12000: return false
	var found := false
	for name in files:
		if name.is_absolute_path() or ".." in name.split("/") or "\\" in name: return false
		if name.begins_with("shaders/") and name.ends_with(".fsh"): found = true
	return found

func download(item: Dictionary) -> String:
	var bytes := await _fetch(item.file.url,LIMIT)
	if error: return ""
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA1)
	hash.update(bytes)
	if bytes.size()!=int(item.file.size) or hash.finish().hex_encode()!=item.sha:
		error = "File size or checksum mismatch."
		return ""
	var path: String = item.path
	var tmp := path+".part"
	if DirAccess.make_dir_recursive_absolute(CACHE)!=OK:
		error = "Cannot create shader library."
		return ""
	var out := FileAccess.open(tmp,FileAccess.WRITE)
	if not out:
		error = "Cannot save download."
		return ""
	var written := out.store_buffer(bytes)
	out.close()
	if not written or not _valid(tmp) or DirAccess.rename_absolute(tmp,path)!=OK:
		DirAccess.remove_absolute(tmp)
		error = "Cannot install ZIP. Expected shaders/*.fsh at the archive root."
		return ""
	return path
