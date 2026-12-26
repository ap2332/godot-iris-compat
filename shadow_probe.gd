extends SceneTree
## Probe trusted archive pairs in isolation. Compile only, not a rendering test.
func _initialize():
	var rd := RenderingServer.create_local_rendering_device()
	if not rd:
		quit(1)
		return
	for path in OS.get_cmdline_user_args():
		var pair := preload("shadow_program.gd").new()
		if not pair.read(path):
			print("REJECT ",path.get_file()," ",pair.error.get_slice("\n",0).left(140))
			continue
		var src := RDShaderSource.new()
		src.source_vertex = pair.vertex
		src.source_fragment = pair.fragment
		var result := rd.shader_compile_spirv_from_source(src,false)
		var error := result.compile_error_vertex + result.compile_error_fragment
		if not error.is_empty(): print("FAIL ",path.get_file()," ",error.replace("\n"," ").left(140))
		else: print("COMPILED ",path.get_file())
	rd.free()
	quit()
