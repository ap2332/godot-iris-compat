extends SceneTree
## Run from a Forward+ project with --script res://iris/gpu_test.gd.
const PATH = "user://iris-phase-test.zip"
var fx := preload("effect.gd").new()

func _initialize():
	start.call_deferred()

func start():
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.compositor = Compositor.new()
	world.compositor.compositor_effects = fx.with_opaque_depth()
	root.add_child(world)
	root.add_child(Camera3D.new())
	var pane := MeshInstance3D.new()
	pane.mesh = QuadMesh.new()
	pane.position.z = -1.0
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0,0,1,0.5)
	pane.material_override = material
	root.add_child(pane)
	var writer := ZIPPacker.new()
	if writer.open(PATH) != OK:
		quit(1)
		return
	var stages := {
		"deferred": "/* DRAWBUFFERS:05 */ void main(){gl_FragData[0]=vec4(1.,0.,0.,1.);gl_FragData[1]=vec4(0.,0.5,0.,0.);}",
		"composite": "uniform sampler2D colortex0; uniform sampler2D colortex5; void main(){gl_FragColor=texture(colortex0,texcoord)+texture(colortex5,texcoord);}",
		"final": "uniform sampler2D colortex0; void main(){gl_FragColor=texture(colortex0,texcoord);}"}
	for stage in stages:
		writer.start_file("shaders/" + stage + ".fsh")
		writer.write_file(stages[stage].to_utf8_buffer())
		writer.close_file()
	writer.close()
	fx.loaded.connect(verify, CONNECT_ONE_SHOT)
	fx.load_zip(PATH)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

func verify(message: String, ok: bool):
	print(message)
	if not ok:
		quit(1)
		return
	for i in 6: await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var pixel := image.get_pixelv(image.get_size()/2)
	var edge := image.get_pixel(1,1)
	print("Center: ",pixel," edge: ",edge)
	# Red from deferred, green via MRT, blue only from the transparent pane.
	var valid := pixel.r > 0.3 and pixel.g > 0.3 and pixel.b > 0.3 and edge.r > pixel.r and edge.g > 0.3 and edge.b < 0.05
	quit(0 if valid else 1)
