extends SceneTree
## Compile only: no pipeline linking, uniform binding, or scene submission.
func _initialize():
	var rd := RenderingServer.create_local_rendering_device()
	if not rd:
		quit(1)
		return
	for path in OS.get_cmdline_user_args():
		var adapter := preload("terrain.gd").new()
		var status := "REJECT"
		if adapter.read_pair(path):
			var spv := rd.shader_compile_spirv_from_source(adapter.sources,false)
			adapter.error = spv.compile_error_vertex + spv.compile_error_fragment
			status = "COMPILED" if adapter.error.is_empty() else "FAIL"
		var reason := adapter.error.replace("Failed parse:\n","").get_slice("\n",0).left(155)
		for line in adapter.error.split("\n"):
			if line.begins_with("ERROR:"):
				reason = line.left(155)
				break
		print(status," ",path.get_file()," ",adapter.writes," ",reason)
	rd.free()
	quit()
