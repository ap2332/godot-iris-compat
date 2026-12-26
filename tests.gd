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
	assert("irisColor0=vec4(1.)" in result.final.replace(" ", ""))
	archive({"final.fsh": "#include \"missing.glsl\"", "world0/composite.fsh": "/* RENDERTARGETS: 0, 12 */ void main(){}",
		"world0/final.fsh": "uniform sampler2D colortex12; void main(){gl_FragColor=texture(colortex12,texcoord);}",
		"world-1/final.fsh": "void main(){}", "unused.glsl": "x".repeat(4200000)})
	assert(pack.load_zip(PATH).size() == 2)
	assert(pack.outputs.composite == [0,12] and pack.inputs.final == [12])
	assert(pack.load_zip(PATH,12).keys() == ["final"])
	assert(pack.load_zip(PATH,-1,-1).size() == 1 and pack.directory == "shaders/world-1/")
	assert(pack.load_zip(PATH,-1,1).is_empty())
	archive({"final.fsh":"/* RENDERTARGETS: 1 */ void main(){gl_FragData[0]=vec4(1.);}"})
	assert(pack.load_zip(PATH).keys()==["final"] and pack.outputs.final==[0])
	assert(pack.targets("/* DRAWBUFFERS:013 */") == [0,1,3])
	archive({"composite.fsh": """
#define COUNT(x) ((x) + 2)
#define USE_HDR
#ifdef USE_HDR
#if COUNT(2) == 3
/* DRAWBUFFERS:01 */
#include "absent.glsl"
#elif defined(USE_HDR) && !defined OFF && (COUNT(1) << 1) == 6
/* RENDERTARGETS: 0, 13 */
#else
/* DRAWBUFFERS:04 */
#endif
#endif
#undef USE_HDR
#ifdef USE_HDR
uniform sampler2D unused;
#endif
uniform float viewWidth,viewHeight;
uniform vec3 cameraPosition;
uniform mat4 gbufferProjection;
uniform bool active;
uniform float samples[2];
void main(){}
"""})
	var processed := pack.load_zip(PATH)
	assert(pack.outputs.composite == [0,13] and not "unused" in processed.composite)
	var data: PackedByteArray = pack.blocks.composite.encode({"viewWidth": 42.0, "cameraPosition":Vector3(2,4,6), "gbufferProjection": Projection(), "active": true, "samples":[3.0,5.0]})
	assert(data.decode_float(0)==42.0 and data.decode_float(40)==6.0 and data.decode_float(108)==1.0)
	assert(data.decode_s32(112)==1 and data.decode_float(144)==5.0)
	archive({"deferred10.fsh":"void main(){}", "deferred2.fsh":"void main(){}", "composite.fsh":"void main(){}", "shadow.fsh":"", "setup.csh":"", "final.fsh":"void main(){}"})
	assert(pack.load_zip(PATH).keys() == ["deferred2", "deferred10", "composite", "final"])
	assert(pack.unhandled.size() == 2 and "setup.csh" in pack.unhandled and "shadow.fsh" in pack.unhandled)
	assert(pack.load_zip(PATH, 0).keys() == ["final"])
	for bad in [{"final.fsh": "#include \"final.fsh\""}, {"final.fsh": "#include \"absent.glsl\""},
		{"final.fsh": "/* RENDERTARGETS: 0,16 */"}, {"gbuffers.fsh": ""}]:
		archive(bad)
		assert(pack.load_zip(PATH).is_empty() and not pack.error.is_empty())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	var options := preload("options.gd").new()
	options.collect("//#define OFF\n#define ON\n")
	options.parse("program.world0/composite.enabled=OFF\nprogram.world0/deferred.enabled=!ON\nprogram.world0/final.enabled=UNKNOWN", "world0")
	assert(options.disabled("composite") and options.disabled("deferred") and not options.disabled("final"))
	options.parse("#if MC_VERSION < 12111\nprogram.world0/gbuffers_line.enabled=false\n#else\nprogram.world0/other.enabled=false\n#endif\n#if MC_VERSION > 12200\n#elif MC_VERSION == 12104\nprogram.world0/check.enabled=false\n#endif\n#if UNKNOWN\n#else\nprogram.world0/maybe.enabled=false\n#endif", "world0")
	assert(options.disabled("gbuffers_line") and options.disabled("check"))
	assert(not options.disabled("other") and not options.disabled("maybe"))
	print("Pack tests passed")
	quit()
