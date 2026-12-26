extends SceneTree

const Pack = preload("pack.gd")
const PATH = "user://iris-test.zip"

func archive(entries: Dictionary):
	var writer := ZIPPacker.new()
	assert(writer.open(PATH) == OK)
	for key in entries:
		writer.start_file("shaders/" + key)
		writer.write_file(entries[key].to_utf8_buffer())
		writer.close_file()
	writer.close()

func _initialize():
	var pack := Pack.new()
	archive({"final.fsh": "#include \"/lib/a.glsl\"", "lib/a.glsl": "#include \"b.glsl\"",
		"lib/b.glsl": "void main(){ gl_FragData[0]=vec4(1.); }",
		"composite10.fsh": "void main(){}", "composite2.fsh": "void main(){}"})
	var result := pack.load_zip(PATH)
	assert(result.keys() == ["composite2", "composite10", "final"])
	assert("irisColor0=vec4(1.)" in result.final)
	archive({"final.fsh": "#include \"missing.glsl\"", "world0/composite.fsh": "/* RENDERTARGETS: 0, 12 */ void main(){}",
		"world0/final.fsh": "uniform sampler2D colortex12; void main(){}",
		"world-1/final.fsh": "void main(){}", "unused.glsl": "x".repeat(4200000)})
	assert(pack.load_zip(PATH).size() == 2)
	assert(pack.outputs.composite == [0,12] and pack.inputs.final == [12])
	assert(pack.load_zip(PATH,12).keys() == ["final"])
	assert(pack.load_zip(PATH,-1,-1).size() == 1 and pack.directory == "shaders/world-1/")
	assert(pack.load_zip(PATH,-1,1).is_empty())
	assert(pack.targets("/* DRAWBUFFERS:013 */") == [0,1,3])
	for bad in [{"final.fsh": "#include \"final.fsh\""}, {"final.fsh": "#include \"absent.glsl\""},
		{"final.fsh": "/* RENDERTARGETS: 0,16 */"}, {"gbuffers.fsh": ""}]:
		archive(bad)
		assert(pack.load_zip(PATH).is_empty() and not pack.error.is_empty())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	print("Pack tests passed")
	quit()
